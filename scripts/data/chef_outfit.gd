class_name ChefOutfit
extends RefCounted

## A chef's alternate outfit reward (resources/chef_rewards.json). Read-only.

## Chef level that unlocks it.
var level: int = 0
## Empty while the chef has no outfit yet: it stays locked.
var name: String = ""
## res:// path to the recoloured portrait. Until it exists, tint recolours the base portrait.
var portrait: String = ""
## Colour string for the base portrait's tint. Empty: no tint.
var tint: String = ""


static func from_dict(data: Dictionary, default_level: int) -> ChefOutfit:
	var outfit := ChefOutfit.new()
	outfit.level = int(data.get("level", default_level))
	outfit.name = String(data.get("name", ""))
	outfit.portrait = String(data.get("portrait", ""))
	outfit.tint = String(data.get("tint", ""))
	return outfit
