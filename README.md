# T3 Monitor

**简体中文** · [English](README.en.md)

一个独立的 macOS 菜单栏应用，帮你在使用其他应用时留意 T3 Code 的任务进度。需要你批准操作时，灵动岛会弹出「等待批准」，点击通知即可回到对应会话。

## 界面预览

| 灵动岛 · 等待批准 | 灵动岛 · 任务完成 |
| :---: | :---: |
| ![灵动岛以橙色提示更新项目依赖需要批准](docs/screenshots/approval.png) | ![灵动岛以绿色提示深色模式配色已修复](docs/screenshots/completed.png) |

| 悬浮窗 · 按状态查看任务 | 菜单栏 · 查看进展和切换模式 |
| :---: | :---: |
| ![浅色悬浮窗按等待批准、等待确认、进行中和已完成分组](docs/screenshots/panel.png) | ![深色菜单栏面板显示任务进展和灵动岛模式开关](docs/screenshots/menu.png) |

## 使用

启动 T3 Monitor 后，点击菜单栏图标查看任务列表。默认显示悬浮窗，可以在菜单中切换到「灵动岛模式」。

- **灵动岛**在屏幕顶部显示任务状态。鼠标悬停可展开列表，点击顶部标题打开 T3 Code，点击某条任务直接进入会话。
- **审批提醒**优先显示，约 3 秒后收起。未处理的审批会保留橙色提示。同一个任务发来新审批时会再次提醒。所有批准或拒绝操作都在 T3 Code 内完成。
- **菜单栏**按状态汇总任务，展开后可查看最近进展。已完成或失败的任务在对应会话被查看后从列表移除。

## 安装

需要 macOS 14 或更新版本，并已在本机运行过 T3 Code。

从 [Releases](https://github.com/ruibinx/t3-monitor/releases/latest) 下载通用版 ZIP，解压后将 `T3 Monitor.app` 移到「应用程序」。通用版包含 Apple Silicon 和 Intel 两种架构。应用使用本地临时签名，未经 Apple 公证，macOS 可能会阻止直接启动。也可以从源码构建。

### 从源码构建

安装 Xcode Command Line Tools 后，在项目目录执行以下命令。

```sh
make test
make run
```

`make build` 生成 `.build/T3 Monitor.app`。运行 `make release` 可在 `.build/release/` 生成通用版 ZIP 和 SHA-256 校验文件。

## 数据与隐私

T3 Monitor 每 2 秒以只读方式查询本机 T3 Code 数据库，默认读取 `~/.t3/userdata/` 中的 `statev2.sqlite` 和 `environment-id`。自定义数据目录时，启动进程应设置 `T3CODE_HOME`，指向包含 `userdata` 的目录。

应用不会上传任务内容，也不会代你执行审批。任务标题、项目名称和部分进展会出现在屏幕上，分享屏幕时请注意隐私。若 T3 Code 更新了本地数据格式，任务列表可能需要适配新版本。
