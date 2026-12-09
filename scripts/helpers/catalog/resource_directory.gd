class_name ResourceDirectory
extends RefCounted

## Lists the .tres files under a res:// folder, subfolders included, in listing order with each
## subfolder's files where the folder appears. Callers load and type-check each path themselves.
## Uses ResourceLoader.list_directory because DirAccess only sees .gd files in an exported PCK.


static func tres_paths(dir_path: String) -> PackedStringArray:
	var paths := PackedStringArray()
	_collect(dir_path, paths)
	return paths


static func _collect(dir_path: String, paths: PackedStringArray) -> void:
	var normalized := dir_path
	if not normalized.ends_with("/"):
		normalized += "/"

	for entry in ResourceLoader.list_directory(normalized):
		if entry == "./" or entry == "../":
			continue
		if entry.ends_with("/"):
			_collect(normalized.path_join(entry.trim_suffix("/")), paths)
			continue
		if entry.ends_with(".tres"):
			paths.append(normalized.path_join(entry))
