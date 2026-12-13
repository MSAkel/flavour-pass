class_name StationBonusBreakdown
extends RefCounted

## The Station menu's "Extra Flavour and Mult" rows, split out of station_manager.gd.
## StationManager.get_bonus_breakdown is the entry point.


## Where this station's extra Flavour and Mult come from right now, for the Station menu. One entry
## per source with something to show: {source, flavour (int, before multipliers), mult (float),
## scale (float, largest output scale on a card here, 1.0 = none), scaled (cards it scales)}.
## Sources: each Meal family rule, the level (its Flavour perk and +Mult), each perk taken for the
## type, perks on other Stations, and +Mult waiting from the Station above. Chips stand in for cards that have not fired yet (preview).
## StationManager.get_bonus_breakdown checks the board and index before calling this.
static func build(board: Board, segment_index: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var station_type := StationManager.get_station_type(segment_index)
	for perk: StationPerk in StationManager.get_active_perks(segment_index):
		var row := _perk_breakdown(board, segment_index, perk)
		row["source"] = _perk_source_label(segment_index, station_type, perk)
		_append_if_any(rows, row)
	_append_if_any(rows, {"source": "Level %d" % StationManager.get_level(segment_index), "flavour": 0,
		"mult": StationManager.get_level_station_mult(segment_index), "scale": 1.0, "scaled": 0})
	var elsewhere := {"source": "Other Stations", "flavour": 0, "mult": 0.0, "scale": 1.0, "scaled": 0}
	for other in StationManager.get_station_count():
		if other == segment_index:
			continue
		for perk: StationPerk in StationManager.get_active_perks(other):
			for cell: BoardCell in board.get_cells_in_segment(segment_index):
				var card := cell.active_tile_card
				if card == null:
					continue
				if _takes_flat_flavour(card):
					elsewhere["flavour"] = int(elsewhere["flavour"]) + perk.flat_flavour_elsewhere(other, segment_index, cell, card)
				_note_scale(elsewhere, perk.output_scale_elsewhere(other, segment_index, cell, card))
	_append_if_any(rows, elsewhere)
	var waiting := MealRules.waiting_station_mult(board, segment_index)
	_append_if_any(rows, {"source": "Station above", "flavour": 0, "mult": waiting, "scale": 1.0, "scaled": 0})
	return rows


static func _perk_breakdown(board: Board, segment_index: int, perk: StationPerk) -> Dictionary:
	var row := {"flavour": 0, "mult": 0.0, "scale": 1.0, "scaled": 0}
	var flavour := 0.0
	var mult := perk.station_mult_this_turn(segment_index)
	for cell: BoardCell in board.get_cells_in_segment(segment_index):
		var card := cell.active_tile_card
		if card == null:
			continue
		if _takes_flat_flavour(card):
			flavour += perk.flat_flavour_on_station(segment_index, cell, card)
		var meal := card as MealCard
		if meal != null and meal.is_serving(cell):
			flavour += perk.meal_flavour(segment_index, cell, meal, true)
			mult += perk.meal_additive_mult(segment_index, cell, meal, true)
		_note_scale(row, perk.output_scale_on_station(segment_index, cell, card))
	row["flavour"] = int(round(flavour))
	row["mult"] = mult
	return row


## "Meat rule", "Level 3 bonus", or a perk's name ("Pairing").
static func _perk_source_label(segment_index: int, station_type: StationType, perk: StationPerk) -> String:
	var rule := perk as FamilyRule
	if rule != null:
		return "%s rule" % MealRules.family_label(rule.family)
	if station_type != null and perk == station_type.perk_for_level(StationManager.get_level(segment_index)):
		return "Level %d bonus" % StationManager.get_level(segment_index)
	var colon := perk.description.find(": ")
	return perk.description.substr(0, colon) if colon > 0 else "Perk"


## Station flat Flavour lands on Ingredients that pay Flavour (flat_flavour_bonus_for).
static func _takes_flat_flavour(card: TileCard) -> bool:
	return card.type == TileCard.TileCardType.INGREDIENT and card.product == TileCard.Product.FLAVOUR


static func _note_scale(row: Dictionary, scale: float) -> void:
	if is_equal_approx(scale, 1.0):
		return
	row["scaled"] = int(row["scaled"]) + 1
	if absf(scale - 1.0) > absf(float(row["scale"]) - 1.0):
		row["scale"] = scale


static func _append_if_any(rows: Array[Dictionary], row: Dictionary) -> void:
	if int(row.get("flavour", 0)) != 0 or not is_zero_approx(float(row.get("mult", 0.0))) or int(row.get("scaled", 0)) > 0:
		rows.append(row)
