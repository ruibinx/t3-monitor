# T3 Monitor

[简体中文](README.md) · **English**

T3 Monitor is a standalone macOS menu bar app that lets you follow T3 Code tasks while you work in other apps. When a task needs your approval, a notification appears at the top of your screen. Click it to open the corresponding thread in T3 Code.

## Screenshots

These screenshots use English labels for illustration. The released app uses Simplified Chinese.

| Dynamic Island · Approval needed | Dynamic Island · Task completed |
| :---: | :---: |
| ![An orange alert asks for approval to update project dependencies](docs/screenshots/en/approval.png) | ![A green checkmark confirms that the dark mode colors have been fixed](docs/screenshots/en/completed.png) |

| Floating panel · Tasks by status | Menu bar · Progress and display settings |
| :---: | :---: |
| ![The light floating panel groups tasks by pending approval, pending input, running, and completed](docs/screenshots/en/panel.png) | ![The dark menu bar panel shows task progress and the Dynamic Island mode switch](docs/screenshots/en/menu.png) |

## Usage

Launch T3 Monitor and click its menu bar icon to see your tasks. The floating panel appears by default. To switch to **Dynamic Island mode**, turn on **灵动岛模式** in the menu bar panel.

- **Dynamic Island** shows task status at the top of the screen. Hover over it to expand the list. Click the header to open T3 Code or select a task to go straight to its thread.
- **Approval alerts** take priority and collapse after about three seconds. An orange indicator stays visible while approval is pending. A new request triggers another alert, even for the same task. You approve or decline requests in T3 Code.
- Hover over the **menu bar icon** for a status summary. Click the icon to see the latest progress for each task. Completed and failed tasks disappear from the list after you view their threads.

## Installation

T3 Monitor requires macOS 14 or later. Open T3 Code at least once on this Mac before starting T3 Monitor.

Download the universal ZIP from the [latest release](https://github.com/ruibinx/t3-monitor/releases/latest), unzip it, and move `T3 Monitor.app` to your Applications folder. The same download works on Apple silicon and Intel Macs.

The app uses an ad hoc signature and has not been notarized by Apple, so macOS may block it from opening. You can also build it from source.

### Build from source

Install the Xcode Command Line Tools, then run these commands from the project directory.

```sh
make test
make run
```

`make build` creates `.build/T3 Monitor.app`. To package a universal ZIP and generate its SHA-256 checksum, run `make release`. Both files appear in `.build/release/`.

## Data and privacy

T3 Monitor queries the local T3 Code database every two seconds in read-only mode. By default, it reads `statev2.sqlite` and `environment-id` from `~/.t3/userdata/`. If you use a custom data directory, set `T3CODE_HOME` in the app’s launch environment to the directory that contains `userdata`.

T3 Monitor never uploads task content or approves requests on your behalf. Task titles, project names, and progress details may be visible when you share your screen. If T3 Code changes its local data format, T3 Monitor may need an update to display tasks correctly.
