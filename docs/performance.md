# Measuring performance

The phone gets warm after 5–10 minutes of play (#34). This page covers how to measure what the game costs, so each fix in #313–#320 can be checked against a baseline (#321).

There are five tools, from quickest to most realistic:

| Tool | What it measures | Where |
| --- | --- | --- |
| `tools/benchmark.gd` | CPU time of the per-frame work: sky, weather and Home art drawing, the island, the SkyView helpers, the drag snap search, and the game screen's `_process` | Headless, on a desktop |
| Perf monitor (`game/perf_monitor.gd`) | Frame rate, frame, process and busy times, draw calls, the CPU and GPU render time of the screen and the tower, node counts, render memory and the main custom monitors, for each screen | Debug builds, on the device |
| Custom monitors (`game/custom_monitors.gd`) | Game counters (cubes drawn, snap search, tower renders, sky and island rebuilds…), graphed live next to the engine's | Debug builds, in the editor's Debugger › Monitors |
| Benchmark scene (`game/bench_run.gd`) | The perf monitor's numbers for a fixed, scripted worst case, the same on every run, plus a leak check, written to one JSON file per run | Debug builds, on the device or a desktop |
| Xcode Instruments | Energy, thermal state, GPU and CPU time across the whole app | On the device |

## 1. CPU benchmark (desktop)

```sh
godot --headless --path . --script res://tools/benchmark.gd
```

Options: `--frames=N` (frames per drawing case, default 120), `--calls=N` (calls per function case, default 2000), `--only=sky,home_art,island,sky_view,snap,main` and `--csv=PATH`. A full run takes about a minute.

Each row is one case. It shows how many times the case ran, and the average, 95th-percentile and worst time of one run in microseconds. Headless has no GPU, so this covers only the CPU side, and a desktop is several times faster than a phone. Only compare runs from the same machine, and close other heavy apps first. Look at the averages; a single worst time is often noise.

To compare a change, run it on `main` and on your branch with `--csv`, then diff the two files.

## 2. Perf monitor (on the device)

Debug builds add the monitor to the game screen. Export templates built with Debug, and runs from the editor or from Xcode, are debug builds. Release builds and the headless tests never run it.

- Every 5 seconds it prints one `[perf]` line per screen seen in that window to the console. In Xcode the console is the debug area, and in the editor it's the Output panel.
- It appends the same numbers as rows to `user://perf.csv`. On iOS, get the file from Xcode › Window › Devices and Simulators › the app › ⚙ › Download Container…, under `AppData/Documents/` or `AppData/Library/Application Support/`. On a desktop it's in the app's user data folder, which the first `[perf]` line prints.
- **F3** or a **three-finger tap** shows or hides a small overlay with the latest lines.

The screens are `home`, `stats`, `settings`, `tutorial`, `game_over`, `drag` (a piece being dragged), `game_active` (an animation, turn or sky fade running, at the active frame cap) and `game_idle`.

A `[perf]` line reads:

```
game_idle 3.5s 30fps (cap 30) frame 33.5/33.3/51.4ms process 0.38/0.43ms busy 5.85/6.00ms draws 350 prims 64378 render cpu 0.30 gpu 1.37ms tower cpu 0.38 gpu 4.53ms renders 30/s cubes 0 snaps 0 nodes 368 objects 2736 orphans 0 mem tex 39.9 video 56.9 buf 8.8MiB
```

| Field | Meaning |
| --- | --- |
| `fps (cap)` | Frames per second actually drawn, and `Engine.max_fps` (the frame cap) |
| `frame` | Time from one frame to the next, avg/p95/max. Mostly set by the cap. |
| `process` | Every node's `_process`, avg/p95 |
| `busy` | CPU time from the start of the frame to the end of drawing: process, `_draw` calls and handing the frame to the GPU, avg/p95. It can include waiting on the GPU. |
| `draws`, `prims` | Draw calls and primitives per frame, 2D and 3D together |
| `render cpu/gpu` | The main screen's render time: 2D sky, weather and UI |
| `tower cpu/gpu` | The tower's 3D SubViewport. 0 while it is hidden (on Home). |
| `renders`, `cubes`, `snaps` | Tower renders per second, solid cubes and the drag's snap origins, from the custom monitors (section 3) |
| `nodes`, `objects`, `orphans` | Nodes in the tree, all objects, and nodes outside the tree. If these climb over a long session, something leaks (tweens, rubble, toasts); orphans are the clearest sign. |
| `mem tex/video/buf` | Texture, video and buffer memory in MiB. The tower's SubViewport at native resolution with 4× MSAA shows up here, so #313's scale and MSAA changes should too. |

The CSV has every average plus the p95 and max for frame, process and busy time. `target_fps` is the frame cap `FramePacer` set (`Engine.max_fps`), for checking #315.

Measuring render time costs a little itself, so compare monitor numbers with other monitor numbers, not with a release build.

## 3. Custom monitors (debug builds)

The same debug builds register Qubist's own counters with `Performance.add_custom_monitor()` (#327). In the editor they show under **Debugger › Monitors**, in a `qubist` group next to the engine's monitors, and can be graphed live, on a desktop run or a remote-debug run on the phone. The perf monitor logs the main ones (`renders`, `cubes`, `snaps`), and the benchmark scene snapshots all of them. Release builds and the headless tests don't register them.

Counters marked /s are counted where the work happens (`game/perf_counters.gd`, one bool check and an integer add) and turned into a rate once a second, so they add nothing per frame. Each reads 0 when what it counts isn't there: no drag, or the tower hidden on Home.

| Monitor | What it tells you |
| --- | --- |
| `tower/solid_cubes` | Placed cubes drawn solid. More cubes, more tower GPU time. |
| `tower/crumbling_cubes`, `tower/rubble` | Cubes shaking and rubble pieces during the loss crumble |
| `tower/faded_cubes` | Cubes drawn faded (in front of the ghost, or outside the slice): the transparent pass |
| `tower/clearing_cubes` | Cubes breaking up in a line clear |
| `tower/renders_per_sec` | How often the tower's SubViewport renders: the frame rate today, since it renders every frame it's shown. #313 should bring it down while nothing moves. |
| `drag/snap_origins` | Legal origins (after the tutorial's limit) the last snap search checked, while dragging |
| `drag/snap_searches_per_sec` | How often `Rules.legal_positions` runs for the drag. Since #316 that's once per drag, at its start; the touch-moves reuse the cached spots and only re-project them when the camera moves. |
| `drag/snap_search_usec` | How long the last `Rules.legal_positions` took, in µs, while dragging (the one at the drag's start) |
| `sky/falling` | Petals, leaves, snowflakes and seeds drawn in the last frame, across every weather view |
| `sky/crossfading` | 1 while a season or time-of-day crossfade runs, else 0 |
| `sky/shape_rebuilds_per_sec` | Sky canvas items redrawn, each of which rebuilds its shapes on the CPU (#314, #318): the backdrop's gradient, each backdrop part (`DrawUtil.Part`) and the weather layer. Since #314 the gradient and most parts redraw only on a view, crossfade or size change; each frame only the weather, plus the aurora, birds and Santa when they show, redraw. Under Reduce Motion it is 0 while nothing changes. Every visible view counts, so Home over the game counts both. |
| `island/mesh_rebuilds_per_sec` | Island top mesh rebuilds. Since #317 the mesh is built once when the game screen sets up, and a sky change or crossfade only recolours its materials, so this reads 0 during play. |
| `ui/label_updates_per_sec` | Label text, label colour and on-screen modulate writes from the game screen and sky text (#319). Writes, not changes, so a value written every frame unchanged still counts. |
| `frame/max_fps` | The cap `FramePacer` set (`Engine.max_fps`), for #315 |
| `frame/tweens` | Tweens running. A count that keeps climbing is a leak. |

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
| `drag` | 25% | An L, S and T piece, each dragged in turn over a mid-game tower (25 seeded random moves) along a fixed loop, with the tower sliced. The snap search runs every frame, and the ghost and faded cubes show. |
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

### Desktop perf monitor (debug, windowed)

Same Mac, spring day:

| Screen | fps (cap) | busy avg ms | draws | render gpu ms | tower gpu ms |
| --- | --- | ---: | ---: | ---: | ---: |
| `home` | 29 (30) | 21.4 | 828 | 0.8 | — |
| `game_idle` | 30 (30) | 6.5 | ~400 | 0.4 | 6.2–6.5 |

### Device

To fill in from scenarios A–D on a phone. These are debug builds with the monitor on, so compare them with later device rows, not with a release build. Put the sky's season and time of day under Sky, and the CSV's `session` timestamp under Session.

Numbers from `perf.csv` are the median of the scenario's 5-second windows, with the range in brackets. The first window after a launch is skipped.

**First pass (2026-11-26 and 2026-11-28): use with care.** These rows are something to work from, not a clean baseline:

- **Metal API Validation was on** (Xcode's default for a Debug run). In the Time Profiler traces, 70–75% of CPU samples pass through the validation layer, so busy times are inflated, most of all on draw-heavy screens like Home. Turn it off for the clean re-run (Product › Scheme › Edit Scheme › Run › Diagnostics).
- **The commit wasn't recorded.** The commits shown are `HEAD` at the time of the run.
- **Render and tower GPU read 0** on iOS. The Metal backend doesn't seem to report viewport GPU times, so these need Instruments (Game Performance or Metal System Trace).
- **Energy impact** comes from the Power Profiler's per-subsystem impact (CPU / GPU / display). Only one run recorded it, and its perf data wasn't downloaded. The phone was charging during that run (0.0 %/hr drain, brightness 17%), so it has no battery drop either.
- **Scenario setup varied.** The 2026-11-28 A run was a fresh game (tutorial, 4 cubes), so it's lighter than the 2026-11-26 run. A and C on 2026-11-28 share one launch, told apart by `scene`. That container had no `settings.json`, so its sky is unknown.

| Date | Device | iOS | Commit | Session | Sky | Scenario | fps (cap) | busy avg ms | busy p95 ms | draws | render gpu ms | tower gpu ms | Energy impact | Thermal | Battery drop |
| --- | --- | --- | --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: | --- | --- | --- |
| 2026-11-26 | iPhone 15 Pro | 27.2.1 | `85671c5`? | 23:25:36 | winter night, Christmas | A. Idle game | 30.0 (30) | 27.5 (27.2–29.7) | 27.7 (27.5–33.3) | 536 (534–645) | — | — | — | — | — |
| 2026-11-26 | iPhone 15 Pro | 27.2.1 | `85671c5`? | 23:29:53 | winter night, Christmas | B. Home | 13.3 (11.4–15.0) (30) | 74.1 (62.4–84.5) | 75.9 (63.7–87.8) | 1897 (1894–2114) | — | — | — | — | — |
| 2026-11-26 | iPhone 15 Pro | 27.2.1 | `85671c5`? | not downloaded | winter night, Christmas | B. Home (Power Profiler, 23:51) | — | — | — | — | — | — | CPU 2.0, GPU 1.0, display 1.9 | Nominal | — (charging) |
| 2026-11-26 | iPhone 15 Pro | 27.2.1 | `85671c5`? | 23:44:22 | winter night, Christmas | C. Dragging | 48.8 (40.0–53.2) (120) | 17.8 (16.9–20.7) | 21.0 (17.8–22.4) | 627 (597–707) | — | — | — | — | — |
| 2026-11-28 | iPhone 15 Pro | 27.2.1 | `dfe1a59`? | 22:17:31 | unknown | B. Home | 23.8 (15.7–30.2) (30) | 38.2 (27.8–60.3) | 51.3 (33.2–67.2) | 1110 (778–1582) | — | — | — | Nominal → Fair after ~2 min | — |
| 2026-11-28 | iPhone 15 Pro | 27.2.1 | `dfe1a59`? | 22:53:15 | unknown | A. Idle game (fresh game) | 30.0 (30) | 16.2 (10.9–29.7) | 17.4 (11.4–33.2) | 410 | — | — | — | Nominal | — |
| 2026-11-28 | iPhone 15 Pro | 27.2.1 | `dfe1a59`? | 22:53:15 | unknown | C. Dragging | 65.9 (63.6–80.3) (120) | 11.7 (11.6–11.9) | 12.6 (12.4–13.9) | 472 | — | — | — | Nominal → Fair at the drop | — |

What these first rows show so far (details in #324):

- **Home is the heaviest screen.** It's often below its 30 fps cap, with ~800–2100 draw calls. The Time Profiler puts most of the main thread in GDScript `_draw()` polygon redraws, plus a new vertex buffer for each polygon every frame (#314, #318).
- **The 3D tower barely registers.** It's ~0.2% of CPU samples in A and C, which makes #313 the least urgent fix.
- **Idle busy time steps up without more work.** In the 2026-11-28 A run, busy goes ~11 → ~18 → ~27.5 ms with flat draw calls and the same CPU sample rate, so the main thread is waiting, probably on the GPU. Still unexplained.
- **Dragging can't reach 120 fps** and keeps the main thread ~88% busy (#315, #316). These rows predate #315, which lowered the active cap (`FramePacer.ACTIVE_FPS`) from 120 to 60, so later drag rows should show a cap of (60).

## Findings

### MP3 vs Ogg Vorbis music decode (#320, 2026-11-29)

**Result: keep the MP3s.** In this test Ogg Vorbis cost the same or more CPU to decode than the MP3s, so switching formats wouldn't save anything.

**Method.** A throwaway headless script (Godot 4.7.2, macOS desktop, not committed) loaded each track with `AudioStreamMP3.load_from_file` and `AudioStreamOggVorbis.load_from_file`. It then ran `AudioStreamPlayback.mix_audio(1.0, 512)` until it had covered the whole track, and timed the loop with `Time.get_ticks_usec()`. Each track was decoded 5 times per format, and the table uses the median. The Ogg copies were made with ffmpeg's built-in encoder, because this machine's ffmpeg has no libvorbis: `ffmpeg -i X.mp3 -c:a vorbis -strict -2 -ac 2 -ar 48000 -b:a 160k X.ogg`. That encoder is experimental and gives lower-quality files, so the copies were only used for this test. The sources are 256 kb/s, 48 kHz stereo MP3s.

| Track | Length | MP3 size | Ogg size | MP3 median ms (range) | Ogg median ms (range) | Ogg vs MP3 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| velariomusic-tech-ambient-612419 | 169.3 s | 5.42 MB | 3.42 MB | 299.1 (292–316) | 395.3 (382–419) | +32% |
| velariomusic-technology-ambient-613800 | 144.6 s | 4.63 MB | 2.42 MB | 254.9 (254–260) | 294.8 (292–310) | +16% |
| zephiramusic-lofi-loop-589689 | 124.4 s | 3.98 MB | 1.20 MB | 211.6 (209–214) | 213.1 (204–229) | +1% |

Both formats decode about 430–590× faster than real time. For one track playing continuously, MP3 costs about 1.7–1.8 ms of CPU per second of music, roughly 0.2% of one desktop core. Music decoding isn't a meaningful cost, whichever format is used. Ogg would make the files 37–70% smaller. A proper libvorbis encode at similar quality could have different sizes and a slightly different decode cost, but probably not the ≥20% saving that would justify switching for CPU. Device numbers (Instruments on the iPhone) weren't taken.
