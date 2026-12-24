class_name ScenePaths
extends RefCounted

## Destinations, and the one way to go to them (go_to).
##
## Godot's SceneTree docs: use change_scene_to_file when you have a path. It
## loads a PackedScene from disk, then instantiates it. Use
## change_scene_to_packed only when you already hold a valid PackedScene
## (typically preload of a child overlay, not a mutually referencing screen).
##
## Preloading screens that instance each other yields an empty PackedScene.
## Keeping the run scene packed on the menu also holds the whole game in RAM.

const MAIN := "res://scenes/main.tscn"
const MAIN_MENU := "res://scenes/ui/main_menu/main_menu.tscn"
const CHEF_SELECTION := (
	"res://scenes/ui/chef_selection_screen/chef_selection_screen.tscn"
)
const COLLECTION := "res://scenes/ui/collection/collection.tscn"
const STATS := "res://scenes/ui/stats/stats.tscn"
const DEVELOPER_MENU := "res://scenes/ui/developer_menu/developer_menu.tscn"
const UI_SANDBOX := "res://scenes/debug/ui_sandbox.tscn"


## Leaves the current scene for the one at path. Never call SceneTree.change_scene_to_* directly (the
## content check fails on it): it takes the old scene out of the tree at once but only frees it later in
## the frame. Anything there awaiting a frame, a timer or an animation could resume in between, with no
## viewport, and carry on a run the player had left. Here the old scene leaves and is freed in one step,
## and Godot drops the pending awaits of a freed object. Deferred, so the caller can finish first.
static func go_to(path: String) -> void:
	_switch_scene.call_deferred(path)


static func _switch_scene(path: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var leaving := tree.current_scene
	if tree.change_scene_to_file(path) == OK and is_instance_valid(leaving):
		leaving.free()
