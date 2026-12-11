class_name ChefUnlockRule
extends RefCounted

## How one chef unlocks (ChefProgression.chef_unlocks). A rule with no condition is open from the
## start. Otherwise every condition set must hold on a won run.

## That Station type on the board at the win. Empty: no Station condition.
var station_id: String = ""
## At least this much Gold held at the win. 0: no Gold condition.
var gold: int = 0
## A win with every other chef since unlocks began.
var all_other_chefs: bool = false


static func open() -> ChefUnlockRule:
	return ChefUnlockRule.new()


static func needs_station(p_station_id: String) -> ChefUnlockRule:
	var rule := ChefUnlockRule.new()
	rule.station_id = p_station_id
	return rule


static func needs_gold(p_gold: int) -> ChefUnlockRule:
	var rule := ChefUnlockRule.new()
	rule.gold = p_gold
	return rule


static func needs_all_other_chefs() -> ChefUnlockRule:
	var rule := ChefUnlockRule.new()
	rule.all_other_chefs = true
	return rule


func is_open_from_start() -> bool:
	return station_id.is_empty() and gold <= 0 and not all_other_chefs
