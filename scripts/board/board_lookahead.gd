class_name BoardLookahead
extends RefCounted

## In-place board snapshots for the playtest bot's what-if Hours. Board keeps the public
## capture_playtest_snapshot / restore_playtest_snapshot and forwards here.

var _map: Board
var _layout: BoardLayout
var _save_data: BoardSaveData


func setup(map: Board, layout: BoardLayout, save_data: BoardSaveData) -> void:
	_map = map
	_layout = layout
	_save_data = save_data


## Keeps the placed instances so rolling back does not rebuild their card UI.
func capture_playtest_snapshot() -> Dictionary:
	var cards: Dictionary = {}
	for coords: Vector2i in _map.map_data:
		var tile_card: TileCard = _map.map_data[coords].active_tile_card
		if tile_card == null:
			continue
		var state := _save_data.serialize_placed_tile_card(tile_card)
		# Saves store the pre-event flag. A rollback needs the live one.
		state["is_active"] = tile_card.is_active
		cards[coords] = {
			"card": tile_card,
			"state": state,
			"hour_flavour": tile_card.hour_flavour_produced,
			"hour_additive_mult": tile_card.hour_additive_mult_produced,
		}
	return {
		"cards": cards,
		"segment_turn_results": _layout.capture_turn_results(),
	}


func restore_playtest_snapshot(snapshot: Dictionary) -> void:
	var cards: Dictionary = snapshot.get("cards", {})
	for coords: Vector2i in _map.map_data:
		var cell: BoardCell = _map.map_data[coords]
		var entry: Dictionary = cards.get(coords, {})
		var wanted: TileCard = entry.get("card")
		if cell.active_tile_card != wanted:
			cell.remove_tile_card()
			if wanted != null:
				cell.restore_placed_tile_card(wanted)
		if wanted == null:
			continue
		_save_data.apply_placed_tile_card_state(wanted, entry["state"])
		wanted.hour_flavour_produced = int(entry["hour_flavour"])
		wanted.hour_additive_mult_produced = float(entry["hour_additive_mult"])
	_layout.apply_turn_results(snapshot.get("segment_turn_results", {}))
