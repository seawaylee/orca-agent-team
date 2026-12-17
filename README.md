# Agent Team — desktop pets for your Orca agents

![hero](assets/hero.png)

Transparent floating pets live on your macOS desktop, attached to the corner of your [Orca](https://orca.stably.ai) window. They watch your coding-agent sessions — **Codex, Antigravity, ZCode, Claude Code and DeepSeek Harness (DSH)** — act out what each session is doing, and tap you when something needs a human.

No extra window to babysit: if the pets are quiet, your agents are fine.

## Two ways to run the team

**All-in-one (solo) pet — default.** One pet stands in for every session. It changes role every few seconds (configurable, default 6s), and its name plate always says which session it currently represents. Hovering your mouse nearby pauses the rotation so you can read the plate. The cheapest way to keep an eye on a busy multi-agent workspace.

**Harness team mode.** Turn off *single pet* in the settings (or from the pet's menu) and the full team shows up — one pet per harness (robot, astronaut, cat, fox… and a whale for DSH), each playing out its own session state side by side; the row wraps automatically on narrow windows:

![team strip](assets/team-strip.png)

## They act out the session state

Each character has seven motions, chosen from the live session state:

![motions](assets/motions.png)

| Motion | Shown when |
|---|---|
| typing | session is working |
| calling | session waits for you (needs input / blocked) |
| cheer | a session just finished (first 6s) |
| sleep | a session has been done for a while, or idle > 1 min |
| hello | greeting after inactivity |
| resting / offline | idle / agent not running |

Animations are 3D-rendered once with Metal into sprite atlases (LZFSE-packed) and played back with Core Animation — the resident process never touches the GPU for rendering, and only the currently playing motion is kept in memory.

| | | | | |
|---|---|---|---|---|
| ![typing](assets/pet-typing.gif) | ![calling](assets/pet-calling.gif) | ![cheer](assets/pet-cheer.gif) | ![hello](assets/pet-hello.gif) | ![whale](assets/pet-whale.gif) |

## The task list

Click the name plate, the session count, or right-click any pet:

![menu](assets/menu.png)

* Header line: *N waiting · N running · N unseen · sessions finished today*
* **Per-account quota lines** — 5-hour and 7-day windows, deduplicated per account (one line per account, not per session)
* Sections: **waiting for you** / **new results** / **in progress** / **seen results**, each row showing account, elapsed time or status, project · title
* Row actions: **open** the conversation in Orca, **pin** (keep watching one running session), **snooze 10 min**, **mark seen**, **mark all results seen**
* Mode toggles right in the menu: solo/team, name-plate on hover, stay visible when switching apps, desktop alerts, reset positions, hide

## Everything else it does

* **Click a pet → jump back to that conversation.** Focuses Orca and opens the exact chat, including native chat sessions (resolved through `orca agent list`, verified against the tab bar via accessibility APIs before activating — same-named tabs are never closed).
* **Speech bubbles in front** when Orca is frontmost; **macOS desktop notifications** when you're in another app (bundled, and they only ever contain project, agent and state — no message content).
* **Quota awareness.** Reads Orca's own local usage readings (`orca-usage-readings.json`) — 5h and 7d windows merged and deduplicated per account; warns at configurable remaining-percentage thresholds (default 20/10/5%) and on exhaustion. Only routing metadata and percentages are read; no credentials.
* **Drag them anywhere.** Pets can be dragged outside the Orca window (negative offsets allowed), clamped only to the visible screen; they keep following the window when it moves. `reset` puts the default formation back.
* **Status-bar `Team` toggle** to show/hide the whole team, plus `agent-team.toggle` / `agent-team.reset` commands.
* **Session dedup across restarts** — state (and only state, never message content) persists in plugin storage keyed by session+status hashes, so restarts don't re-notify everything.
* New reminders take priority, mouse proximity pauses rotation, a pinned session unpins itself when it stops running.

## How it works

```
orca-plugin.json ── worker (src/*.ts, runs inside Orca)
                     │  sessions: workspace.list → agents.status, orca agent list
                     │  quotas:   Orca usage readings
                     │  stdin: compact JSON state stream
                     ▼
                  src/*.swift (compiled once by launch.sh into the user cache)
                     │  transparent NSPanels over the desktop,
                     │  Metal-baked atlases played by Core Animation,
                     │  NSMenu task list, speech bubbles, notifications routing
```

The Swift side is compiled on first run with `swiftc` into `~/Library/Caches` (keyed by source hash, so it never rebuilds inside the watched plugin directory and never triggers plugin reloads). Atlas baking runs in a separate short-lived process so all GPU resources are released before the floating windows open.

## Install

Requires macOS with Xcode command-line tools (`swiftc`), Apple Silicon, and Orca ≥ 1.4.300.

```bash
git clone https://github.com/seawaylee/orca-agent-team.git
cd orca-agent-team
orca plugin dev load . --approve <fingerprint>   # fingerprint shown by the command
```

Click the **Team** item in Orca's status bar to show the pets. First run compiles the helper (~seconds); a warm-up of the animation cache follows.

### Settings

| Key | Default | Meaning |
|---|---|---|
| `singlePet` | `true` | one rotating pet; `false` = full team (five pets), one per harness |
| `rotationSeconds` | `6` | solo-mode rotation interval (3–60s), pauses on mouse proximity |
| `backgroundAlerts` | `true` | desktop notifications when you leave Orca |
| `stayVisible` | `true` | keep pets visible when switching to other apps |
| `quotaAlerts` | `true` | merged 5h/7d quota alerts, once per level per window |
| `remainingLevels` | `20,10,5` | remaining-percentage thresholds for quota alerts |

## Development

```bash
node --test test/*.mjs                                        # worker logic: sessions, rotation, quotas
swiftc -wmo src/Layout.swift test/layout.swift -o /tmp/at-layout && /tmp/at-layout          # geometry
swiftc -wmo src/Columns.swift test/columns.swift -o /tmp/at-columns && /tmp/at-columns out.png  # menu rows
swiftc -wmo src/Queue.swift test/rotation.swift -o /tmp/at-rotation && /tmp/at-rotation     # rotation
sh src/launch.sh --prepare                                    # bake atlases, prints the cache dir
swiftc -O src/Atlas.swift test/verify.swift -o /tmp/at-verify && /tmp/at-verify "$(sh src/launch.sh --prepare)"
```

Note: the menu/UI strings are Chinese for now — localization is on the roadmap. The plugin itself is fully usable without reading them (everything is also reachable via clicks and the settings above).

## 中文说明

透明桌面宠物，挂在 Orca 窗口角上，盯 Codex / Antigravity / ZCode / Claude Code / DSH（DeepSeek Harness，蓝鲸造型）五家会话：打字=干活、举旗呼叫=等你回复、欢呼=刚跑完、睡着=闲置久了解。**两种形态**：默认「多合一」——单只宠物在活跃会话间轮换（鼠标靠近暂停，名牌显示当前代表谁）；关掉设置里的「只显示一只宠物」即「harness team」——五只各盯一家（窄窗口自动换行排布）。点宠物跳回对应对话（含原生聊天会话），点名牌/数字/右键出任务列表（等你确认、新结果、进行中、账号额度、盯住/稍后提醒/标记已看），可拖出 Orca 窗口外、只按屏幕收边，后台时发桌面通知（只含项目/角色/状态，不含消息内容），额度按账号去重、5 小时/7 天窗口低量提醒。动画为 Metal 离线烘焙的精灵图集，常驻进程不占 GPU。

## License

[MIT](LICENSE)
