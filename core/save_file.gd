extends RefCounted
## Reads and writes small JSON save files, such as lifetime stats (#32),
## settings (#20) and the auto-saved game (#18). read() also reads the
## bundled config files, for core/config.gd (#375).
##
## Writes go to a temporary file first and then replace the old one, so a
## crash mid-write leaves the previous save intact.


## Returns the file's top-level object, or {} if the file is missing or is
## not a JSON object.
##
## A missing save is normal (nothing has been saved yet), so it passes
## quietly, and a malformed one warns. With `required`, for a file the build
## ships and so must have, both are errors instead (#375); core/config.gd
## reads its config files that way.
static func read(path: String, required := false) -> Dictionary:
	if not FileAccess.file_exists(path):
		if required:
			push_error("Could not read %s" % path)
		return {}
	# JSON.new().parse(), not JSON.parse_string(), which logs an engine error
	# of its own on malformed text.
	var json := JSON.new()
	var data = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if data is Dictionary:
		return data
	if required:
		push_error("%s is not a JSON object" % path)
	else:
		push_warning("%s is not a JSON object; ignoring it" % path)
	return {}


## Returns true if the file was written.
static func write(path: String, data: Dictionary) -> bool:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write %s: %s" % [temp, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var err := DirAccess.rename_absolute(temp, path)
	if err != OK:
		push_warning("Could not replace %s: %s" % [path, error_string(err)])
		return false
	return true


static func remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
