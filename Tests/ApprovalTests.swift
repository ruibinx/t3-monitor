import Foundation
import SQLite3

@main
struct ApprovalTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try "test".write(to: directory.appending(path: "environment-id"), atomically: true, encoding: .utf8)
        var db: OpaquePointer?
        precondition(sqlite3_open(directory.appending(path: "statev2.sqlite").path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        func execute(_ sql: String) {
            precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, String(cString: sqlite3_errmsg(db)))
        }
        execute("""
            CREATE TABLE projection_projects(project_id, title, archived_at, deleted_at);
            CREATE TABLE orchestration_v2_projection_threads(thread_id, project_id, title, payload_json, archived_at, deleted_at);
            CREATE TABLE orchestration_v2_projection_runs(run_id, thread_id, status, ordinal, requested_at, completed_at);
            CREATE TABLE orchestration_v2_projection_runtime_requests(runtime_request_id, thread_id, kind, status, created_at);
            CREATE TABLE orchestration_v2_projection_turn_items(run_id, thread_id, type, status, payload_json, ordinal);
            INSERT INTO projection_projects VALUES ('p', 'Project', NULL, NULL);
            INSERT INTO orchestration_v2_projection_threads VALUES ('t', 'p', 'Task', '{}', NULL, NULL);
            INSERT INTO orchestration_v2_projection_runs VALUES ('r', 't', 'running', 1, '2025-01-01T00:00:00Z', NULL);
            """)
        let store = ThreadStore(directory: directory)
        var queue = IslandQueue()
        var items: [ThreadItem] = []
        func poll(_ sql: String = "") throws {
            execute(sql)
            let snapshot = try store.snapshot(includeProgress: true)
            queue.update(from: items, to: snapshot)
            items = snapshot
        }
        func request(_ id: String, _ kind: String) throws {
            try poll("""
                INSERT INTO orchestration_v2_projection_runtime_requests
                VALUES ('\(id)', 't', '\(kind)', 'pending', '2025-01-01T00:01:00.000Z')
                """)
        }

        try poll()
        precondition(items.first?.phase == .running && queue.next() == nil)
        try request("question", "user_input")
        precondition(queue.next()?.phase == .waiting)
        try request("a", "command")
        precondition(items.count == 1 && items[0].phase == .approval)
        precondition(items[0].link.absoluteString == "t3code://threads/test/t")
        precondition(queue.next()?.approvalIDs == ["a"])
        try poll()
        precondition(queue.next() == nil)

        // A second request can replace the first between snapshots, even at the same timestamp.
        execute("UPDATE orchestration_v2_projection_runtime_requests SET status = 'resolved'")
        try request("b", "file-change")
        precondition(queue.next()?.approvalIDs == ["b"])
        try request("c", "permission")
        try poll("UPDATE orchestration_v2_projection_runtime_requests SET status = 'cancelled' WHERE runtime_request_id = 'c'")
        precondition(queue.next() == nil)
        try request("d", "file-read")
        try request("e", "mcp-elicitation")
        precondition(queue.next()?.approvalIDs == ["d", "e"] && queue.next() == nil)

        var startup = IslandQueue()
        startup.update(from: [], to: items)
        precondition(startup.next()?.phase == .approval && startup.next() == nil)
        try poll("UPDATE orchestration_v2_projection_runtime_requests SET status = 'resolved'")
        precondition(items.first?.phase == .running && queue.next() == nil)
        try request("background", "dynamic_tool_call")
        try request("refresh", "auth_refresh")
        precondition(items.first?.phase == .running && queue.next() == nil)
        try poll("""
            INSERT INTO orchestration_v2_projection_threads VALUES ('done', 'p', 'Result', '{}', NULL, NULL);
            INSERT INTO orchestration_v2_projection_runs
            VALUES ('result', 'done', 'completed', 1, '2025-01-01T00:00:00Z', '2099-01-01T00:00:00Z');
            """)
        try request("priority", "command")
        precondition(queue.next()?.phase == .approval && queue.next()?.phase == .completed)
        try poll("""
            UPDATE orchestration_v2_projection_runtime_requests SET status = 'resolved';
            UPDATE orchestration_v2_projection_threads SET payload_json = '{"lineage":{"relationshipToParent":"subagent"}}'
            """)
        precondition(items.isEmpty)
        try request("child", "command")
        precondition(queue.next()?.phase == .approval)
        try poll("UPDATE orchestration_v2_projection_runtime_requests SET status = 'resolved'")
        precondition(items.isEmpty && queue.next() == nil)
        print("Approval tests passed")
    }
}
