class_name FamilyRule
extends StationPerk

## One Meal family's rule (Fresh Board Each Day, design: the "Agreed plan" tab of the project doc
## "Fresh Board Each Day"). A Station switches on the rules of its home families
## (StationType.home_families) once its setup is met; the rule acts only on Meals of that family on
## the Station. Fry is home to every family at half strength (StationType.family_strength). Grain's
## rule works on every Station (StationManager.family_rules_for). These replace the old default
## perks. Numbers untuned. Built in code by StationManager (one per family and strength).

## Meat: a share of the Flavour of the Meal's recipe Ingredients on its Station.
const MEAT_RECIPE_SHARE := 0.5
## Seafood: +Mult per Garnish stack on its Station.
const SEAFOOD_MULT_PER_GARNISH := 1.0
## Vegetable: Flavour per different Ingredient kind on its Station.
const VEGETABLE_FLAVOUR_PER_KIND := 10.0
## Fruit: the Meal triggers again when its Station cooks on Turn FRUIT_LAST_TURN or earlier (at half
## strength, Turn 1 only).
const FRUIT_LAST_TURN := 2
## Sweet: Gold when served (at half strength, every second serve).
const SWEET_GOLD := 1
## Dairy: +Mult each time a Kitchenware triggers a card on its Station this Turn.
const DAIRY_MULT_PER_TRIGGER := 1.0
## Grain: +Mult for each upgraded card on its Station.
const GRAIN_MULT_PER_UPGRADED := 1.0

const DAIRY_KEY := "hour_family_dairy_triggers"
const FRUIT_PENDING_KEY := "hour_family_fruit_pending"
const FRUIT_ACTIVE_KEY := "hour_family_fruit_active"
const SWEET_COUNT_KEY := "family_sweet_serves"

var family: int = MealCard.Family.NONE
var strength := 1.0


static func make(p_family: int, p_strength: float) -> FamilyRule:
	var rule := FamilyRule.new()
	rule.family = p_family
	rule.strength = p_strength
	rule.description = rule_text(p_family, p_strength)
	return rule


## Player text for a family's rule.
static func rule_text(p_family: int, p_strength: float) -> String:
	var half := p_strength < 1.0
	var label := MealRules.family_label(p_family)
	match p_family:
		MealCard.Family.MEAT:
			return "%s Meals gain %s the {flavour} of their recipe Ingredients." % [label, "a quarter of" if half else "half"]
		MealCard.Family.SEAFOOD:
			return "%s Meals gain +%s {mult} for each {garnish} stack on their Station." % [label, _num(SEAFOOD_MULT_PER_GARNISH * p_strength)]
		MealCard.Family.VEGETABLE:
			return "%s Meals gain +%s {flavour} for each different Ingredient kind on their Station." % [label, _num(VEGETABLE_FLAVOUR_PER_KIND * p_strength)]
		MealCard.Family.FRUIT:
			return "%s Meals {trigger} again when their Station cooks on %s." % [label, "Turn 1" if half else "Turn 1 or 2"]
		MealCard.Family.SWEET:
			return "%s Meals give +%d {gold} %s." % [label, SWEET_GOLD, "every second time they are served" if half else "when served"]
		MealCard.Family.DAIRY:
			return "%s Meals gain +%s {mult} each time a Kitchenware {triggers} a card on their Station this Turn." % [label, _num(DAIRY_MULT_PER_TRIGGER * p_strength)]
		MealCard.Family.GRAIN:
			return "%s Meals gain +%s {mult} for each upgraded card on their Station, on any Station." % [label, _num(GRAIN_MULT_PER_UPGRADED * p_strength)]
	return ""


static func _num(value: float) -> String:
	return str(int(value)) if is_equal_approx(value, round(value)) else "%.1f" % value


func _is_family(meal: MealCard) -> bool:
	return meal != null and int(meal.family) == family


func meal_flavour(_seg: int, tile: BoardCell, meal: MealCard, preview: bool) -> float:
	if not _is_family(meal):
		return 0.0
	match family:
		MealCard.Family.MEAT:
			var own := meal._own_station_cards(tile)
			var total := 0
			for card: TileCard in meal.claimed_recipe_cards(tile):
				if card in own:
					total += meal._card_flavour(tile, card, preview)
			return MEAT_RECIPE_SHARE * strength * float(total)
		MealCard.Family.VEGETABLE:
			return VEGETABLE_FLAVOUR_PER_KIND * strength * float(meal._station_ingredient_kinds(tile).size())
	return 0.0


func meal_additive_mult(seg: int, tile: BoardCell, meal: MealCard, _preview: bool) -> float:
	if not _is_family(meal):
		return 0.0
	match family:
		MealCard.Family.SEAFOOD:
			return SEAFOOD_MULT_PER_GARNISH * strength * float(meal._station_garnish_stacks(tile))
		MealCard.Family.DAIRY:
			return DAIRY_MULT_PER_TRIGGER * strength * float(StationManager.get_state(seg).get(DAIRY_KEY, 0))
		MealCard.Family.GRAIN:
			var upgraded := 0
			for card: TileCard in meal._own_station_cards(tile):
				if card.is_upgraded():
					upgraded += 1
			return GRAIN_MULT_PER_UPGRADED * strength * float(upgraded)
	return 0.0


## Dairy counts the triggers Kitchenware gives cards on this Station (retriggers) this Turn.
func on_card_retriggered(seg: int, _tile: BoardCell, _card: TileCard) -> void:
	if family != MealCard.Family.DAIRY:
		return
	var state := StationManager.get_state(seg)
	state[DAIRY_KEY] = int(state.get(DAIRY_KEY, 0)) + 1


func on_meal_served(seg: int, meal_seg: int, tile: BoardCell, meal: MealCard) -> void:
	if family != MealCard.Family.SWEET or meal_seg != seg or not _is_family(meal):
		return
	if strength < 1.0:
		var state := StationManager.get_state(seg)
		var serves := int(state.get(SWEET_COUNT_KEY, 0)) + 1
		state[SWEET_COUNT_KEY] = serves
		if serves % 2 != 0:
			return
	meal.add_gold(tile, SWEET_GOLD, false)


## Fruit: after a Fruit Meal triggers on Turn 1 or 2 (cook order), it triggers once more. The repeat
## does not repeat itself.
func before_card_triggers(seg: int, tile: BoardCell, card: TileCard) -> void:
	if family != MealCard.Family.FRUIT or not _is_family(card as MealCard):
		return
	var state := StationManager.get_state(seg)
	var pending: Dictionary = state.get(FRUIT_PENDING_KEY, {})
	var key := _key(tile)
	if int(pending.get(key, 0)) <= 0:
		return
	pending[key] = int(pending[key]) - 1
	var active: Dictionary = state.get(FRUIT_ACTIVE_KEY, {})
	active[key] = true
	state[FRUIT_ACTIVE_KEY] = active


func after_card_triggered(seg: int, tile: BoardCell, card: TileCard) -> void:
	if family != MealCard.Family.FRUIT or not _is_family(card as MealCard) or tile == null or tile.map == null:
		return
	var state := StationManager.get_state(seg)
	var key := _key(tile)
	var active: Dictionary = state.get(FRUIT_ACTIVE_KEY, {})
	if bool(active.get(key, false)):
		active.erase(key)
		return
	var last_turn := FRUIT_LAST_TURN if strength >= 1.0 else 1
	var cook_turn := MealRules.cook_turn_for_segment(tile.map, seg)
	if cook_turn < 1 or cook_turn > last_turn:
		return
	var again: Array[TileCard] = [card]
	if tile.map.queue_tile_card_triggers(again, [], tile) <= 0:
		return
	var pending: Dictionary = state.get(FRUIT_PENDING_KEY, {})
	pending[key] = int(pending.get(key, 0)) + 1
	state[FRUIT_PENDING_KEY] = pending


static func _key(tile: BoardCell) -> String:
	return "%d,%d" % [tile.coordinates.x, tile.coordinates.y] if tile != null else ""
