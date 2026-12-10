class_name CollectionDetailBioSection
extends VBoxContainer

## Chef page: bio parts top to bottom. Unlocked parts show their text; only the next locked part
## shows, as a lock row with its chef level. Locked text is never shown, and a part with no text
## written yet stays locked.

const PART_SCENE := preload("res://scenes/ui/collection/detail/bio_part.tscn")
const LOCKED_ROW_SCENE := preload("res://scenes/ui/collection/detail/bio_locked_row.tscn")

@onready var _parts: VBoxContainer = %Parts


## parts: ChefProgression.get_bio_parts, in order.
func setup(parts: Array[ChefBioPart], chef_level: int) -> void:
	if not is_node_ready():
		await ready
	for part: ChefBioPart in parts:
		var label := "Part %d" % part.part
		var required := part.level
		var text := part.text
		if chef_level < required or text.is_empty():
			var locked := LOCKED_ROW_SCENE.instantiate() as CollectionBioLockedRow
			_parts.add_child(locked)
			locked.setup(label, required)
			return
		var unlocked := PART_SCENE.instantiate() as CollectionBioPart
		_parts.add_child(unlocked)
		unlocked.setup(label, text.replace("[", "[lb]"))
