class_name BoardSaveData
extends RefCounted

## Run save and load for the board's placed cards. Board keeps the public
## capture_map_state / restore_map_state and forwards here.

var _map: Board
var _layout: BoardLayout


func setup(map: Board, layout: BoardLayout) -> void:
	_map = map
	_layout = layout


func capture_map_state() -> Dictionary:
	var placed_cards: Array = []
	for coords: Vector2i in _map.map_data:
		var cell: BoardCell = _map.map_data[coords]
		if cell.active_tile_card == null:
			continue
		var entry := serialize_placed_tile_card(cell.active_tile_card)
		entry["coords"] = [coords.x, coords.y]
		placed_cards.append(entry)

	return {
		"placed_cards": placed_cards,
		"segment_turn_results": _layout.capture_turn_results(),
	}


func restore_map_state(state: Dictionary) -> void:
	_map.clear_disabled_overlay()

	for entry: Dictionary in state.get("placed_cards", []):
		var coords_data: Array = entry.get("coords", [])
		if coords_data.size() < 2:
			continue
		var coords := Vector2i(int(coords_data[0]), int(coords_data[1]))
		if not _map.map_data.has(coords):
			continue

		var tile_card := _deserialize_placed_tile_card(entry)
		if tile_card == null:
			continue
		_map.map_data[coords].restore_placed_tile_card(tile_card)

	_layout.apply_turn_results(state.get("segment_turn_results", {}))


func serialize_placed_tile_card(tile_card: TileCard) -> Dictionary:
	var data := {
		"card_id": tile_card.id,
		"activation_count": tile_card.activation_count,
		"is_active": EventManager.get_saved_is_active(tile_card),
		"upgraded": tile_card.upgraded,
		"merged_in_prep": tile_card.merged_in_prep,
		"run_trigger_count": tile_card.run_trigger_count,
		"garnish_stacks": tile_card.garnish_stacks,
		"garnish_hours_left": tile_card.garnish_hours_left,
		"perk_growth": tile_card.perk_growth.duplicate(true),
		"condiment_fuses": tile_card.condiment_fuses.duplicate(true),
	}
	var card_state := tile_card.capture_placed_save_state()
	if not card_state.is_empty():
		data["card_state"] = card_state
	return data


func apply_placed_tile_card_state(tile_card: TileCard, data: Dictionary) -> void:
	tile_card.activation_count = int(data.get("activation_count", 0))
	tile_card.is_active = bool(data.get("is_active", true))
	tile_card.upgraded = bool(data.get("upgraded", false))
	tile_card.merged_in_prep = bool(data.get("merged_in_prep", false))
	tile_card.run_trigger_count = int(data.get("run_trigger_count", 0))
	tile_card.garnish_stacks = int(data.get("garnish_stacks", 0))
	tile_card.garnish_hours_left = int(data.get("garnish_hours_left", 0))
	var growth: Variant = data.get("perk_growth", {})
	tile_card.perk_growth = (growth as Dictionary).duplicate(true) if growth is Dictionary else {}
	tile_card.condiment_fuses.clear()
	for fuse: Variant in data.get("condiment_fuses", []):
		if fuse is Dictionary:
			tile_card.condiment_fuses.append(fuse.duplicate(true))
	var card_state: Variant = data.get("card_state", {})
	if card_state is Dictionary and not card_state.is_empty():
		tile_card.apply_placed_save_state(card_state)


func _deserialize_placed_tile_card(data: Dictionary) -> TileCard:
	var template := CardCatalog.get_tile_card_by_id(data.get("card_id", ""))
	if template == null:
		return null

	var tile_card := template.duplicate(true)
	apply_placed_tile_card_state(tile_card, data)
	return tile_card
