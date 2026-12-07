extends RefCounted
## The benchmark's numbers (#326): snapshots of the engine's counters, the
## leak check between two of them, the median of several runs, the JSON file
## a run writes, and the comparison of two such files
## (tools/bench_compare.gd).
##
## A report is a Dictionary:
##   {"bench_version", "meta": {...}, "aborted", "phases": [phase, ...]}
## and each phase is
##   {"name", "seconds", "summary" (the median of "runs"), "runs": [PerfWindow
##    summary, ...], "snapshots": [{"start", "end"}, ...], "leaks": [...]}

const PerfWindow := preload("res://game/perf_window.gd")

const VERSION := 1
const DIR := "user://bench"
const MIB := 1048576.0
## Custom monitors (#327) whose values go in every snapshot.
const CUSTOM_MONITOR_PREFIX := "qubist/"

## How much a snapshot value may grow across a phase before it counts as a
## leak. Every phase ends the way it started (its setup comes before the
## first snapshot), so nodes and orphans should come back exactly. Objects
## and memory move a little with tweens, timers and allocator pages.
const LEAK_TOLERANCE := {
	"nodes": 0,
	"orphan_nodes": 0,
	"objects": 64,
	"static_memory_mib": 1.0,
	"texture_memory_mib": 1.0,
	"video_memory_mib": 1.0,
	"buffer_memory_mib": 1.0,
}

## What bench_compare reports, and which way is better: 1 when higher is
## better, -1 when lower is.
const COMPARE_METRICS := {
	"fps": 1,
	"frame_ms_p95": -1,
	"process_ms": -1,
	"process_ms_p95": -1,
	"busy_ms": -1,
	"busy_ms_p95": -1,
	"root_gpu_ms": -1,
	"tower_gpu_ms": -1,
	"draw_calls": -1,
	"primitives": -1,
	"memory_mb": -1,
}
## A change in the bad direction past this share is flagged.
const WORSE_SHARE := 0.10


## The engine's counters right now. Frame and process times aren't here:
## Performance.TIME_* only update about once a second, so the benchmark takes
## those from the perf monitor's per-frame samples instead.
static func snapshot() -> Dictionary:
	var out := {
		"timestamp_ms": Time.get_ticks_msec(),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"orphan_nodes": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"static_memory_mib": Performance.get_monitor(Performance.MEMORY_STATIC) / MIB,
		"texture_memory_mib": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / MIB,
		"video_memory_mib": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / MIB,
		"buffer_memory_mib": Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / MIB,
	}
	for id in Performance.get_custom_monitor_names():
		if String(id).begins_with(CUSTOM_MONITOR_PREFIX):
			out[String(id)] = Performance.get_custom_monitor(id)
	return out


## The LEAK_TOLERANCE values that grew too much from `start` to `end`, as
## [{"metric", "start", "end", "growth"}].
static func leaks(start: Dictionary, end: Dictionary) -> Array:
	var out: Array = []
	for metric in LEAK_TOLERANCE:
		if not (start.has(metric) and end.has(metric)):
			continue
		var growth := float(end[metric]) - float(start[metric])
		if growth > float(LEAK_TOLERANCE[metric]) + 0.0001:
			out.append(
				{"metric": metric, "start": start[metric], "end": end[metric], "growth": growth}
			)
	return out


## One summary from several runs' PerfWindow summaries: the median of every
## number, the scene of the first.
static func median_summary(summaries: Array) -> Dictionary:
	if summaries.is_empty():
		return {}
	var out := {}
	for key in summaries[0]:
		var first = summaries[0][key]
		if not (first is float or first is int):
			out[key] = first
			continue
		var values := PackedFloat64Array()
		for s in summaries:
			values.append(float(s.get(key, 0.0)))
		out[key] = median(values)
	return out


static func median(values: PackedFloat64Array) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var mid := sorted.size() >> 1
	if sorted.size() % 2 == 1:
		return sorted[mid]
	return (sorted[mid - 1] + sorted[mid]) / 2.0


## The file name for a run started at `datetime` (as
## Time.get_datetime_string_from_system()), safe on every file system.
static func file_name(datetime: String) -> String:
	return datetime.replace(":", "-").replace("T", "_") + ".json"


## Writes `report` to `dir`/<its start time>.json. Returns the path, or ""
## if it couldn't be written.
static func write(report: Dictionary, dir := DIR) -> String:
	if DirAccess.make_dir_recursive_absolute(dir) != OK and not DirAccess.dir_exists_absolute(dir):
		push_warning("Bench: could not make %s" % dir)
		return ""
	var started: String = report.get("meta", {}).get("started", "")
	if started == "":
		started = Time.get_datetime_string_from_system()
	var path := dir.path_join(file_name(started))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Bench: could not write %s" % path)
		return ""
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	return path


## Reads a report written by write(). Empty if the file is missing or isn't
## one.
static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.has("phases"):
		return {}
	return data


## Console lines for `report`: the setup, then one row per phase.
static func describe(report: Dictionary) -> PackedStringArray:
	var meta: Dictionary = report.get("meta", {})
	var lines := PackedStringArray()
	(
		lines
		. append(
			(
				"%s, %s %s, Godot %s, commit %s, %d run(s)%s"
				% [
					meta.get("device", "?"),
					meta.get("os", "?"),
					meta.get("os_version", ""),
					meta.get("godot", "?"),
					meta.get("commit", "?"),
					int(meta.get("runs", 1)),
					" (stopped early)" if report.get("aborted", false) else "",
				]
			)
		)
	)
	lines.append(
		(
			"%-11s %6s %15s %15s %8s %8s %6s  %s"
			% [
				"phase",
				"fps",
				"busy avg/p95",
				"process avg/p95",
				"rgpu ms",
				"tgpu ms",
				"draws",
				"leaks"
			]
		)
	)
	for phase in report.get("phases", []):
		var s: Dictionary = phase.get("summary", {})
		var leaked: Array = []
		for leak in phase.get("leaks", []):
			if not leak.metric in leaked:
				leaked.append(leak.metric)
		(
			lines
			. append(
				(
					"%-11s %6.1f %7.2f/%7.2f %7.2f/%7.2f %8.2f %8.2f %6.0f  %s"
					% [
						phase.name,
						s.get("fps", 0.0),
						s.get("busy_ms", 0.0),
						s.get("busy_ms_p95", 0.0),
						s.get("process_ms", 0.0),
						s.get("process_ms_p95", 0.0),
						s.get("root_gpu_ms", 0.0),
						s.get("tower_gpu_ms", 0.0),
						s.get("draw_calls", 0.0),
						", ".join(leaked) if not leaked.is_empty() else "-",
					]
				)
			)
		)
	return lines


## One metric of one phase in two reports.
class Row:
	var phase: String
	var metric: String
	## The baseline report's value.
	var a: float
	## The changed report's value.
	var b: float
	## The share `b` moved from `a`: 0.1 is 10% up.
	var change: float
	## Whether `change` is a move in the bad direction past the threshold.
	var worse: bool

	func _init(
		for_phase: String,
		for_metric: String,
		for_a: float,
		for_b: float,
		for_change: float,
		for_worse: bool
	) -> void:
		phase = for_phase
		metric = for_metric
		a = for_a
		b = for_b
		change = for_change
		worse = for_worse


## Every COMPARE_METRICS value of every phase in both `a` and `b`, one Row
## each.
static func compare(a: Dictionary, b: Dictionary, worse_share := WORSE_SHARE) -> Array[Row]:
	var b_phases := {}
	for phase in b.get("phases", []):
		b_phases[phase.name] = phase
	var out: Array[Row] = []
	for phase in a.get("phases", []):
		if not b_phases.has(phase.name):
			continue
		var sa: Dictionary = phase.get("summary", {})
		var sb: Dictionary = b_phases[phase.name].get("summary", {})
		for metric in COMPARE_METRICS:
			if not (sa.has(metric) and sb.has(metric)):
				continue
			var va := float(sa[metric])
			var vb := float(sb[metric])
			var change := 0.0
			if not is_zero_approx(va):
				change = (vb - va) / absf(va)
			elif not is_zero_approx(vb):
				change = 1.0 if vb > 0.0 else -1.0
			var worse: bool = change * COMPARE_METRICS[metric] < -worse_share
			out.append(Row.new(phase.name, metric, va, vb, change, worse))
	return out


## Console lines for compare()'s rows.
static func describe_compare(rows: Array[Row]) -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("%-11s %-15s %10s %10s %8s" % ["phase", "metric", "a", "b", "change"])
	for row in rows:
		(
			lines
			. append(
				(
					"%-11s %-15s %10.2f %10.2f %+7.1f%%%s"
					% [
						row.phase,
						row.metric,
						row.a,
						row.b,
						row.change * 100.0,
						"  WORSE" if row.worse else "",
					]
				)
			)
		)
	return lines
