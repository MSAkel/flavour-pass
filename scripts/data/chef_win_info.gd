class_name ChefWinInfo
extends RefCounted

## What a won run had at the win, for ChefProgression.check_chef_unlocks.

## Station type ids on the board at the win.
var station_ids: Array[String] = []
## Gold held at the win (after the last Day's completion Gold).
var gold: int = 0


static func create(p_station_ids: Array[String], p_gold: int) -> ChefWinInfo:
	var info := ChefWinInfo.new()
	info.station_ids = p_station_ids
	info.gold = p_gold
	return info
