class_name NextStationGift
extends RefCounted

## A gift a served Meal left for the next Station down (board position): +Mult to the Station,
## +Mult to its Meals, or Garnish. Kept in RunLedger.next_station_gifts until the Day ends.

## What the gift gives. Saved by its KIND_IDS name.
enum Kind { STATION, MEAL, GARNISH }
## Save names of Kind, by value.
const KIND_IDS: Array[String] = ["station", "meal", "garnish"]

## Segment (board position) of the Station the gift waits for.
var target: int = -1
## Id of the Meal that left it.
var giver_id: String = ""
var kind: Kind = Kind.STATION
## The giver's output scale when it was served.
var scale: float = 1.0
## Station and Garnish gifts are applied when the target starts cooking.
var applied: bool = false


static func create(p_target: int, p_giver_id: String, p_kind: Kind, p_scale: float) -> NextStationGift:
	var gift := NextStationGift.new()
	gift.target = p_target
	gift.giver_id = p_giver_id
	gift.kind = p_kind
	gift.scale = p_scale
	return gift


## Null for an entry whose kind is not a known save name.
static func from_dict(data: Dictionary) -> NextStationGift:
	var kind_index := KIND_IDS.find(str(data.get("kind", "")))
	if kind_index < 0:
		return null
	var gift := create(int(data.get("target", -1)), str(data.get("id", "")), kind_index as Kind, float(data.get("scale", 1.0)))
	gift.applied = bool(data.get("applied", false))
	return gift


func to_dict() -> Dictionary:
	return {
		"target": target,
		"id": giver_id,
		"kind": KIND_IDS[kind],
		"scale": scale,
		"applied": applied,
	}
