class_name StationMenuSpecial
extends VBoxContainer

## One perk on the Station menu: a picked perk's title above its rules text (level perks have no title).

@onready var _name: Label = %Name
@onready var _description: RichTextLabel = %Description


## description has {keyword} tokens. Call once the node is in the tree.
func setup(title: String, description: String) -> void:
	_name.visible = not title.is_empty()
	_name.text = title
	_description.text = CardKeywordGlossary.to_bbcode(description)
