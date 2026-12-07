# Measuring performance

The phone gets warm after 5–10 minutes of play (#34). This page covers how to measure what the game costs, so each fix in #313–#320 can be checked against a baseline (#321).

There are five tools, from quickest to most realistic:

| Tool | What it measures | Where |
| --- | --- | --- |
| `tools/benchmark.gd` | CPU time of the per-frame work: sky, weather and Home art drawing, the island, the SkyView helpers, the drag snap search, the game screen's `_process`, and the frame a piece is dropped (the placement, the dealer and the save) | Headless, on a desktop |
| Perf monitor (`game/perf_monitor.gd`) | Frame rate, frame, process and busy times, draw calls, the CPU and GPU render time of the screen and the tower, node counts, render memory and the main custom monitors, for each screen | Debug builds, on the device |
| Custom monitors (`game/custom_monitors.gd`) | Game counters (cubes drawn, snap search, tower renders, sky and island rebuilds…), graphed live next to the engine's | Debug builds, in the editor's Debugger › Monitors |
| Benchmark scene (`game/bench_run.gd`) | The perf monitor's numbers for a fixed, scripted worst case, the same on every run, plus a leak check, written to one JSON file per run | Debug builds, on the device or a desktop |
| Xcode Instruments | Energy, thermal state, GPU and CPU time across the whole app | On the device |

## 1. CPU benchmark (desktop)

```sh
godot --headless --path . --script res://tools/benchmark.gd
```

Options: `--frames=N` (frames per drawing case, default 120), `--calls=N` (calls per function case, default 2000), `--only=sky,home_art,island,sky_view,snap,place,main`, `--fills=30,60,75` (the tower fills the `place` section runs at, as percentages) and `--csv=PATH`. A full run takes about a minute.

Each row is one case. It shows how many times the case ran, and the average, 95th-percentile and worst time of one run in microseconds. Headless has no GPU, so this covers only the CPU side, and a desktop is several times faster than a phone. Only compare runs from the same machine, and close other heavy apps first. Look at the averages; a single worst time is often noise.

To compare a change, run it on `main` and on your branch with `--csv`, then diff the two files.

**The `place` section** (#369) covers the frame the player drops a piece, which nothing measured before — which is how the costs in #367 and #368 went unnoticed. It plays one scripted move on a tower of each fill in `--fills` and times, as its own case: `Game.place()` on a move that clears a line and on one that clears nothing, the line scan, the game-over check, `Dealer.deal()`, `Game.to_dict()`, `Config.signature()` and `SaveFile.write()`. Every row is named after the fill the tower reached, so `place 60% Dealer.deal` is one case at one fill.

`Game.place()` is a move's whole core cost — it snapshots the game for the undo, clears the lines through the piece, and runs the game-over check — and the rows under it are those parts on their own. The cases that change the game are put back between calls, and the reset isn't timed.

The towers are built cell by cell, lowest first in a column picked at random, as play stacks them, with a hole left now and then (a piece may overhang, and a clear leaves what was above it floating). No cell is kept if it fills a line, because **no tower with a full line in it can be reached in play**: the line clears the moment it fills. That caps a line-free tower at 10 of every 12 cells — each line of 6 needs an empty, so each 6×6 layer needs 6 — and this stacker reaches about 77%. Ask `--fills` for more and it fills the rest without the rule and says so in the output: those rows are a stress case, not a state the game can be in.

## 2. Perf monitor (on the device)

Debug builds add the monitor to the game screen. Export templates built with Debug, and runs from the editor or from Xcode, are debug builds. Release builds and the headless tests never run it.

- Every 5 seconds it prints one `[perf]` line per screen seen in that window to the console. In Xcode the console is the debug area, and in the editor it's the Output panel.
- It appends the same numbers as rows to `user://perf.csv`. On iOS, get the file from Xcode › Window › Devices and Simulators › the app › ⚙ › Download Container…, under `AppData/Documents/` or `AppData/Library/Application Support/`. On a desktop it's in the app's user data folder, which the first `[perf]` line prints.
- **F3** or a **three-finger tap** shows or hides a small overlay with the latest lines.

The screens are `home`, `stats`, `settings`, `tutorial`, `game_over`, `drag` (a piece being dragged), `game_active` (an animation, turn or sky fade running, at the active frame cap) and `game_idle`.

A `[perf]` line reads:

```
game_idle 5.0s 30fps (cap 30) frame 33.3/33.4/33.5ms process 0.14/0.15ms busy 28.79/29.93ms cpu 0.24/0.26ms wait 28.55ms draws 370 prims 24503 render cpu 0.10 gpu 0.00ms tower cpu 0.00 gpu 0.00ms renders 1/s cubes 4 snaps 0 nodes 717 objects 2976 orphans 0 mem tex 26.1 video 127.2 buf 11.4MiB
```

That line is a real one, and it is the shape to expect: 28.79 ms of `busy` against 0.24 ms of `cpu`. The game is doing almost nothing and waiting for the rest of the frame.

| Field | Meaning |
| --- | --- |
| `fps (cap)` | Frames per second actually drawn, and `Engine.max_fps` (the frame cap) |
| `frame` | Time from one frame to the next, avg/p95/max. Mostly set by the cap. |
| `process` | Every node's `_process`, avg/p95 |
| `busy` | The whole window from the start of the frame to the end of drawing, avg/p95. **Wall time, not work**: it counts whatever the main thread spends blocked on the driver, the GPU or present. At a fixed frame cap it goes *up* as the work goes *down*, because the frame submits sooner and then waits longer. Read it as how much of the frame budget is used up before the frame is done, and never as a cost. |
| `cpu` | The work on its own, avg/p95: `process` plus the measured render CPU of the root and tower viewports. **This is the field to compare before and after a fix** (#353). |
| `wait` | `busy` minus `cpu`: the part of the window spent waiting. Large and growing here with a flat `cpu` means the frame is pacing or GPU-bound, not that the game got slower. |
| `draws`, `prims` | Draw calls and primitives per frame, 2D and 3D together |
| `render cpu/gpu` | The main screen's render time: 2D sky, weather and UI |
| `tower cpu/gpu` | The tower's 3D SubViewport. 0 while it is hidden (on Home). |
| `renders`, `cubes`, `snaps` | Tower renders per second, solid cubes and the drag's snap origins, from the custom monitors (section 3) |
| `nodes`, `objects`, `orphans` | Nodes in the tree, all objects, and nodes outside the tree. Everything is built at startup and kept, so all three are flat and the same on every screen: [Node count](#node-count) says what they are made of. If they climb over a long session, something leaks (tweens, rubble, toasts); orphans are the clearest sign. |
| `mem tex/video/buf` | Texture, video and buffer memory in MiB. The tower's SubViewport at native resolution with 4× MSAA shows up here, so #313's scale and MSAA changes should too. |

The CSV has every average plus the p95 and max for frame, process, busy and CPU time. `target_fps` is the frame cap `FramePacer` set (`Engine.max_fps`), for checking #315.

The log is appended to across launches, so a file written by a build with different columns is moved aside to `perf-1.csv`, `perf-2.csv` and so on, and a new `perf.csv` is started with this build's header (#354). Before that, such a file kept its old header while new rows carried extra columns: the 2026-12-03 container had a 24-field header over 246 rows of 33 fields, and the nine undeclared columns were the ones that verify Steps 3 and 4 of #34. If you meet an older log, check the field count of a row against the header before trusting either.

Measuring render time costs a little itself, so compare monitor numbers with other monitor numbers, not with a release build.

## 3. Custom monitors (debug builds)

The same debug builds register Qubist's own counters with `Performance.add_custom_monitor()` (#327). In the editor they show under **Debugger › Monitors**, in a `qubist` group next to the engine's monitors, and can be graphed live, on a desktop run or a remote-debug run on the phone. The perf monitor logs the main ones (`renders`, `cubes`, `snaps`), and the benchmark scene snapshots all of them. Release builds and the headless tests don't register them.

**A viewport that has just been shown needs two frames.** The tower's
SubViewport draws nothing on the frame its container goes from hidden to
visible, so a single `TowerView.request_render()` there is spent on a frame
that produces no picture: the tower stayed blank for a whole second, until
the `IDLE_REFRESH_SECONDS` net drew it (#359). Anything that shows or
resizes the viewport asks for two frames, `request_render(2)`. Gating
renders anywhere else, watch for the same trap.

Counters marked /s are counted where the work happens (`game/perf_counters.gd`, one bool check and an integer add) and turned into a rate once a second, so they add nothing per frame. Each reads 0 when what it counts isn't there: no drag, or the tower hidden on Home.

The **CSV** column below says whether the counter also reaches `perf.csv`. The ones that don't are editor- and benchmark-only: graph them in Debugger › Monitors, or take them from the benchmark scene's JSON. Until #357 only three were logged, which is why the 2026-12-03 device run could not answer the #336, #339, #343 and #345 checkboxes.

| Monitor | CSV | What it tells you |
| --- | --- | --- |
| `tower/solid_cubes` | yes | Placed cubes drawn solid. More cubes, more tower GPU time. |
| `tower/crumbling_cubes`, `tower/rubble` | no | Cubes shaking and rubble pieces during the loss crumble |
| `tower/faded_cubes` | no | Cubes drawn faded (in front of the ghost, or outside the slice): the transparent pass |
| `tower/clearing_cubes` | no | Cubes breaking up in a line clear |
| `tower/renders_per_sec` | yes | How often the tower's SubViewport renders. Since #338 it reads about 1 while nothing moves and the frame rate while something does. On 2026-12-03 idle it read **1.00** against 29.99 before, which is the #338 check. |
| `drag/snap_origins` | yes | Legal origins (after the tutorial's limit) the last snap search checked, while dragging |
| `drag/snap_searches_per_sec` | yes | How often `Rules.legal_positions` runs *at a drag's start*. Since #316 a drag searches once instead of on every touch-move, and since #355 the search is usually done before the drag begins, so this should read about 0: a reading above that means a drag paid for its own search, because the tower changed after the spots were prepared. |
| `drag/spots_prepared_per_sec` | yes | How often `Rules.legal_positions` runs ahead of a drag, on the game screen's quiet frames (#355). One per tray piece after every change to the tower, so a move costs three. |
| `drag/snap_search_usec` | yes | How long the last `Rules.legal_positions` took, in µs, whichever of the two ran it, while dragging |
| `drag/start_usec` | yes, with a p95 and max | The whole of `DragController.start()` in µs, while dragging: the search when one ran, the projection, the ghost meshes and the block refill — everything the drag's first frame adds. The field to read for #355; its max is the costliest drag start in the window. |
| `sky/falling` | no | Petals, leaves, snowflakes and seeds drawn in the last frame, across every weather view |
| `sky/crossfading` | yes | 1 while a season or time-of-day crossfade runs, else 0 |
| `sky/shape_rebuilds_per_sec` | yes | Sky canvas items redrawn, each of which rebuilds its shapes on the CPU (#314, #318): the backdrop's gradient, each backdrop part (`DrawUtil.Part`) and the weather layer. Since #314 the gradient and most parts redraw only on a view, crossfade or size change; each frame only the weather, plus the aurora, birds and Santa when they show, redraw. Under Reduce Motion it is 0 while nothing changes. Every visible view counts, so Home over the game counts both. |
| `island/mesh_rebuilds_per_sec` | yes | Island top mesh rebuilds. Since #317 the mesh is built once when the game screen sets up, and a sky change or crossfade only recolours its materials, so this reads 0 during play. |
| `ui/label_updates_per_sec` | yes | Label text, label colour and on-screen modulate writes from the game screen and sky text (#319). Writes, not changes, so a value written every frame unchanged still counts. |
| `frame/max_fps` | as `target_fps` | The cap `FramePacer` set (`Engine.max_fps`), for #315 |
| `frame/tweens` | yes | Tweens running. A count that keeps climbing is a leak. |

## 4. Benchmark scene (debug builds)

Scenarios A–D depend on what happens to be on screen: the sky, how full the tower is, and whether a clear or crumble happens. The benchmark scene (#326) puts the heaviest things on screen the same way every time, with a fixed seed. That gives a worst-case number you can compare from run to run and from phone to phone.

Start it in either of these ways:

- **Settings › Debug › Run benchmark.** The Debug card only exists in debug builds.
- **`--benchmark` on the command line.** In Xcode, add it under Product › Scheme › Edit Scheme… › Run › Arguments Passed On Launch. On a desktop, run `godot --path . -- --benchmark`.

| Option | Meaning |
| --- | --- |
| `--runs=N` | Measured runs (default 1). The report gives the median of each phase. |
| `--bench-seconds=S` | Seconds per run (default 60) |
| `--commit=SHA` | The commit, for the report. A desktop run from the project folder reads it from git; on a phone, pass it. |
| `--bench-quit` | Quit when done |

It takes over the game screen, runs its phases at the active frame cap, and then goes back to where you started it. Your saved game, stats, streak, onboarding and analytics are left alone. A **Stop** button ends it early, and the report marks the run as stopped.

Before the first run, a short warm-up pass goes through every phase without measuring, so shaders compile and caches fill. Then each run plays these phases. Every phase after `sky` keeps the winter night with Santa, the heaviest backdrop.

| Phase | Share | What's on screen |
| --- | ---: | --- |
| `sky` | 20% | Winter night with Santa and snow. It crossfades to a fall sunrise (leaves) and back, which covers the sky, weather and island crossfades. The tower is empty. |
| `tower_full` | 15% | A nearly full tower (356 of 432 cubes, no full line). It turns four quarter turns and is sliced for the second half. |
| `clear` | 20% | One move that clears 9 lines (a 4-long bar on the floor), repeated as soon as the last clear has played |
| `drag` | 25% | An L, S and T piece, each dragged in turn over a mid-game tower (25 seeded random moves) along a fixed loop, with the tower sliced. The drag is dropped for a frame between pieces, as a finger must be, so the next drag's spots are prepared on that frame (#355) and each drag starts from them (#316) rather than searching; the cached spots are re-projected as the camera moves, and the ghost and faded cubes show. |
| `crumble` | 20% | The loss crumble of the nearly full tower, repeated |

While it runs, the perf monitor files frames under `bench_<phase>` (`bench_warmup` for the warm-up), so they show up in the `[perf]` lines and `user://perf.csv` like any other screen. At the end it prints a table to the console:

```
[bench] phase          fps    busy avg/p95 process avg/p95  rgpu ms  tgpu ms  draws  leaks
[bench] sky           ...
```

It also writes `user://bench/<start time>.json`. You get the file the same way as `perf.csv`. The file holds:

- `meta`: the device, OS and version, CPU, Godot version, renderer, commit, seed, run length, and the settings that change the numbers (Reduce Motion, frame caps, MSAA, 3D scale, screen size).
- `phases`: for each phase, the median `summary` (the same fields as a `perf.csv` row), each run's summary, and a snapshot at the start and end of each run with nodes, objects, orphan nodes, static, texture, video and buffer memory, and any `qubist/*` custom monitors (#327).
- `leaks`: each phase ends the way it started, so any growth past a small allowance is listed here and printed as a warning. Nodes and orphan nodes must come back exactly. Objects may grow by up to 64 and memory by up to 1 MiB.

Frame, process and busy times come from the perf monitor's per-frame samples, not `Performance.TIME_*`, which only update about once a second. Physics time is left out, since Qubist doesn't use physics.

To compare two runs, for example `main` against your branch on the same phone:

```sh
godot --headless --path . --script res://tools/bench_compare.gd -- a.json b.json
```

It prints each phase's fps, frame p95, process, busy, render and tower GPU, draws, primitives and memory in both files, with the change. Anything more than 10% worse is marked `WORSE`. `--threshold=0.05` changes the cut-off, and `--strict` exits with code 1 if anything is worse. Check the two header lines first: only compare runs from the same device with the same settings.

CI runs every phase headless on short timings (`tests/smoke_bench.gd`). This only checks that the scene still loads, finishes and gives the game back. It doesn't check timings, since CI machines vary too much and headless has no GPU.

Godot can't read the thermal state or battery level, which matter most for #34. Those need a small iOS plugin (`ProcessInfo.thermalState`, `UIDevice.batteryLevel`). Until then, read them from Instruments (section 5).

## 5. Xcode Instruments (on the device)

Build and run from Xcode as in [ios-device-build.md](ios-device-build.md), then use Product › Profile, or attach Instruments to the running app:

- **Power Profiler** (or **Energy Log** on older Xcode): energy impact and CPU/GPU/display share over time. This is the closest to "is it getting hot".
- **Metal System Trace**: GPU time per frame and per pass. Use it for the tower's shadows and MSAA (#313).
- **Time Profiler**: which native and script functions take the CPU.
- Xcode's debug navigator gauges (CPU, GPU, Energy Impact) give a quick read without Instruments.

Read the thermal state (nominal, fair, serious, critical) from the Power Profiler's thermal track.

Godot's remote debugger also works on the device. Run from the editor with Remote Debug, then use Debugger › Profiler (script time per function), Visual Profiler (CPU/GPU per render step) and Monitors.

## Scenarios

To get comparable numbers, start each one from a cold app with the phone at room temperature, not charging, and at a fixed brightness (auto-brightness off) with Low Power Mode off. Note the phone model, iOS version, battery level and commit (`git rev-parse --short HEAD`); the log doesn't record the commit.

**Don't leave the cable in.** A phone plugged into the Mac charges, which spoils the battery drop and changes how warm it gets. Pair once over the cable, then in Xcode › Window › Devices and Simulators select the phone, tick **Connect via network**, unplug, and run from Xcode over Wi-Fi. To record D without Xcode at all, use the phone's own trace (Settings › Developer › Performance Trace) and open it in Instruments afterwards.

**One scenario per launch.** `user://perf.csv` keeps growing across runs and doesn't know the scenario. Each launch gets its own `session` timestamp, so quit the app fully between scenarios and note which session is A, B, C and D. Skip the first 5-second window after a launch, which includes start-up.

| Scenario | Steps | Look at |
| --- | --- | --- |
| A. Idle game | Continue a game and leave it for 2 minutes | `game_idle` busy and tower GPU, energy impact |
| B. Home | Leave Home open for 2 minutes | `home` busy and render GPU, energy impact |
| C. Dragging | Drag a piece around over the tower for 30 seconds without dropping it | `drag` busy p95, fps |
| D. Session | Play normally for 10 minutes | Battery drop, thermal state reached, energy impact over time |

Record the sky's season and time of day too: winter nights and fall mornings draw the most.

## Baseline

### Desktop benchmark

On a MacBook Pro 16" 2019 (i9-9880H), Godot 4.7.2, before any of #313–#320. Times are averages in microseconds. The second column is a re-run on 2026-11-28 at `89027e8`, still before any of the fixes, and shows how much two runs on the same machine can differ.

| Case | avg µs | 2026-11-28, `89027e8` |
| --- | ---: | ---: |
| Sky backdrop draw, per view (16 season × time views) | 600–1800 (winter night the most) | 400–1620 (winter night the most) |
| Sky backdrop draw, crossfade / Christmas | ~2150 / ~1500 | ~1480 / ~1260 |
| Sky weather draw, per view | 70–550 | 70–900 (fall sunrise ~1520, from one 128 ms spike) |
| Sky weather draw, crossfade | ~930 | ~690 |
| Home art draw, building | ~1650 | ~2400 (p95 ~6000) |
| Island `_process`, steady / crossfade | ~15 / ~175 | ~10 / ~165 |
| `Rules.legal_positions`, one piece, empty / mid-game tower | ~2700 / ~2100 | ~3200 / ~2330 |
| Game screen `_process`, Home / idle game | ~550 / ~540 | ~400 / ~390 |

Rules speed from the bot simulator on the same run (`tools/simulate.gd -- --games=5 --bots=random,mixed`, seed 1): random bot 5 games in 2.2 s (~4.7 ms per move), mixed bot 5 games in 9.8 s (~8 ms per move). Most of a move is `Rules.legal_positions`, so this is a quick before/after check for #316. Leave out the greedy bot for timing, since its games run much longer.

The snap search stands out. A drag runs it on every touch-move, so on a phone dragging can cost several milliseconds per touch event (#316).

After #314 (sky parts drawn once, then moved and faded), same Mac, 2026-11-29, before and after on the same run. Since #314 the backdrop rows time its whole frame: the update in `_process`, the gradient and the parts it repainted.

| Case | before µs | after µs |
| --- | ---: | ---: |
| Sky backdrop, per view | 340–770 (winter night the most) | 170–400 (winter night the most) |
| Sky backdrop, crossfade / Christmas | ~1065 / ~800 | ~400 / ~300 |
| Sky weather, per view | 50–280 | 40–210 (snow the most) |
| Sky weather, crossfade | ~535 | ~235 |

### Placement path (the drop frame)

Same Mac, Godot 4.7.2, `--only=place` with the default options, 2026-12-06 at `03fe5db`. Averages in microseconds, of two runs on the same machine; where the two differed by more than a tenth, the range is given. This is the first baseline for this path (#369).

| Case | 30% full | 60% full | 75% full |
| --- | ---: | ---: | ---: |
| `Game.place()`, the move clears a line | 146 | 147 | 158 |
| `Game.place()`, the move clears nothing | 357–381 | 699 | 809 |
| `Rules.full_lines_through()` on the move's cells | 38–42 | 46 | 43 |
| `Rules.has_any_legal()`, per piece over all 81 | 190 | 466–495 | 602 |
| `Rules.has_any_legal()`, whole tray of 3, no early exit | 740 | 1451–1543 | 1783 |
| `Game.check_game_over()`, stops at the first piece that fits | 35–40 | 36 | 35–38 |
| `Dealer.deal()` | 247–259 | 520 | 782–923 |
| `Game.to_dict()` | 9–10 | 11 | 10 |
| `Config.signature()` | 0.3 | 0.2 | 0.3 |
| `SaveFile.write()` | 709–936 | 641–736 | 714 |

What the rows say:

- **The placement itself is flat and cheap.** `Game.place()` on a clearing move is ~150 µs at every fill: the grid writes, the line scan (~40 µs) and the undo snapshot (~10 µs) don't care how full the tower is.
- **What grows with the tower is the searching.** `Dealer.deal()` triples from 30% to 75% full, and a whole-tray `has_any_legal()` scan — what the game-over check costs on the frame the game ends — goes 0.7 → 1.8 ms. Both are #368's target.
- **The move that clears nothing costs 2–5× the one that clears a line**, and the whole difference is the game-over check that follows it: timed on its own, that check is 43 µs after the clearing move against 297 µs after the quiet one at 30% full, and 40 against 738 µs at 75%. A clear frees six cells, so the check finds its first legal spot sooner. `check_game_over()`'s own row is cheap for the same reason — it stops at the first piece that fits, which on any tower but the fullest is the first one it asks.
- **`Config.signature()` is no longer in the picture.** It is 0.2–0.3 µs since #367 cached it, and `Game.to_dict()` ~10 µs with it. #367 measured 889 µs for the signature and 960 µs for a `to_dict()` that paid it, twice per placement.
- **The save is the dearest single thing on the frame**, at ~0.7 ms for `SaveFile.write()` — JSON for 432 cells, a temporary file and a rename. A 75%-full drop frame that also refills the tray comes to about 1.7 ms of core CPU on this desktop, against a 16.7 ms budget; the phone is several times slower.

**Stress fills.** `--fills=85,92` asks for towers fuller than play can reach, so the stacker leaves full lines in and says so in the output. They are kept here because this is where #368's figures came from, and they line up:

| Case | 85% full | 92% full | #368 |
| --- | ---: | ---: | --- |
| `Dealer.deal()` | 2488 | 5998 | 2.5 ms at 85%, 6.3 ms at 92% |
| `Rules.has_any_legal()`, per piece over all 81 | 756 | 796 | 661 µs at 85% |
| `Rules.has_any_legal()`, whole tray of 3 | 1781 | 1696 | 2.7 ms for the 3-piece game-over check at 85% |
| `Game.place()`, the move clears a line | 147 | 159 | — |

No `clears nothing` row: on towers that full, every move the tray can make clears a line, and the section leaves the case out and says so.

### Desktop perf monitor (debug, windowed)

Same Mac, spring day:

| Screen | fps (cap) | busy avg ms | draws | render gpu ms | tower gpu ms |
| --- | --- | ---: | ---: | ---: | ---: |
| `home` | 29 (30) | 21.4 | 828 | 0.8 | — |
| `game_idle` | 30 (30) | 6.5 | ~400 | 0.4 | 6.2–6.5 |

### Node count

Nothing is built or freed as you move around the app. The game screen, Home and Stats are all in the tree at once, hidden rather than freed (#240), each with its own sky backdrop, and every sky part is built in `SkyBackdrop._init()` and kept (#314). So `nodes` is flat: the same figure on every screen, whatever the tower holds, from the first frame to the last. Any climb over a session is a leak.

Counted headless on `scenes/main.tscn` at `8202360`, as the node budget in `tests/smoke_main.gd` counts it — the game screen and its children. The `[perf]` line's `nodes` is `Performance`'s count of the whole tree, a handful higher: 712 headless, and 717 on the 2026-12-03 device run, where a debug build with a screen also hangs the perf monitor and the custom monitors (#321, #327) off the game screen.

| What | Nodes |
| --- | ---: |
| 3 sky backdrops × 116 parts | 348 |
| The rest: the three screens, the Settings sheet, the tray, the cards and the tower with its island | 358 |
| **Total** | **706** |

A backdrop's **116** parts: per view slot (`SkyBackdrop.SLOTS` is 2, so the outgoing view can crossfade) the sun's glow, rays and disk, 46 stars, the aurora, the moon's glow and body, one bird flock and 3 mist banks — 56 each — plus 3 clouds and Santa, shared by both slots. All 116 exist whatever the sky shows. A view change, a crossfade and Christmas move, fade and repaint the parts that are already there; none of them builds or frees one.

The loading view holds a fourth backdrop (127 nodes in all) and frees itself when its fade ends, so `nodes` peaks at about 840 during the hand-off before settling.

**Where the jump between the two device runs came from** (#356). The same count headless at the 2026-11-28 commit (`dfe1a59`) is 356, against 706 now: the +350 the device saw between its Home rows (367 → 717), attributed:

| Fix | Nodes | What it retains |
| --- | ---: | --- |
| #314 (#339): sky parts drawn once, then moved and faded | +348 | 116 parts × 3 backdrops |
| #235 (#351): the line-clear burst and the crumble moved out of `TowerView` | +2 | one node each |
| #318: cached `SkyView` layers, features and colours | 0 | plain objects, no nodes |

This is the trade that let Home hold its 30 fps cap, and it costs no memory — idle static memory fell 94.0 → 87.8 MB over the same two runs.

`objects` rose with the nodes, 2597 → 2972 on the device and 2742 → 3113 headless. A node is an object, so the parts are most of it: a backdrop costs 118–120 objects — its 116 parts, itself, and the shapes it triangulates once (the reindeer's body and head). The rest is built once too: 5 for the weather's petal, leaf and wing shapes, and `SkyView`'s cached layers (#318).

**What catches a regression.** Growth *during* a run is already caught by the benchmark scene's leak check, which requires nodes to come back exactly (section 4). What was missing is the startup baseline, so CI now checks that too:

- `tests/smoke_main.gd` (`_check_node_count`): 3 backdrops of exactly 116 parts each, the whole screen under a `NODE_BUDGET` ceiling of 900, and the count unmoved by a view change, a crossfade or Christmas. The parts are counted exactly, since that is the figure that doubled; the rest of the tree is held under a ceiling so ordinary UI work doesn't have to edit a test.
- `tests/test_sky_backdrop.gd`: one backdrop's part count, broken down by feature, and that 16 views, their crossfades and Christmas never add or free one.

If a change moves these figures for a reason, update the tables here and the budget in the test together.

### Device

To fill in from scenarios A–D on a phone. These are debug builds with the monitor on, so compare them with later device rows, not with a release build. Put the sky's season and time of day under Sky, and the CSV's `session` timestamp under Session.

Numbers from `perf.csv` are the median of the scenario's 5-second windows, with the range in brackets. The first window after a launch is skipped.

`cpu avg ms` is the field to compare, not `busy avg ms` — see the `busy` and `cpu` rows in section 2. The 2026-11-28 and 2026-12-03 rows predate `cpu_ms` in the log (#353), so theirs is derived per window as `process_ms + root_cpu_ms + tower_cpu_ms`, which is what the field now records. The 2026-11-26 rows have no usable `process_ms`, so they have none.

**First pass (2026-11-26 and 2026-11-28): use with care.** These rows are something to work from, not a clean baseline:

- **Metal API Validation was on** (Xcode's default for a Debug run). In the Time Profiler traces, 70–75% of CPU samples pass through the validation layer, so busy times are inflated, most of all on draw-heavy screens like Home. Turn it off for the clean re-run (Product › Scheme › Edit Scheme › Run › Diagnostics).
- **The commit wasn't recorded.** The commits shown are `HEAD` at the time of the run.
- **Render and tower GPU read 0** on iOS. The Metal backend doesn't seem to report viewport GPU times, so these need Instruments (Game Performance or Metal System Trace).
- **Energy impact** comes from the Power Profiler's per-subsystem impact (CPU / GPU / display). Only one run recorded it, and its perf data wasn't downloaded. The phone was charging during that run (0.0 %/hr drain, brightness 17%), so it has no battery drop either.
- **Scenario setup varied.** The 2026-11-28 A run was a fresh game (tutorial, 4 cubes), so it's lighter than the 2026-11-26 run. A and C on 2026-11-28 share one launch, told apart by `scene`. That container had no `settings.json`, so its sky is unknown.

| Date | Device | iOS | Commit | Session | Sky | Scenario | fps (cap) | busy avg ms | busy p95 ms | cpu avg ms | draws | render gpu ms | tower gpu ms | Energy impact | Thermal | Battery drop |
| --- | --- | --- | --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- | --- |
| 2026-11-26 | iPhone 15 Pro | 27.2.1 | `85671c5`? | 23:25:36 | winter night, Christmas | A. Idle game | 30.0 (30) | 27.5 (27.2–29.7) | 27.7 (27.5–33.3) | — | 536 (534–645) | — | — | — | — | — |
| 2026-11-26 | iPhone 15 Pro | 27.2.1 | `85671c5`? | 23:29:53 | winter night, Christmas | B. Home | 13.3 (11.4–15.0) (30) | 74.1 (62.4–84.5) | 75.9 (63.7–87.8) | — | 1897 (1894–2114) | — | — | — | — | — |
| 2026-11-26 | iPhone 15 Pro | 27.2.1 | `85671c5`? | not downloaded | winter night, Christmas | B. Home (Power Profiler, 23:51) | — | — | — | — | — | — | — | CPU 2.0, GPU 1.0, display 1.9 | Nominal | — (charging) |
| 2026-11-26 | iPhone 15 Pro | 27.2.1 | `85671c5`? | 23:44:22 | winter night, Christmas | C. Dragging | 48.8 (40.0–53.2) (120) | 17.8 (16.9–20.7) | 21.0 (17.8–22.4) | — | 627 (597–707) | — | — | — | — | — |
| 2026-11-28 | iPhone 15 Pro | 27.2.1 | `dfe1a59`? | 22:17:31 | unknown | B. Home | 23.8 (15.7–30.2) (30) | 38.2 (27.8–60.3) | 51.3 (33.2–67.2) | 0.38 (0.22–0.56) | 1110 (778–1582) | — | — | — | Nominal → Fair after ~2 min | — |
| 2026-11-28 | iPhone 15 Pro | 27.2.1 | `dfe1a59`? | 22:53:15 | unknown | A. Idle game (fresh game) | 30.0 (30) | 16.2 (10.9–29.7) | 17.4 (11.4–33.2) | 0.19 (0.18–0.21) | 410 | — | — | — | Nominal | — |
| 2026-11-28 | iPhone 15 Pro | 27.2.1 | `dfe1a59`? | 22:53:15 | unknown | C. Dragging | 65.9 (63.6–80.3) (120) | 11.7 (11.6–11.9) | 12.6 (12.4–13.9) | 0.22 (0.18–0.24) | 472 | — | — | — | Nominal → Fair at the drop | — |
| 2026-12-03 | iPhone 15 Pro | 27.2.1 | not recorded | 21:14:55 | unknown | A. Idle game (fresh game) | 30.0 (30) | 28.8 (28.5–62.0) | 29.9 (29.4–33.4) | 0.24 (0.22–0.25) | 370 (366–376) | — | — | — | — | — |
| 2026-12-03 | iPhone 15 Pro | 27.2.1 | not recorded | 21:19:12 | unknown | B. Home | 30.0 (29.9–30.0) (30) | 31.8 (31.6–32.0) | 32.2 (31.9–32.5) | 0.29 (0.28–0.30) | 710 (701–721) | — | — | — | — | — |
| 2026-12-03 | iPhone 15 Pro | 27.2.1 | not recorded | 21:19:12 | unknown | C. Dragging | 60.0 (56.8–60.0) (60) | 13.8 (13.4–15.1) | 16.1 (16.1–16.4) | 0.20 (0.20–0.89) | 524 (521–528) | — | — | — | — | — |

What these first rows show so far (details in #324):

- **Home is the heaviest screen.** It's often below its 30 fps cap, with ~800–2100 draw calls. The Time Profiler puts most of the main thread in GDScript `_draw()` polygon redraws, plus a new vertex buffer for each polygon every frame (#314, #318).
- **The 3D tower barely registers.** It's ~0.2% of CPU samples in A and C, which makes #313 the least urgent fix.
- **Idle busy time steps up without more work — explained, and it is the metric.** In the 2026-11-28 A run, busy goes ~11 → ~18 → ~27.5 → ~29.7 ms over three minutes with draw calls pinned at exactly 410 and primitives at 68 719 the whole time. `busy_ms` is wall time to `frame_post_draw`, so it counts waiting; the derived `cpu` for those same windows is 0.19 ms and flat. The 2026-12-03 A run sits at 28.8 ms from its first window, which is the same plateau reached at once instead of slowly. Nothing was getting slower: the main thread was parked, and the number was measuring the parking. `cpu_ms` and `wait_ms` (#353) now separate the two.
- **Dragging can't reach 120 fps** and keeps the main thread ~88% busy (#315, #316). These rows predate #315, which lowered the active cap (`FramePacer.ACTIVE_FPS`) from 120 to 60; the 2026-12-03 drag row shows the cap of (60).

## Findings

### 2026-12-03 device run, after Steps 3 and 4 (#34)

The second pass on the iPhone 15 Pro, after all of #313–#320 landed on `main` on 2026-11-29. Scenarios A, B and C; **D was not run**, so #34's "no thermal throttle over a 10-minute session" still has no evidence either way. The commit was not recorded, there was no `settings.json` in the container so the sky is unknown, and Metal API Validation was not confirmed off — so the same care as the first pass applies.

**Read `cpu`, not `busy`.** Every scene's real CPU work is flat or better, while `busy` tells three different stories:

| Scenario | cpu before → after | busy before → after | draws before → after |
| --- | ---: | ---: | ---: |
| A. Idle game (fresh both times) | 0.19 → 0.24 ms | 11.6 → 28.8 ms | 410 → 370 |
| B. Home | 0.38 → 0.29 ms | 38.2 → 31.8 ms | 1110 → 710 |
| C. Dragging | 0.22 → 0.20 ms | 11.7 → 13.8 ms | 472 → 524 |

Home's CPU work fell 24% and dragging's 7%. Idle rose 0.05 ms in absolute terms, with 64% fewer primitives on screen. The 2.5x "regression" in idle `busy` is the metric, not the game: see the idle-busy bullet under [Device](#device) above.

**What the counters settle.** Scenario A and C were both nearly empty towers (`solid_cubes` 0 → 4), so they are comparable.

- **#338 works.** Idle `tower_renders_per_sec` 29.99 → **1.00**, which is the checkbox exactly ("about 30 to about 1"). During a drag it reads 59.97, so it still renders every frame while something moves. Its memory saving is real too: idle texture 35.7 → 26.1 MiB, video 140.5 → 127.2 MiB, static 94.0 → 87.8 MiB.
- **#335 works.** Drag `target_fps` 120 → **60**, and the pacing is transformed: `frame_ms` was 12.5–15.7 ms and wandering 63–80 fps, and is now pinned at 16.667 in every window. A lower number, delivered far more evenly.
- **Home holds its cap.** fps 26.6 (19.2–30.0) → 29.99 (29.94–30.00), frame p95 51.4 → 33.4 ms, and the 779↔1574 draw-call oscillation from the sky crossfades is gone — draws now sit at 710 (701–721) every window. Primitives rose 34.1k → 43.0k, which is batching: 36% fewer, larger draw calls.
- **No leaks.** `orphan_nodes` 0 in every window of both sessions, `objects` flat within each.
- **#336, #339, #343 and #345 could not be checked.** Their counters were not in `perf.csv` at the time (#357).

**Two real regressions.**

- **The first frame of a drag costs about 121 ms** (#355): `frame_ms_max` 17.7 → 121.4 and `tower_cpu_ms` 0.027 → 0.713 on the first drag window, where the worst drag frame in the whole 2026-11-28 scenario was 34.7 ms. About seven dropped frames on first touch. The shape matches #316 moving the snap search to the drag's start. See [the first drag frame](#the-first-drag-frame-355-2026-12-05) below for what was done about it.
- **Node count 367/370 → 717, flat in every scene** (#356), with `objects` 2597 → 2972. Not a leak — constant in both sessions, on Home and in game, with an almost-empty tower. It is the trade #314 / #318 / #339 made, turning per-frame CPU drawing into retained nodes, and it is why Home now holds 30 fps. Since attributed and intended: +348 of it is the sky's parts (116 per backdrop, 3 backdrops) and +2 the burst and crumble nodes #351 moved out of `TowerView`; #318 retains no nodes at all. The count is the same on every screen in both builds, so the 3 by which the 11-28 `game_idle` row sat above its Home row were transient. See [Node count](#node-count) for the figures and the CI checks that now hold them.

**One tooling problem.** `perf.csv` had a 24-field header over 246 rows of 33 fields, because the header is written once and `FIELDS` had grown since (#354, now fixed by moving a mismatched log aside). The nine undeclared columns were the ones that verify Steps 3 and 4.

The Instruments traces from this run could not be read: `xctrace` 16.0 (Xcode 26.5, build 17F42) segfaults on `--toc` and on every direct `--xpath` for all of them, and they declare more runs than they carry data for. They are Time Profiler recordings — `time-profile`, `time-sample`, `device-thermal-state-intervals`, `potential-hangs`, `context-switch-sampling` — with no Metal or GPU tables, so render and tower GPU time still need a separate Metal System Trace.

### The first drag frame (#355, 2026-12-05)

The 2026-12-03 run put one 121 ms frame on the first window of a drag (the bullet above). Three things land on that frame, and without a device to measure on, all three were taken off it rather than one being guessed at:

1. **The snap search.** `Rules.legal_positions` moved to the drag's start in #316, which concentrated the whole scan into one frame. `DragController.prepare()` now runs it before the drag instead, one tray piece per quiet frame, driven by the game screen (`_can_prepare_spots`). `Grid.revision` goes up on every change to the cells, so everything prepared is dropped the moment the tower changes and a drag never snaps against a stale tower.
2. **First use of the ghost and faded passes.** `TowerView.warm_passes()` draws a sub-pixel ghost shell, ghost line and faded cube for two frames just after the game screen sets up, so the renderer builds those pipelines while the loading view and Home still cover the game. `main._update_tower_rendering` forces `UPDATE_ONCE` for those frames, since the container is hidden and `UPDATE_WHEN_VISIBLE` would draw nothing. A real fill of either pass ends the warm-up, so the warm-up geometry and the game's own never draw in one frame.
3. **The faded cubes' buffer.** The three block multimeshes are sized for every cell the grid can hold, once in `setup()`. A fill now only writes transforms and moves `visible_instance_count`, where it used to grow `instance_count` — a buffer reallocation that first happened on the drag's first frame, when faded cubes appeared.

**Desktop before/after**, MacBook Pro 16" 2019, Godot 4.7.2, windowed debug, six drags over a tower with a few cubes, each placed so the next drag faces a changed tower. `start()` is `DragController.start()` timed on its own; `busy` is to `frame_post_draw`, as the monitor measures it.

| | `main` | this change |
| --- | ---: | ---: |
| `DragController.start()` CPU, per drag | 3.85–5.91 ms | 1.09 ms, then 0.13–0.18 ms |
| `busy`, worst drag-start frame | 4.21 ms | 4.59 ms |
| `busy`, mean drag-move frame | 4.04 ms | 4.29 ms |

Starting a drag costs about a thirtieth of what it did, and what is left is the ghost meshes and the block refill, not the search. The first drag of a session still costs 1.09 ms, which is other first-time work inside `start()`. Idle `_process` in the desktop benchmark went 640 → 651 µs average: three searches spread over the frames after each move, which is within this machine's run-to-run noise.

**What the desktop could not show.** The 121 ms itself does not reproduce here. With the shader cache deleted, the drag's first frame is no more expensive than the rest (`busy` 8.8 ms on the start frame against 16.3 ms steady, at the 60 fps cap). This Mac is an Intel one, so Godot has no Metal backend to run — `--rendering-driver metal` is not a valid option on it — and the iOS renderer is the one place the shader-compile theory could be tested. So fix 2 is a precaution on this evidence, not a measured win; fix 1 is measured above, and fix 3 is a strict improvement either way.

**What the device run still has to answer.** Scenario C on the phone, with `drag/start_usec` and `drag/spots_prepared_per_sec` now in `perf.csv` (#357 added the first two snap counters; these two are new here):

- `drag_start_usec_max` against the 121 ms. If it is small and `frame_ms_max` is still large, the cost is on the render side — shader compilation — and fix 2 is what to look at. If it is large, it is still CPU in `start()`.
- `snap_searches_per_sec` should read about 0 during a drag, and `spots_prepared_per_sec` should be non-zero on the frames after a move.
- `frame_ms_max` on the first drag window, against the 16.667 ms the rest of the window sits at, and against the 121.4 ms before.
- The steady-state win from #335/#336 has to survive: `frame_ms` pinned at 16.667 with `target_fps` 60.

The Device table above has no row for this yet.

### The refill frame: the fit memo and the hole-driven scan (#368, 2026-12-06)

`Dealer.deal()` rerolls up to six trays and asks `Rules.has_any_legal()` about
up to three pieces each time; `Game.check_game_over()` then asks about the
whole tray again. Both get dearer as the tower fills, which is when they run
most. Two changes, kept apart here because the first did not do what the issue
expected of it.

**1. A fit memo per grid revision.** `core/fit_memo.gd` remembers whether a
piece fits, keyed on `Grid.revision` and dropped whole when the tower moves
on. `Game` owns one, `Dealer.deal()` takes it, `check_game_over()` goes
through it, and `DragController._spots()` hands over what its idle-frame
search already found (#355).

On its own this barely touched `deal()`. The issue's premise was that rerolls
re-test the same pieces, but one deal draws 18 pieces from a bag of 81, so the
same piece rarely comes up twice. What the memo removed is the repetition
*between* the deal and the game-over check that follows it on the same tower.

**2. A hole-driven scan.** `Rules._scan()` now has two ways round the grid and
takes whichever has fewer candidates: `_scan_origins()`, every origin the
piece's bounding box can take, or `_scan_holes()`, only the origins that land
the piece's first cube in an empty cell. Every cube of a placed piece sits in
a hole, so a legal origin always puts that one cube in one of them and no spot
is missed; two holes never give the same origin, so none is tried twice.
`Grid.empty_cells()` lists the holes floor-up and taking the same offset off
each of them keeps that order, so the origins still come out floor-up without
sorting, which `DragController` and `main.autoplay_one_move` both rely on.

This is what made a *failed* search cheap, and on a full tower most pieces
fail.

**Per piece, `main`'s scan against the new one**, interleaved in one process so
the two share a machine and a run (6x6x12 tower, 30 calls per piece per level):

| Fill | `legal_positions` on `main` | new | `has_any_legal` on `main` | new |
| ---: | ---: | ---: | ---: | ---: |
| 0% | 3099 us | 3082 us | 10.9 us | 11.9 us |
| 26% | 2128 us | 2084 us | 29.2 us | 30.7 us |
| 57% | 1486 us | 1027 us | 94.7 us | 70.2 us |
| 86% | 1020 us | 303 us | 610 us | 175 us |
| 92% | 952 us | 148 us | 906 us | 141 us |
| 100% | 885 us | 3.0 us | 897 us | 2.6 us |

**The placement frame**, from the `place` section (#369) run on `main` and on
this change (`--only=place --fills=85,92 --calls=4000`, and the default fills
for the lower rows), same machine:

| Case | `main` | this change |
| --- | ---: | ---: |
| 60% `Rules.has_any_legal` (all pieces) | 542 us | 250 us |
| 60% `Rules.has_any_legal` (tray of 3) | 1811 us | 821 us |
| 60% `Dealer.deal` | 614 us | 292 us |
| 60% `Game.place` (nothing clears) | 736 us | 512 us |
| 75% `Rules.has_any_legal` (all pieces) | 641 us | 245 us |
| 75% `Dealer.deal` | 782 us | 381 us |
| 75% `Game.place` (nothing clears) | 922 us | 427 us |
| 85% `Rules.has_any_legal` (tray of 3) | 2068 us | 627 us |
| 85% `Dealer.deal` | 2377 us | 726 us |
| 92% `Rules.has_any_legal` (all pieces) | 819 us | 138 us |
| 92% `Rules.has_any_legal` (tray of 3) | 1941 us | 334 us |
| 92% **`Dealer.deal`** | **6232 us** | **1092 us** |

`Dealer.deal()` on a 92%-full tower is the figure #368 opened with, and `main`
measures at 6232 us here against the issue's 6.3 ms, so the baseline
reproduces. It is now about a fifth of that.

**What got slower.** Three things, all small and all measured:

- `Game.place` with a line clear costs 18-42 us more at every fill (85%:
  176 -> 205 us; 60%: 175 -> 217 us). A clear moves the revision, and the
  game-over check that follows it then pays to list the holes - about 27-42 us
  at these fills - for a single question it cannot amortise. Listing the holes
  walks the flat `_cells` index rather than calling `_index()` per cell, which
  brought that pass down from ~145 us to ~30 us; what is left is the honest
  cost of the first search after a change.
- `has_any_legal()` is about 1 us slower on a near-empty tower (10.9 -> 11.9
  us): the branch decision, on the path where the old scan already found a spot
  at its first origin. An empty tower always takes `_scan_origins()`, so the
  drag search there is `main`'s code by construction.
- At 30% fill the whole section is within noise of `main` and slightly worse on
  some rows (`Dealer.deal` 227 -> 263 us): the tower has 318 holes against
  bounding boxes of up to 432 origins, so the two scans are close and the
  switch is paying for little.

**One measurement to distrust.** `Game.check_game_over (first fit)` reads 36-40
us on `main` and 1.4 us here, which is not a 25x win: the case calls it
repeatedly without moving the revision, so every call after the first is a memo
hit. The `Rules.has_any_legal` rows above are the ones that measure the work.

**Caveats.** The `place` section's towers are built by `place_board()`, not
played. A random player tops out near half full, well short of the late game
these numbers are about.

**Correctness.** The new scan was checked against `main`'s over 5022
piece/tower pairs - all 81 expanded pieces across 62 towers (empty, full, 24
random densities, floor-only, top-only, one column, checkerboard, 24
one-hole-at-a-time towers, and grids smaller than some pieces) - comparing the
origins, their order, the boolean answer, both branches against each other, and
the `out == null` question-only path of each. No mismatches.
`tests/test_rules.gd` keeps the invariant as
`test_both_scans_agree_for_every_piece`, and
`test_legal_positions_run_from_the_floor_up_on_a_full_tower` covers the hole
branch's order: the older order test leaves 431 holes and so only ever
exercised `_scan_origins()`.

This closes out the first bullet of #368. It also makes #377 (dropping the
per-origin allocation in `can_place()`) not worth doing: on a full tower
`can_place()` now runs about 35 times per search instead of about 400, so its
20-36% per-call saving applies to a far smaller base than when it was measured.

### MP3 vs Ogg Vorbis music decode (#320, 2026-11-29)

**Result: keep the MP3s.** In this test Ogg Vorbis cost the same or more CPU to decode than the MP3s, so switching formats wouldn't save anything.

**Method.** A throwaway headless script (Godot 4.7.2, macOS desktop, not committed) loaded each track with `AudioStreamMP3.load_from_file` and `AudioStreamOggVorbis.load_from_file`. It then ran `AudioStreamPlayback.mix_audio(1.0, 512)` until it had covered the whole track, and timed the loop with `Time.get_ticks_usec()`. Each track was decoded 5 times per format, and the table uses the median. The Ogg copies were made with ffmpeg's built-in encoder, because this machine's ffmpeg has no libvorbis: `ffmpeg -i X.mp3 -c:a vorbis -strict -2 -ac 2 -ar 48000 -b:a 160k X.ogg`. That encoder is experimental and gives lower-quality files, so the copies were only used for this test. The sources are 256 kb/s, 48 kHz stereo MP3s.

| Track | Length | MP3 size | Ogg size | MP3 median ms (range) | Ogg median ms (range) | Ogg vs MP3 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| velariomusic-tech-ambient-612419 | 169.3 s | 5.42 MB | 3.42 MB | 299.1 (292–316) | 395.3 (382–419) | +32% |
| velariomusic-technology-ambient-613800 | 144.6 s | 4.63 MB | 2.42 MB | 254.9 (254–260) | 294.8 (292–310) | +16% |
| zephiramusic-lofi-loop-589689 | 124.4 s | 3.98 MB | 1.20 MB | 211.6 (209–214) | 213.1 (204–229) | +1% |

Both formats decode about 430–590× faster than real time. For one track playing continuously, MP3 costs about 1.7–1.8 ms of CPU per second of music, roughly 0.2% of one desktop core. Music decoding isn't a meaningful cost, whichever format is used. Ogg would make the files 37–70% smaller. A proper libvorbis encode at similar quality could have different sizes and a slightly different decode cost, but probably not the ≥20% saving that would justify switching for CPU. Device numbers (Instruments on the iPhone) weren't taken.
