class_name ChefBioPart
extends RefCounted

## One part of a chef's bio (resources/chef_rewards.json, text from chef_bios.json). Read-only.

## 1-based part number.
var part: int = 0
## Chef level that unlocks it.
var level: int = 0
## Empty until written: the part stays locked.
var text: String = ""


static func from_dict(data: Dictionary) -> ChefBioPart:
	var bio_part := ChefBioPart.new()
	bio_part.part = int(data.get("part", 0))
	bio_part.level = int(data.get("level", 0))
	bio_part.text = String(data.get("text", ""))
	return bio_part
