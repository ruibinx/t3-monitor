import Foundation
import SQLite3

enum Phase: String, CaseIterable {
    case approval = "等待批准"
    case waiting = "等待确认"
    case failed = "执行失败"
    case running = "进行中"
    case completed = "已完成"
}

struct ThreadItem: Identifiable, Equatable {
    let id: String
    let title: String
    let project: String
    let phase: Phase
    let timestamp: Date
    let link: URL
    let progress: String
    var approvalIDs: Set<String> = []
}

struct ThreadStore {
    let directory: URL

    enum Failure: LocalizedError {
        case unavailable, incompatible, busy

        var errorDescription: String? {
            switch self {
            case .unavailable: return "未找到本机 T3 数据"
            case .incompatible: return "无法识别 T3 数据格式"
            case .busy: return "暂时无法刷新，正在重试"
            }
        }
    }

    private static let progressQuery = """
        (SELECT CASE item.type
            WHEN 'assistant_message' THEN substr(json_extract(item.payload_json, '$.text'), 1, 240)
            WHEN 'todo_list' THEN (
                SELECT substr(json_extract(step.value, '$.text'), 1, 240)
                FROM json_each(item.payload_json, '$.steps') step
                WHERE json_extract(step.value, '$.status') IN ('running', 'in_progress') LIMIT 1
            )
            WHEN 'dynamic_tool' THEN '正在调用 ' || substr(json_extract(item.payload_json, '$.toolName'), 1, 80)
            WHEN 'command_execution' THEN '正在执行终端命令…'
            WHEN 'file_change' THEN '正在修改文件…'
            WHEN 'web_search' THEN '正在搜索网页…'
            WHEN 'file_search' THEN '正在搜索文件…'
            WHEN 'subagent' THEN '子任务执行中…'
            WHEN 'compaction' THEN '正在整理上下文…'
        END
        FROM orchestration_v2_projection_turn_items item
        WHERE item.run_id = run.run_id AND item.thread_id = thread.thread_id
          AND ((item.type = 'assistant_message' AND item.status IN ('running','completed')
                AND coalesce(json_extract(item.payload_json, '$.phase'), '') IN ('', 'commentary', 'final_answer')
                AND length(trim(json_extract(item.payload_json, '$.text'))) > 0)
            OR (run.status IN ('running','waiting') AND item.type = 'todo_list')
            OR (run.status IN ('running','waiting') AND item.status IN ('pending','running','waiting')
                AND item.type IN ('dynamic_tool','command_execution','file_change','web_search',
                                  'file_search','subagent','compaction')))
        ORDER BY item.ordinal DESC LIMIT 1)
        """

    private static func query(includeProgress: Bool) -> String {
        var progress = "NULL"
        if includeProgress { progress = progressQuery }
        return """
        WITH approvals AS (
            SELECT thread_id, json_group_array(runtime_request_id) AS ids, max(created_at) AS requested_at
            FROM orchestration_v2_projection_runtime_requests
            WHERE status = 'pending' AND kind NOT IN ('user_input', 'auth_refresh', 'dynamic_tool_call')
            GROUP BY thread_id
        )
        SELECT thread.thread_id, thread.title, project.title, run.status,
               run.requested_at, run.completed_at,
               json_extract(thread.payload_json, '$.lastVisitedAt'),
               EXISTS (SELECT 1 FROM orchestration_v2_projection_runtime_requests request
                       WHERE request.thread_id = thread.thread_id AND request.status = 'pending'
                         AND request.kind = 'user_input'),
               \(progress), approvals.ids, approvals.requested_at
        FROM orchestration_v2_projection_threads thread
        JOIN projection_projects project ON project.project_id = thread.project_id
        LEFT JOIN approvals ON approvals.thread_id = thread.thread_id
        JOIN orchestration_v2_projection_runs run ON run.run_id = (
            SELECT candidate.run_id FROM orchestration_v2_projection_runs candidate
            WHERE candidate.thread_id = thread.thread_id AND candidate.status <> 'rolled_back'
            ORDER BY candidate.status IN ('preparing','starting','running','waiting') DESC,
                     candidate.ordinal DESC LIMIT 1
        )
        WHERE thread.archived_at IS NULL AND thread.deleted_at IS NULL
          AND project.archived_at IS NULL AND project.deleted_at IS NULL
          AND (json_extract(thread.payload_json, '$.lineage.relationshipToParent') IS NOT 'subagent'
               OR (approvals.ids IS NOT NULL AND run.status IN ('queued','preparing','starting','running','waiting')))
          AND json_extract(thread.payload_json, '$.settledOverride') IS NOT 'settled'
          AND coalesce(julianday(json_extract(thread.payload_json, '$.snoozedUntil')), 0) <= julianday('now')
        ORDER BY coalesce(run.completed_at, run.requested_at) DESC, thread.thread_id
        """
    }

    private func summary(_ text: String, phase: Phase, status: String) -> String {
        if phase == .approval { return "需要你批准操作，点击查看请求" }
        if phase == .waiting { return "等待你回复" }
        if phase == .failed { return "执行失败，点击查看详情" }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if !line.isEmpty { return line }
        switch status {
        case "queued": return "任务排队中…"
        case "preparing", "starting": return "正在准备执行…"
        case "completed": return "任务已完成，点击查看结果"
        default: return "正在处理…"
        }
    }

    func snapshot(includeProgress: Bool = false) throws -> [ThreadItem] {
        let identifier = directory.appendingPathComponent("environment-id")
        guard let environment = try? String(contentsOf: identifier, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !environment.isEmpty,
            let base = URL(string: "t3code://threads/") else { throw Failure.unavailable }

        let path = directory.appendingPathComponent("statev2.sqlite").path
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw Failure.unavailable
        }
        sqlite3_busy_timeout(database, 250)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let result = sqlite3_prepare_v2(database, Self.query(includeProgress: includeProgress), -1, &statement, nil)
        if result == SQLITE_BUSY || result == SQLITE_LOCKED { throw Failure.busy }
        guard result == SQLITE_OK else { throw Failure.incompatible }

        func text(_ index: Int32) -> String {
            guard let value = sqlite3_column_text(statement, index) else { return "" }
            return String(cString: value)
        }

        func date(_ index: Int32) -> Date? {
            let value = text(index)
            return try? Date.ISO8601FormatStyle(includingFractionalSeconds: value.contains(".")).parse(value)
        }

        var threads: [ThreadItem] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: break
            case SQLITE_DONE: return threads
            default: throw Failure.busy
            }

            let phase: Phase
            let timestamp: Date
            var approvalIDs: Set<String> = []
            let status = text(3)
            if status == "completed" || status == "failed" {
                guard let finish = date(5) else { throw Failure.incompatible }
                if let visit = date(6), visit >= finish { continue }
                if status == "failed" { phase = .failed } else { phase = .completed }
                timestamp = finish
            } else if ["queued", "preparing", "starting", "running", "waiting"].contains(status) {
                if sqlite3_column_type(statement, 9) != SQLITE_NULL {
                    approvalIDs = try JSONDecoder().decode(Set<String>.self, from: Data(text(9).utf8))
                    phase = .approval
                    guard let requested = date(10) else { throw Failure.incompatible }
                    timestamp = requested
                } else {
                    guard let start = date(4) else { throw Failure.incompatible }
                    phase = sqlite3_column_int(statement, 7) != 0 ? .waiting : .running
                    timestamp = start
                }
            } else {
                continue
            }
            let id = text(0)
            threads.append(ThreadItem(id: id, title: text(1), project: text(2), phase: phase,
                                      timestamp: timestamp, link: base.appending(path: environment).appending(path: id),
                                      progress: summary(text(8), phase: phase, status: status),
                                      approvalIDs: approvalIDs))
        }
    }
}
