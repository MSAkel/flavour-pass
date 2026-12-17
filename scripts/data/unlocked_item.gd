class_name UnlockedItem
extends RefCounted

## One piece of content a run unlocked: a Technique, a chef, later cards and more. Waits in
## CollectionStats' pending list until the unlock screen on the main menu has shown it.

const KIND_TECHNIQUE := "technique"
const KIND_CHEF := "chef"

var kind: String = ""
var id: String = ""


static func create(p_kind: String, p_id: String) -> UnlockedItem:
	var item := UnlockedItem.new()
	item.kind = p_kind
	item.id = p_id
	return item


## "<kind>:<id>", the form stored in the "unlocks" section.
func key() -> String:
	return "%s:%s" % [kind, id]


static func from_key(text: String) -> UnlockedItem:
	var parts := text.split(":", true, 1)
	if parts.size() != 2 or parts[0].is_empty() or parts[1].is_empty():
		return null
	return create(parts[0], parts[1])
