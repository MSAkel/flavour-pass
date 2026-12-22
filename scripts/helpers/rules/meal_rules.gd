class_name MealRules
extends RefCounted

## Meal course rules (Plan B, Dec 2026). Every Meal has one family (the Ingredient kind it is built
## on, MealCard.Family) and one course (when it is served, MealCard.Course). Course rules work on every
## Station. Family rules were dropped in Stations PR 1: their effects moved to the Station default
## perks; the family stays for labels, perks and abilities.
## The rules themselves are paid by MealCard; this file holds their numbers, the player text and the
## board reads they share. Player text: the "Player-Facing Text (Meals Rework)" project doc.
## All numbers untuned.

#region --- Numbers ---
const APPETIZER_MAIN_MULT := 1.0
const MAIN_INGREDIENT_FLAVOUR := 10.0
const SIDE_MULT := 2.0
const SIDE_MAIN_MULT := 4.0
const DESSERT_MULT_PER_COURSE := 1.0
const BEVERAGE_XMULT := 1.10
#endregion --- Numbers ---

const COURSES: Array[int] = [
	MealCard.Course.APPETIZER,
	MealCard.Course.MAIN,
	MealCard.Course.SIDE,
	MealCard.Course.DESSERT,
	MealCard.Course.BEVERAGE,
]


#region --- Labels and text ---
static func course_label(course: int) -> String:
	match course:
		MealCard.Course.APPETIZER:
			return "Appetizer"
		MealCard.Course.MAIN:
			return "Main"
		MealCard.Course.SIDE:
			return GameTerms.SIDE
		MealCard.Course.DESSERT:
			return GameTerms.DESSERT
		MealCard.Course.BEVERAGE:
			return GameTerms.BEVERAGE
	return ""


static func family_label(family: int) -> String:
	match family:
		MealCard.Family.MEAT:
			return GameTerms.MEAT
		MealCard.Family.SEAFOOD:
			return GameTerms.SEAFOOD
		MealCard.Family.VEGETABLE:
			return GameTerms.VEGETABLE
		MealCard.Family.FRUIT:
			return GameTerms.FRUIT
		MealCard.Family.SWEET:
			return GameTerms.SWEET
		MealCard.Family.DAIRY:
			return GameTerms.DAIRY
		MealCard.Family.GRAIN:
			return GameTerms.GRAIN
	return ""


## "Seafood Appetizer": the first line of a Meal's recipe tooltip.
## Names of the Station types home to the Meal's family (StationType.is_home_to), in Station order.
static func home_station_names(meal: MealCard) -> Array[String]:
	var names: Array[String] = []
	for station_type: StationType in StationManager.get_station_types():
		if station_type.is_home_to(meal):
			names.append(station_type.display_name)
	return names


## Placement failure text for a Meal dropped on a Meal slot of a Station that isn't its home (always a
## typed Station, and never a Grain Meal: those are at home everywhere).
static func home_station_message(meal: MealCard) -> String:
	var names := home_station_names(meal)
	if meal == null or names.is_empty():
		return "Not this %s's home %s" % [GameTerms.MEAL, GameTerms.STATION]
	# "Requires Fish, Sauce or Fry, or a Station with no type".
	var listed := names[-1]
	if names.size() > 1:
		listed = "%s or %s" % [", ".join(names.slice(0, names.size() - 1)), names[-1]]
	return "Requires %s, or a %s with no type" % [listed, GameTerms.STATION]


static func header_label(meal: MealCard) -> String:
	if meal == null:
		return ""
	var parts: PackedStringArray = []
	var family := family_label(meal.family)
	if not family.is_empty():
		parts.append(family)
	var course := course_label(meal.course)
	if not course.is_empty():
		parts.append(course)
	return " ".join(parts)


static func course_rule_text(course: int) -> String:
	match course:
		MealCard.Course.APPETIZER:
			return "Mains served later this Day gain +%d {mult}." % int(APPETIZER_MAIN_MULT)
		MealCard.Course.MAIN:
			return "Ingredients that complete its recipe gain +%d {flavour}." % int(MAIN_INGREDIENT_FLAVOUR)
		MealCard.Course.SIDE:
			return side_bonus_text()
		MealCard.Course.DESSERT:
			return "+%d {mult} for each different course on the board." % int(DESSERT_MULT_PER_COURSE)
		MealCard.Course.BEVERAGE:
			return "x%.2f {mult} when served." % BEVERAGE_XMULT
	return ""


## The Side course rule, also the "Side bonus" keyword tooltip.
static func side_bonus_text() -> String:
	return "The other Meal on its Station gains +%d {mult}, or +%d {mult} if it is a Main." % [int(SIDE_MULT), int(SIDE_MAIN_MULT)]

#endregion --- Labels and text ---


#region --- Board reads ---
## The Turn (1-based) on which the Station at segment cooks today: cook order, so Reverse Service
## counts too. -1 when it does not cook today.
static func cook_turn_for_segment(map: Board, segment: int) -> int:
	if map == null or segment < 0:
		return -1
	for hour in range(1, GameManager.get_max_turns_per_round() + 1):
		if map.get_cooking_segment_for_hour(hour) == segment:
			return hour
	return -1


## Turns this Day before the Station at segment cooks (0 on Turn 1).
static func turns_before_cook(map: Board, segment: int) -> int:
	return maxi(cook_turn_for_segment(map, segment) - 1, 0)


## The next Station down by board position, also during Reverse Service. -1 for the last one.
static func next_station(map: Board, segment: int) -> int:
	if map == null or segment < 0 or segment + 1 >= map.get_segment_count():
		return -1
	return segment + 1


## Placed Meals on a Station (both Meal slots).
static func meals_on_segment(map: Board, segment: int) -> Array[BoardCell]:
	var cells: Array[BoardCell] = []
	if map == null or segment < 0:
		return cells
	for cell: BoardCell in map.get_cells_in_segment(segment):
		if cell.active_tile_card is MealCard:
			cells.append(cell)
	return cells


## A card triggered: the Meals on its Station hear about it (Ceviche's Lemon, Honey-Glazed Salmon).
static func after_station_card_triggered(tile: BoardCell, card: TileCard) -> void:
	if tile == null or tile.map == null or card == null:
		return
	for cell: BoardCell in meals_on_segment(tile.map, tile.map.get_segment_index(tile.coordinates)):
		var meal := cell.active_tile_card as MealCard
		if meal != null and meal != card:
			meal.on_station_card_triggered(cell, tile, card)
#endregion --- Board reads ---


#region --- Next Station gifts ---
## +Mult waiting for the Station at segment from Meals served on the Station above it (Tapenade,
## Garlic Shrimp). Read for the rating panel and the Station chip before it cooks. Not yet applied only.
static func waiting_station_mult(map: Board, segment: int) -> float:
	var total := 0.0
	for gift: NextStationGift in RunLedger.get_next_station_gifts_of_kind(segment, NextStationGift.Kind.STATION):
		if gift.applied:
			continue
		total += _station_gift_amount(map, segment, gift)
	return total


## The Station at segment starts cooking: gifts waiting for it land now. Station +Mult goes on the
## Station (no Garnish); Garnish gifts go on its matching Meals.
static func apply_next_station_gifts(map: Board, segment: int) -> void:
	if map == null or segment < 0:
		return
	for gift: NextStationGift in RunLedger.get_next_station_gifts(segment):
		if gift.applied:
			continue
		match gift.kind:
			NextStationGift.Kind.STATION:
				gift.applied = true
				var amount := _station_gift_amount(map, segment, gift)
				if not is_zero_approx(amount):
					map.add_turn_additive_mult_for_segment(segment, amount)
			NextStationGift.Kind.GARNISH:
				gift.applied = true
				var giver := _giver(gift)
				if giver == null:
					continue
				for cell: BoardCell in meals_on_segment(map, segment):
					var meal := cell.active_tile_card as MealCard
					if meal != null and giver.next_station_garnishes(meal):
						meal.add_garnish()
	EventBus.next_station_gifts_changed.emit()


static func _station_gift_amount(map: Board, segment: int, gift: NextStationGift) -> float:
	var giver := _giver(gift)
	if giver == null:
		return 0.0
	return giver.next_station_mult(map, segment) * gift.scale


static func _giver(gift: NextStationGift) -> MealCard:
	return CardCatalog.get_tile_card_by_id(gift.giver_id) as MealCard
#endregion --- Next Station gifts ---
