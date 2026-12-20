class_name MealCard
extends TileCard

## Seated in a Meal slot at the end of a station. Its requirements count the cards on that
## station's regular spots. A served Meal pays its own output.
## Serving itself pays no Gold; only Meals whose own text says so do. A Meal whose requirements are missing shows Failed.
## Subclasses describe their output in _meal_outputs so the chip and the payout share one formula.

const DEEP_FRYER_ID := "deep_fryer"
## A upgraded Meal's +Mult (and the part of its xMult above x1) scale. Untuned.
const UPGRADED_MULT_SCALE := 1.5
const PASTA_ID := "pasta"

## When the Meal is served (Plan B, Dec 2026). Sets the course rule (MealRules), which works on every
## Station. This was the old menu category: values are saved in .tres files as ints, so append new
## courses at the end and never reorder. Retired values, leave them unused: 1 Meat, 2 Poultry,
## 3 Seafood, 4 Salad, 7 Sauce & Dip (Meat and Seafood are families now, Salad is the Vegetable
## family, Sauce & Dip became the Next Station Meals).
enum Course {
	NONE = 0,
	DESSERT = 5,
	SIDE = 6,
	BEVERAGE = 8,
	APPETIZER = 9,
	MAIN = 10,
}

## The Ingredient kind the Meal is built on. Family rules were dropped (Stations PR 1, Dec 2026); Station
## perks, chefs and Meal abilities still read the family. Separate from ingredient_tags on purpose:
## kind queries such as "per Meat on its Station" read those tags and must not count Meals.
## Saved as ints: append only.
enum Family {
	NONE = 0,
	MEAT = 1,
	SEAFOOD = 2,
	VEGETABLE = 3,
	FRUIT = 4,
	SWEET = 5,
	DAIRY = 6,
	GRAIN = 7,
}

@export var course: Course = Course.NONE
@export var family: Family = Family.NONE
## Shows as "???" in the Collection until this Meal has been in the player's deck once
## (CollectionStats). Off for every Meal at launch.
@export var hidden_until_discovered: bool = false

## Station requirements, counted across the station's regular spots (plus Passed Ingredients).
@export var recipe_vegetable_count: int = 0
@export var recipe_fruit_count: int = 0
@export var recipe_meat_count: int = 0
@export var recipe_seafood_count: int = 0
@export var recipe_dairy_count: int = 0
@export var recipe_sweet_count: int = 0
@export var recipe_seasoning_count: int = 0
@export var recipe_grain_count: int = 0
## No Meal asks for Kitchenware since Kitchenware left recipes (Nov 2026). Kept so old content loads.
@export var recipe_kitchenware_count: int = 0
## Named Ingredients that must sit on the station, by id. One per entry, in recipe order.
@export var recipe_required_card_ids: Array[String] = []


## Card faces and the inspect panel show "<Family> <Course>", such as Seafood Appetizer, instead of
## the Dish or Beverage tag. Falls back to the tags when neither is set.
func get_distinct_recipe_tag_label() -> String:
	var label := MealRules.header_label(self)
	if label.is_empty():
		return super.get_distinct_recipe_tag_label()
	return label


## Card face and tooltip: the base Mult from the recipe's named Ingredients (+1 each) on its own
## first line, then the Meal's own text. Meals with an authored base (Crème Brûlée, Grilled Steak)
## already say it in their text.
func get_description_text() -> String:
	var text := super.get_description_text()
	var named := recipe_required_card_ids.size()
	if product not in [Product.MULTIPLIER, Product.HYBRID] or named <= 0 or base_production_amount != named:
		return text
	var base_line := "+%d {mult}" % base_production_amount
	if text.is_empty():
		return base_line
	return base_line + String.chr(10) + text


## What one fire of this Meal produces. multiplicative_mult of 1.0 means none.
class Output:
	var flavour := 0
	var additive_mult := 0.0
	var multiplicative_mult := 1.0

	func has_additive_mult() -> bool:
		return not is_zero_approx(additive_mult)

	func has_multiplicative_mult() -> bool:
		return not is_equal_approx(multiplicative_mult, 1.0) and not is_zero_approx(multiplicative_mult)


func _on_activate_tile_card(tile: BoardCell) -> void:
	if not is_recipe_ready(tile):
		failed_tile_card_text(tile)
		EventBus.meal_fired.emit(self, false)
		TechniqueManager.after_meal_failed(tile, self)
		return
	EventBus.meal_fired.emit(self, true)
	# activate_tile_card already folded station perks into this fire's output scale.
	var output := _read_output(tile, false, 1.0)
	if output.flavour > 0:
		add_flavour(tile, output.flavour)
	if output.has_additive_mult():
		add_additive_mult(tile, output.additive_mult)
	if output.has_multiplicative_mult():
		multiply_multiplicative_mult(tile, output.multiplicative_mult)
	_use_next_boosts()
	_serve(tile)
	_after_served(tile)


## The Meal's own effect and its gift to the next Station. A retrigger is a trigger, so every serve
## does this again.
func _after_served(tile: BoardCell) -> void:
	if tile == null or tile.map == null:
		return
	_on_served(tile)
	var target := MealRules.next_station(tile.map, _get_segment_index(tile))
	if target >= 0:
		_leave_next_station_gift(tile, target)


## A Night passed with this Meal staying on the board (Pancakes count their Days). Does nothing by default.
func on_night_passed() -> void:
	pass


## The Meal's own effect after each serve (Chicken Curry). Does nothing by default.
func _on_served(_tile: BoardCell) -> void:
	pass


## Another card on this Meal's Station triggered (card on card_tile). meal_tile is this Meal's spot.
## Does nothing by default.
func on_station_card_triggered(_meal_tile: BoardCell, _card_tile: BoardCell, _card: TileCard) -> void:
	pass


## Meal output for this fire. preview is true for chips, false when paying.
## Keys: flavour (int), additive_mult (float), multiplicative_mult (float, 1.0 = none).
func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {}


## _meal_outputs as an Output. scale multiplies Flavour and +Mult, the way an activation scale does.
## On xMult it boosts only the part above x1, matching multiply_multiplicative_mult.
func _read_output(tile: BoardCell, preview: bool, scale: float) -> Output:
	var raw := _meal_outputs(tile, preview)
	var total_scale := scale
	var output := Output.new()
	var flavour := float(raw.get("flavour", 0)) + _rule_flavour(tile, preview) + received_flavour(tile)
	output.flavour = int(round(flavour * total_scale))
	# The chef's Meal bonus (Pitmaster), the Sweets on the station (kind rule), the course rules,
	# Station perks (StationPerk.meal_additive_mult) and the +Mult other Meals give this one join the Meal's own +Mult before every
	# multiplier, so its Garnish boosts them too.
	var additive := float(raw.get("additive_mult", 0.0)) + GameManager.chef.meal_extra_mult(tile, self)
	additive += IngredientKindRules.sweet_meal_mult(self, tile)
	additive += _rule_additive_mult(tile, preview) + received_mult(tile)
	var upgrade_scale := UPGRADED_MULT_SCALE if is_upgraded_at(tile) else 1.0
	output.additive_mult = additive * total_scale * upgrade_scale
	output.multiplicative_mult = float(raw.get("multiplicative_mult", 1.0))
	if course == Course.BEVERAGE:
		output.multiplicative_mult *= MealRules.BEVERAGE_XMULT
	if output.has_multiplicative_mult():
		output.multiplicative_mult = scale_multiplicative_mult(output.multiplicative_mult, total_scale * upgrade_scale)
	return output


## Upgrades (Fresh Board Each Day): a Meal is upgraded only while its recipe is complete and
## every Ingredient filling it on its Station (claimed_recipe_cards) is upgraded, or a Technique
## upgrades it (Signature Dish). Read whenever its output is read, so it holds when the Station cooks.
## Its Mult then scales by UPGRADED_MULT_SCALE.
func is_upgraded_at(tile: BoardCell) -> bool:
	if tile == null or tile.map == null or not is_recipe_ready(tile):
		return false
	if TechniqueManager.upgrades_meal(tile, self):
		return true
	var any := false
	for card: TileCard in claimed_recipe_cards(tile):
		if card.type != TileCardType.INGREDIENT:
			continue
		if not card.is_upgraded():
			return false
		any = true
	return any


## Every served Meal adds a serving for its station. Gold only comes from a Meal's own effect.
func _serve(tile: BoardCell) -> void:
	var boosts: Array = []
	if course == Course.APPETIZER:
		boosts.append(serve_boost("main", 0.0, MealRules.APPETIZER_MAIN_MULT))
	boosts.append_array(serve_boosts(tile))
	RunLedger.record_dish_plated(self, _get_segment_index(tile), boosts)
	if _missing_ingredient_count(tile) > 0:
		TechniqueManager.notify_dish_discount_used(tile)
	StationManager.on_meal_served(tile, self)
	GameManager.chef.on_meal_served(tile, self)
	TechniqueManager.after_meal_served(tile, self)


## Meal Gold goes straight to the total. No float or sound on the Meal itself.
func _add_quiet_gold(tile: BoardCell, amount: int) -> void:
	if tile != null and tile.map != null:
		tile.map.add_turn_gold_for_tile(tile, amount)


## Primary number is Flavour, else Mult. One extra slot shows Mult or xMult beside it.
func get_board_chip(tile: BoardCell = null) -> Dictionary:
	if tile != null and tile.map != null and not is_recipe_ready(tile):
		return _hidden_board_chip()
	# Idle in a locked second slot. It pays nothing until the station is level 3 again.
	if tile != null and StationManager.is_meal_slot_locked(tile.coordinates):
		return _hidden_board_chip()
	if tile != null and EventManager.is_card_blocked(tile):
		return _hidden_board_chip()
	var output := _read_output(tile, true, StationManager.output_scale_for(tile, self))
	var chip: Dictionary
	if output.flavour > 0:
		chip = _amount_board_chip(output.flavour, ICON_FLAVOUR)
		if output.has_additive_mult():
			return _with_mult_extra(chip, CountingNumber.format_additive_mult(output.additive_mult), output.additive_mult)
	elif output.has_additive_mult():
		chip = _amount_board_chip_float(output.additive_mult, ICON_MULT)
	elif output.has_multiplicative_mult():
		return _multiplicative_mult_board_chip(output.multiplicative_mult)
	else:
		return _hidden_board_chip()
	if output.has_multiplicative_mult():
		var xmult_text := CountingNumber.format_multiplicative_mult(output.multiplicative_mult)
		return _with_mult_extra(chip, xmult_text, output.multiplicative_mult)
	return chip


func _with_mult_extra(chip: Dictionary, text: String, amount: float) -> Dictionary:
	chip["extra_text"] = text
	chip["extra_icon"] = ICON_MULT
	chip["extra_amount"] = amount
	return chip


func get_trigger_preview_coords(hover_tile: BoardCell) -> Array[Vector2i]:
	return get_trigger_preview_gold_coords(hover_tile)


## Station cards this Meal's requirements can use.
func get_trigger_preview_gold_coords(hover_tile: BoardCell) -> Array[Vector2i]:
	return _coords_for_placed_tile_cards(hover_tile, _matching_station_cards(hover_tile))


#region --- Requirements ---
## True when this Meal would be served if it fired now. Its requirements are met and it is not
## idle in a locked second Meal slot. A Failed or idle Meal does not count.
func is_serving(tile: BoardCell) -> bool:
	if tile == null or tile.map == null:
		return false
	if StationManager.is_meal_slot_locked(tile.coordinates):
		return false
	# 86'd.
	if EventManager.is_card_blocked(tile):
		return false
	return is_recipe_ready(tile)


## Number of cards the requirements ask for, before any technique discount.
func get_recipe_size() -> int:
	var total := recipe_required_card_ids.size()
	for count: int in _recipe_slot_counts().values():
		total += count
	return total


## Ingredient requirements technique let this Meal skip. Kitchenware and named cards are never waived.
func get_waived_ingredient_slots() -> int:
	var ingredient_slots := get_recipe_size() - recipe_kitchenware_count - recipe_required_card_ids.size()
	return clampi(TechniqueManager.dish_ingredient_discount(), 0, maxi(ingredient_slots, 0))


## True when the station holds everything this Meal asks for.
func is_recipe_ready(tile: BoardCell) -> bool:
	if get_recipe_size() <= 0:
		return true
	if tile == null or tile.map == null:
		return false
	var cards := _station_cards(tile)
	for card_id: String in recipe_required_card_ids:
		if not cards.any(func(card: TileCard) -> bool: return card.id == card_id):
			return false
	if _missing_for_tag(cards, TAG_KITCHENWARE) > 0:
		return false
	return _missing_ingredient_count(tile) <= get_waived_ingredient_slots()


## One entry per requirement, in inspect text order, with how many of it the Meal's station
## already holds (same counting as is_recipe_ready, waived slots not applied). A null tile has none.
func get_recipe_requirements(tile: BoardCell) -> Array[StationType.Requirement]:
	var out: Array[StationType.Requirement] = []
	var cards: Array[TileCard] = _station_cards(tile)
	for card_id: String in recipe_required_card_ids:
		var template := CardCatalog.get_tile_card_by_id(card_id)
		var label := template.name if template != null else card_id.capitalize()
		var icon_texture: Texture2D = template.icon if template != null else null
		var have := 1 if cards.any(func(card: TileCard) -> bool: return card.id == card_id) else 0
		out.append(StationType.Requirement.new(label, icon_texture, 1, have))
	var counts := _recipe_slot_counts()
	for tag: StringName in counts:
		var count := int(counts[tag])
		if count <= 0:
			continue
		var label := GameTerms.get_ingredient_kind_label(tag)
		# Kitchenware and Seafood read the same singular and plural.
		if count > 1 and tag != TAG_KITCHENWARE and tag != TAG_SEAFOOD:
			label += "s"
		var have := count - _missing_for_tag(cards, tag)
		out.append(StationType.Requirement.new(
			"%d %s" % [count, label], FeastStatIcons.get_ingredient_kind_icon(tag), count, have
		))
	return out


## Hover tooltip copy for a Meal card: one recipe slot per line, each with its icon on the left
## ("Any Seafood" for an "any" slot). RecipeTooltip puts "Recipe" above it.
func get_recipe_tooltip_bbcode(icon_size: int) -> String:
	var lines := _recipe_icon_parts(icon_size)
	if lines.is_empty():
		return ""
	var waived := get_waived_ingredient_slots()
	if waived > 0:
		lines.append("(any %d Ingredient optional)" % waived)
	return "\n".join(lines)


## One BBCode entry per recipe slot (icon, then the named card or "Any <kind>"), in recipe order.
func _recipe_icon_parts(icon_size: int) -> PackedStringArray:
	var parts: PackedStringArray = []
	for card_id: String in recipe_required_card_ids:
		var template := CardCatalog.get_tile_card_by_id(card_id)
		var label := template.name if template != null else card_id.capitalize()
		parts.append(_icon_bbcode(template.icon if template != null else null, icon_size) + label)
	var counts := _recipe_slot_counts()
	for tag: StringName in counts:
		for _i in int(counts[tag]):
			parts.append(_icon_bbcode(FeastStatIcons.get_ingredient_kind_icon(tag), icon_size) + any_slot_label(tag))
	return parts


## "Any Seafood": how a recipe names an "any" slot.
static func any_slot_label(tag: StringName) -> String:
	return "Any %s" % GameTerms.get_ingredient_kind_label(tag)


static func _icon_bbcode(texture: Texture2D, icon_size: int) -> String:
	return FeastStatIcons.inline_bbcode(texture, icon_size)


## One entry per required card, in inspect text order. Keys: icon (Texture2D), kind (StringName,
## empty for a named card). A count of 2 lists the kind twice.
func get_requirement_icons() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for card_id: String in recipe_required_card_ids:
		var template := CardCatalog.get_tile_card_by_id(card_id)
		var icon_texture: Texture2D = template.icon if template != null and template.icon != null else FeastStatIcons.PLACEHOLDER
		entries.append({"icon": icon_texture, "kind": &""})
	var counts := _recipe_slot_counts()
	for tag: StringName in counts:
		for _i in int(counts[tag]):
			entries.append({"icon": FeastStatIcons.get_ingredient_kind_icon(tag), "kind": tag})
	return entries


## Icons of what this Meal's Station still lacks, one per missing card: named cards first, then
## each kind once per missing card, in recipe order. Empty when the recipe is ready (waived slots
## applied) or the Meal is not on a board.
func get_missing_requirement_icons(tile: BoardCell) -> Array[Texture2D]:
	var icons: Array[Texture2D] = []
	if tile == null or tile.map == null or is_recipe_ready(tile):
		return icons
	var cards := _station_cards(tile)
	for card_id: String in recipe_required_card_ids:
		if cards.any(func(card: TileCard) -> bool: return card.id == card_id):
			continue
		var template := CardCatalog.get_tile_card_by_id(card_id)
		icons.append(template.icon if template != null and template.icon != null else FeastStatIcons.PLACEHOLDER)
	var counts := _recipe_slot_counts()
	var shortfalls := _slot_shortfalls(cards)
	for tag: StringName in counts:
		for _i in int(shortfalls.get(tag, 0)):
			icons.append(FeastStatIcons.get_ingredient_kind_icon(tag))
	return icons


## Cards on this Meal's station regular spots, plus Ingredients a Cutting Board on the station
## above passed down to it (Passed). Requirements and "for each" effects read these.
## Meals never fill requirements.
func _station_cards(tile: BoardCell) -> Array[TileCard]:
	var cards := _own_station_cards(tile)
	cards.append_array(_passed_in_cards(tile))
	return cards


## Cards seated on this Meal's station regular spots only. Flavour reads use these, since a
## Passed Ingredient counts on this station but does not pay its Flavour here.
func _own_station_cards(tile: BoardCell) -> Array[TileCard]:
	if tile == null or tile.map == null:
		return []
	return tile.map.get_regular_tile_cards(_get_segment_index(tile))


## Ingredients passed down to this Meal's station by a Cutting Board on the station above.
func _passed_in_cards(tile: BoardCell) -> Array[TileCard]:
	var board := _board(tile)
	if board == null:
		return []
	return board.passed_into_segment(_get_segment_index(tile))


func _matching_station_cards(tile: BoardCell) -> Array[TileCard]:
	var matching: Array[TileCard] = []
	var counts := _recipe_slot_counts()
	for card: TileCard in _station_cards(tile):
		if card.id in recipe_required_card_ids:
			matching.append(card)
			continue
		for tag: StringName in counts:
			if int(counts[tag]) > 0 and (matches_kind_filter(card, tag) or wildcard_fills(card, tag)):
				matching.append(card)
				break
	return matching


## Ingredient kinds the recipe names: the printed kinds of its named cards and its "any" slots.
func get_recipe_kinds() -> Array[StringName]:
	var kinds: Array[StringName] = []
	for card_id: String in recipe_required_card_ids:
		var template := CardCatalog.get_tile_card_by_id(card_id)
		if template == null:
			continue
		for tag: StringName in template.ingredient_tags:
			if tag in RECIPE_INGREDIENT_TAGS and tag not in kinds:
				kinds.append(tag)
	var counts := _recipe_slot_counts()
	for tag: StringName in counts:
		if int(counts[tag]) > 0 and tag in RECIPE_INGREDIENT_TAGS and tag not in kinds:
			kinds.append(tag)
	return kinds


## Kind tag -> how many cards of that kind the recipe asks for (named cards not included).
func get_recipe_kind_counts() -> Dictionary:
	return _recipe_slot_counts()


func _recipe_slot_counts() -> Dictionary:
	return {
		TAG_VEGETABLE: recipe_vegetable_count,
		TAG_FRUIT: recipe_fruit_count,
		TAG_MEAT: recipe_meat_count,
		TAG_SEAFOOD: recipe_seafood_count,
		TAG_DAIRY: recipe_dairy_count,
		TAG_SWEET: recipe_sweet_count,
		TAG_SEASONING: recipe_seasoning_count,
		TAG_GRAIN: recipe_grain_count,
		TAG_KITCHENWARE: recipe_kitchenware_count,
	}


func _missing_for_tag(cards: Array[TileCard], tag: StringName) -> int:
	return int(_slot_shortfalls(cards).get(tag, 0))


## The chef's wildcard kind (Pastry Chef: Sweet): it fills any "Any <kind>" Ingredient slot the
## cards of that kind leave open. Empty when the chef has none.
static func recipe_wildcard_tag() -> StringName:
	return GameManager.chef.recipe_wildcard_tag()


## True when a card of the wildcard kind can stand in for an "Any <tag>" slot: an Ingredient kind
## other than the wildcard itself, never Kitchenware.
static func wildcard_fills(card: TileCard, tag: StringName, include_granted: bool = true) -> bool:
	var wildcard := recipe_wildcard_tag()
	if wildcard == &"" or tag == wildcard or tag == TAG_KITCHENWARE or tag not in RECIPE_INGREDIENT_TAGS:
		return false
	return card != null and card.type != TileCardType.MEAL and matches_kind_filter(card, wildcard, include_granted)


## Kind tag -> "any" slots of that kind the cards leave open. Each kind counts its own cards first
## (cards of the wildcard kind last); then spare wildcard cards, used by no kind slot and not standing
## in for a named card, fill the open Ingredient slots in recipe order.
func _slot_shortfalls(cards: Array[TileCard]) -> Dictionary:
	var counts := _recipe_slot_counts()
	var wildcard := recipe_wildcard_tag()
	var out := {}
	var used := {}
	for tag: StringName in counts:
		var needed := int(counts[tag])
		if needed <= 0:
			continue
		var matched := _filter_tile_cards_by_kind(_cards_left_for_kind_slots(cards, tag), tag)
		out[tag] = maxi(needed - matched.size(), 0)
		if wildcard == &"":
			continue
		var plain: Array[TileCard] = []
		var wild: Array[TileCard] = []
		for card: TileCard in matched:
			if tag != wildcard and matches_kind_filter(card, wildcard):
				wild.append(card)
			else:
				plain.append(card)
		plain.append_array(wild)
		for i in mini(needed, plain.size()):
			used[plain[i]] = true
	if wildcard == &"":
		return out
	var spare: Array[TileCard] = []
	for card: TileCard in _cards_left_for_named(cards):
		if not used.has(card) and card.type != TileCardType.MEAL and matches_kind_filter(card, wildcard):
			spare.append(card)
	for tag: StringName in counts:
		while int(out.get(tag, 0)) > 0 and not spare.is_empty() and wildcard_fills(spare[0], tag):
			spare.pop_front()
			out[tag] = int(out[tag]) - 1
	return out


## Station cards minus one copy of each named requirement, whatever its kind.
func _cards_left_for_named(cards: Array[TileCard]) -> Array[TileCard]:
	var left: Array[TileCard] = cards.duplicate()
	for card_id: String in recipe_required_card_ids:
		for i in left.size():
			if left[i].id == card_id:
				left.remove_at(i)
				break
	return left


## Station cards minus one copy of each named requirement printed with this kind. A named card
## never fills a kind slot of its own printed kind (Chocolate Cake still needs a second Sweet),
## but a kind a Kitchenware gave it can fill another slot (Seasoned Corn covers Grilled Corn).
func _cards_left_for_kind_slots(cards: Array[TileCard], tag: StringName) -> Array[TileCard]:
	if recipe_required_card_ids.is_empty():
		return cards
	var left: Array[TileCard] = cards.duplicate()
	for card_id: String in recipe_required_card_ids:
		for i in left.size():
			if left[i].id == card_id:
				if TileCard.matches_kind_filter(left[i], tag, false):
					left.remove_at(i)
				break
	return left


## Ingredient requirements the station does not cover. Technique discounts can waive these.
func _missing_ingredient_count(tile: BoardCell) -> int:
	var shortfalls := _slot_shortfalls(_station_cards(tile))
	var missing := 0
	for tag: StringName in RECIPE_INGREDIENT_TAGS:
		missing += int(shortfalls.get(tag, 0))
	return missing
#endregion --- Requirements ---


#region --- Course rules and Station perks ---
## Flavour Station perks give this Meal's own output, before its scales (Grilling, Cold).
func _rule_flavour(tile: BoardCell, preview: bool) -> float:
	return StationManager.meal_flavour_for(tile, self, preview)


## +Mult this Meal's course rule and its Station's perks add to its own output, before its scales.
func _rule_additive_mult(tile: BoardCell, preview: bool) -> float:
	var mult := 0.0
	match course:
		Course.DESSERT:
			mult += MealRules.DESSERT_MULT_PER_COURSE * float(_courses_on_board(tile).size())
	return mult + StationManager.meal_additive_mult_for(tile, self, preview)


## +Mult other Meals give this one: the Side bonus of a Side on its Station, Appetizers served earlier
## today (Mains), the reach of Beverages on its Station or served earlier today on another Station, and
## gifts from the Station above (Soda, Shrimp Cocktail). It goes on this Meal, so its Garnish boosts it.
func received_mult(tile: BoardCell) -> float:
	if tile == null or tile.map == null:
		return 0.0
	var segment := _get_segment_index(tile)
	if segment < 0:
		return 0.0
	var total := 0.0
	for cell: BoardCell in MealRules.meals_on_segment(tile.map, segment):
		var other := cell.active_tile_card as MealCard
		if other == null or other == self or not other.is_serving(cell):
			continue
		if StationManager.meal_is_course(other, cell, Course.SIDE):
			total += other.side_bonus_amount(self, cell)
		total += other.reach_mult_for(self)
	for entry: Dictionary in RunLedger.get_serves_today():
		for boost: Dictionary in _open_boosts(entry):
			total += float(boost.get("mult", 0.0))
		if int(entry.get("segment", -1)) == segment:
			continue
		var beverage := template_of(str(entry.get("id", "")))
		if beverage != null:
			total += beverage.reach_mult_for(self)
	for gift: NextStationGift in RunLedger.get_next_station_gifts_of_kind(segment, NextStationGift.Kind.MEAL):
		var giver := template_of(gift.giver_id)
		if giver != null:
			total += giver.next_station_meal_mult_for(self)
	return total


## What a serve of this Meal gives Meals served later today, besides the Appetizer course rule. Each
## entry comes from serve_boost. Read at serve time, so Station counts are the ones when it was served.
func serve_boosts(_tile: BoardCell) -> Array:
	return []


## One entry of a serve's boosts. target says who gets it: "main" (every Main served later today),
## "meat_main", "pasta" (a Meal whose recipe names Pasta), "next_meal", "next_main" or "next_seafood"
## (the next one served today, then used up). garnish is a number of Garnish stacks (next_seafood).
static func serve_boost(target: String, flavour: float, mult: float, garnish: int = 0) -> Dictionary:
	return {"target": target, "flavour": flavour, "mult": mult, "garnish": garnish, "used": false}


func _boost_applies(boost: Dictionary) -> bool:
	if bool(boost.get("used", false)):
		return false
	match str(boost.get("target", "")):
		"main", "next_main":
			return course == Course.MAIN
		"meat_main":
			return course == Course.MAIN and family == Family.MEAT
		"pasta":
			return PASTA_ID in recipe_required_card_ids
		"next_meal":
			return true
		"next_seafood":
			return family == Family.SEAFOOD
	return false


## Boosts of one serve entry that this Meal would get now.
func _open_boosts(entry: Dictionary) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for boost: Dictionary in entry.get("boosts", []):
		if _boost_applies(boost):
			found.append(boost)
	return found


## This Meal was served: the "next ..." boosts it took are used up. A boost it only matched on a later
## serve of the same entry stays. Persistent targets are never used up.
func _use_next_boosts() -> void:
	for entry: Dictionary in RunLedger.get_serves_today():
		for boost: Dictionary in _open_boosts(entry):
			if str(boost.get("target", "")).begins_with("next_"):
				boost["used"] = true


## Garnish a Sushi passed on: taken at the start of each trigger, once.
func _take_passed_garnish() -> void:
	for entry: Dictionary in RunLedger.get_serves_today():
		if str(entry.get("id", "")) == id:
			continue
		for boost: Dictionary in _open_boosts(entry):
			var stacks := int(boost.get("garnish", 0))
			if stacks <= 0:
				continue
			boost["used"] = true
			for _i in stacks:
				if not add_garnish():
					break


func _before_trigger(tile: BoardCell) -> void:
	if is_recipe_ready(tile):
		_take_passed_garnish()


## +Flavour other Meals give this one: Side abilities on its Station (Guacamole), Beverages on its
## Station or served earlier today elsewhere (Soda), and boosts from Meals served earlier today.
func received_flavour(tile: BoardCell) -> float:
	if tile == null or tile.map == null:
		return 0.0
	var segment := _get_segment_index(tile)
	if segment < 0:
		return 0.0
	var total := 0.0
	for cell: BoardCell in MealRules.meals_on_segment(tile.map, segment):
		var other := cell.active_tile_card as MealCard
		if other == null or other == self or not other.is_serving(cell):
			continue
		total += other.side_flavour_for(self) + other.reach_flavour_for(self)
	for entry: Dictionary in RunLedger.get_serves_today():
		for boost: Dictionary in _open_boosts(entry):
			total += float(boost.get("flavour", 0.0))
		if int(entry.get("segment", -1)) == segment:
			continue
		var beverage := template_of(str(entry.get("id", "")))
		if beverage != null:
			total += beverage.reach_flavour_for(self)
	return total


## +Flavour this Side gives the other Meal on its Station (Guacamole).
func side_flavour_for(_receiver: MealCard) -> float:
	return 0.0


## +Flavour a Beverage gives receiver on its own Station and on Stations that cook later today (Soda).
func reach_flavour_for(_receiver: MealCard) -> float:
	return 0.0


## +Mult this Side gives the other Meal on its Station. French Fries and Mashed Potatoes override it.
func side_bonus_amount(receiver: MealCard, _tile: BoardCell) -> float:
	if receiver != null and receiver.course == Course.MAIN:
		return MealRules.SIDE_MAIN_MULT
	return MealRules.SIDE_MULT


## +Mult a Beverage gives receiver on its own Station and on Stations that cook later today (Wine,
## Beer, Hot Chocolate). 0 for every other Meal.
func reach_mult_for(_receiver: MealCard) -> float:
	return 0.0


## True for Meals whose ability gives to the next Station (the old Sauce & Dip perks read it).
func gives_to_next_station() -> bool:
	return false


## Called on every serve when there is a Station below this one (board position). Next Station Meals
## leave their gift with RunLedger.add_next_station_gift.
func _leave_next_station_gift(_tile: BoardCell, _target: int) -> void:
	pass


## +Mult a STATION gift gives the Station at segment when it starts cooking, before scale.
func next_station_mult(_map: Board, _segment: int) -> float:
	return 0.0


## +Mult a MEAL gift gives receiver on the next Station.
func next_station_meal_mult_for(_receiver: MealCard) -> float:
	return 0.0


## True when a GARNISH gift Garnishes receiver on the next Station.
func next_station_garnishes(_receiver: MealCard) -> bool:
	return false


## The catalog copy of a Meal by id (giver lookups for ledger entries). Null for anything else.
static func template_of(meal_id: String) -> MealCard:
	if meal_id.is_empty():
		return null
	return CardCatalog.get_tile_card_by_id(meal_id) as MealCard


## The Turn (1-based) this Meal's Station cooks today, by cook order. -1 off the board.
func _cook_turn(tile: BoardCell) -> int:
	if tile == null or tile.map == null:
		return -1
	return MealRules.cook_turn_for_segment(tile.map, _get_segment_index(tile))


## Turns this Day before this Meal's Station cooks.
func _turns_before_cook(tile: BoardCell) -> int:
	if tile == null or tile.map == null:
		return 0
	return MealRules.turns_before_cook(tile.map, _get_segment_index(tile))


## Times a Meal matching filter (Callable taking the ledger entry) was served earlier today.
func _served_earlier_today(filter: Callable) -> int:
	var count := 0
	for entry: Dictionary in RunLedger.get_serves_today():
		if bool(filter.call(entry)):
			count += 1
	return count


func _served_earlier_today_by_id(meal_id: String) -> int:
	return _served_earlier_today(func(entry: Dictionary) -> bool: return str(entry.get("id", "")) == meal_id)
#endregion --- Course rules and Station perks ---


#region --- Recipe claims ---
## The station cards that fill this Meal's recipe, one per slot: named cards first, then each "any"
## slot takes the first matching card in trigger order. The Meals on a Station claim in Meal slot
## order, and each prefers cards no earlier Meal claimed; two Meals share a card only when there is
## no second match. Incomplete recipes return what they could claim.
func claimed_recipe_cards(tile: BoardCell) -> Array[TileCard]:
	if tile == null or tile.map == null:
		return []
	var cards := _station_cards(tile)
	var taken := {}
	for cell: BoardCell in MealRules.meals_on_segment(tile.map, _get_segment_index(tile)):
		var meal := cell.active_tile_card as MealCard
		if meal == null:
			continue
		var claims := meal._claim_recipe_cards(cards, taken)
		if meal == self:
			return claims
		for card: TileCard in claims:
			taken[card] = true
	return _claim_recipe_cards(cards, taken)


func _claim_recipe_cards(cards: Array[TileCard], taken: Dictionary) -> Array[TileCard]:
	var claims: Array[TileCard] = []
	for card_id: String in recipe_required_card_ids:
		var pick := _first_claimable(cards, taken, claims, func(card: TileCard) -> bool: return card.id == card_id)
		if pick != null:
			claims.append(pick)
	var counts := _recipe_slot_counts()
	var open: Array[StringName] = []
	for tag: StringName in counts:
		for _i in int(counts[tag]):
			var pick := _first_claimable(cards, taken, claims, func(card: TileCard) -> bool:
				return matches_kind_filter(card, tag))
			if pick != null:
				claims.append(pick)
			else:
				open.append(tag)
	# Slots no card of their kind filled take a wildcard card (Pastry Chef: Sweet), after every kind
	# slot claimed its own, so a Sweet slot keeps its Sweet.
	for tag: StringName in open:
		var pick := _first_claimable(cards, taken, claims, func(card: TileCard) -> bool:
			return wildcard_fills(card, tag))
		if pick != null:
			claims.append(pick)
	return claims


## First card matching filter that this Meal has not claimed yet, preferring one no other Meal took.
static func _first_claimable(cards: Array[TileCard], taken: Dictionary, claims: Array[TileCard], filter: Callable) -> TileCard:
	var shared: TileCard = null
	for card: TileCard in cards:
		if card in claims or not bool(filter.call(card)):
			continue
		if not taken.has(card):
			return card
		if shared == null:
			shared = card
	return shared
#endregion --- Recipe claims ---


#region --- Station reads for dish formulas ---
## Station cards with a kind tag, Meals and Passed Ingredients included. Used by "per Fruit on
## the station" style effects.
func _count_station_cards_by_kind(tile: BoardCell, kind: StringName) -> int:
	return _cards_by_kind(tile, kind, QueryScope.SAME_SEGMENT).size() + _filter_tile_cards_by_kind(_passed_in_cards(tile), kind).size()


## Flavour paid this Hour by station cards of a kind. Before they fire, their chips stand in.
## Passed Ingredients are left out: they count on this station but pay their Flavour at home.
func _station_flavour_for_kind(tile: BoardCell, kind: StringName, preview: bool) -> int:
	var total := 0
	for card: TileCard in _own_station_cards(tile):
		if matches_kind_filter(card, kind):
			total += _card_flavour(tile, card, preview)
	return total


## Flavour a station card paid this Hour. Before it fires, its chip stands in (preview only).
func _card_flavour(tile: BoardCell, card: TileCard, preview: bool) -> int:
	if card.hour_flavour_produced != 0 or not preview:
		return card.hour_flavour_produced
	var chip: Dictionary = card.get_board_chip(_cell_for(tile, card))
	if int(chip.get("mode", BoardChipMode.HIDDEN)) == BoardChipMode.AMOUNT and card.product == Product.FLAVOUR:
		return int(round(float(chip.get("amount", 0.0))))
	return 0


## Different Ingredient kinds on this Meal's station (Passed Ingredients and lent kinds included).
func _station_ingredient_kinds(tile: BoardCell) -> Dictionary:
	var kinds := {}
	for card: TileCard in _station_cards(tile):
		if card.type != TileCardType.INGREDIENT:
			continue
		for tag: StringName in card.get_kind_tags():
			if tag in RECIPE_INGREDIENT_TAGS:
				kinds[tag] = true
	return kinds


## Garnish stacks on every card of this Meal's station, Meals included.
func _station_garnish_stacks(tile: BoardCell) -> int:
	var total := 0
	for card: TileCard in _get_all_tile_cards_on_same_segment(tile):
		total += card.garnish_stacks
	return total


## Courses of the Meals placed anywhere on the board, this one included (course -> true).
func _courses_on_board(tile: BoardCell) -> Dictionary:
	var courses := {}
	if tile == null or tile.map == null:
		if course != Course.NONE:
			courses[course] = true
		return courses
	for card: TileCard in _get_all_placed_tile_cards(tile, TileCardType.MEAL):
		var meal := card as MealCard
		if meal != null and meal.course != Course.NONE:
			courses[meal.course] = true
	return courses


## Extra triggers the Deep Fryers on this Meal's station gave this Hour. Fried Meals read it,
## which keeps them tied to Fry now that their recipes no longer name the Deep Fryer.
## Before the Deep Fryers have triggered, a preview counts what they would give.
func _deep_fryer_triggers(tile: BoardCell, preview: bool) -> int:
	var total := 0
	if tile == null or tile.map == null:
		return total
	for card: TileCard in _own_station_cards(tile):
		if card.id != DEEP_FRYER_ID:
			continue
		if preview and card.hour_prepared_count == 0:
			total += card.get_planned_preparations(_cell_for(tile, card))
		else:
			total += card.hour_prepared_count
	return total
#endregion --- Station reads for dish formulas ---
