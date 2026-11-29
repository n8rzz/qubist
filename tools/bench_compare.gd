extends SceneTree
## Compares two benchmark reports (#326), phase by phase:
##
##   godot --headless --path . --script res://tools/bench_compare.gd -- a.json b.json
##
## a is the baseline, b the change. Every row shows a metric in both and how
## far b moved from a. Moves past 10% in the bad direction are marked WORSE.
## Options:
##   --threshold=0.1  the share that counts as worse
##   --strict         exit with code 1 if anything is worse
##
## Only compare reports from the same device, and look at their settings
## first: the header line of each says what it ran on.

const BenchReport := preload("res://game/bench_report.gd")


func _initialize() -> void:
	var files: Array[String] = []
	var threshold := BenchReport.WORSE_SHARE
	var strict := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--threshold="):
			threshold = float(arg.get_slice("=", 1))
		elif arg == "--strict":
			strict = true
		else:
			files.append(arg)
	if files.size() != 2:
		printerr(
			"Usage: --script res://tools/bench_compare.gd -- a.json b.json [--threshold=0.1] [--strict]"
		)
		quit(2)
		return
	var reports: Array[Dictionary] = []
	for path in files:
		var report := BenchReport.read(path)
		if report.is_empty():
			printerr("Not a benchmark report: %s" % path)
			quit(2)
			return
		reports.append(report)
	for i in 2:
		print("%s: %s" % ["ab"[i], BenchReport.describe(reports[i])[0]])
	print("")
	var rows := BenchReport.compare(reports[0], reports[1], threshold)
	for line in BenchReport.describe_compare(rows):
		print(line)
	var worse := rows.filter(func(row): return row.worse).size()
	print("\n%d of %d worse by more than %.0f%%." % [worse, rows.size(), threshold * 100.0])
	quit(1 if strict and worse > 0 else 0)
