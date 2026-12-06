class_name HexMapLookahead
extends RefCounted

## In-place board snapshots for the playtest bot's what-if Hours. HexTileMap keeps the public
## capture_playtest_snapshot / restore_playtest_snapshot and forwards here.

var _map: HexTileMap
var _layout: HexMapLayout
var _save_data: HexMapSaveData


func setup(map: HexTileMap, layout: HexMapLayout, save_data: HexMapSaveData) -> void:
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
		var hex: Hex = _map.map_data[coords]
		var entry: Dictionary = cards.get(coords, {})
		var wanted: TileCard = entry.get("card")
		if hex.active_tile_card != wanted:
			hex.remove_tile_card()
			if wanted != null:
				hex.restore_placed_tile_card(wanted)
		if wanted == null:
			continue
		_save_data.apply_placed_tile_card_state(wanted, entry["state"])
		wanted.hour_flavour_produced = int(entry["hour_flavour"])
		wanted.hour_additive_mult_produced = float(entry["hour_additive_mult"])
	_layout.apply_turn_results(snapshot.get("segment_turn_results", {}))
