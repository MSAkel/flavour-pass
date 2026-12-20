class_name ChefPerk
extends Resource

## A chef's run-long ability. Each chef's perk script extends this and overrides only the hooks it
## needs. Numbers live as @export fields on the chef's .tres so they can be tuned without code.
## Hooks are called through ChefRuntime (GameManager.chef). Perks are shared Resources, so any
## per-run progress goes in the state Dictionary the runtime passes in, never on the perk itself.
## state keys starting with "hour_" clear at the start of every Hour.


#region --- Run setup ---

## Starting gold before the difficulty reduction.
func starting_gold(base_gold: int) -> int:
	return base_gold


## False hides a card from every card pick, the auto-granted card, the merchant and random
## Ingredients made mid-run (Forager never sees Meat or Seafood).
func allows_card(_card: TileCard) -> bool:
	return true

#endregion


#region --- Triggers ---

## Multiplies a card's whole output for one trigger, like a station perk (Sommelier: Beverages x1.5).
func output_scale_for(_state: Dictionary, _tile: BoardCell, _card: TileCard) -> float:
	return 1.0


## Right after a card on the board has triggered.
func after_card_triggered(_state: Dictionary, _tile: BoardCell, _card: TileCard) -> void:
	pass


## An Ingredient kind that can fill any "Any <kind>" slot of a Meal's recipe, beyond its own kind's
## slots (Pastry Chef: Sweet). Never a named card's slot or a Kitchenware slot. Empty for none.
func recipe_wildcard_tag() -> StringName:
	return &""


## Extra +Mult a served Meal pays, before Garnish and other multipliers (Pitmaster).
func meal_extra_mult(_state: Dictionary, _tile: BoardCell, _meal: MealCard) -> float:
	return 0.0


## A Meal was served. Called while it resolves, after the station counted the serving.
func on_meal_served(_state: Dictionary, _tile: BoardCell, _meal: MealCard) -> void:
	pass


## Before the first card of the Hour triggers. "hour_" state keys are already cleared.
func on_hour_started(_state: Dictionary) -> void:
	pass


## A new Day begins (Day 2 onwards), after the station perks' own Day start.
## A played card landed on the board (placed, or replacing a card; not a merge). Prep and Turn plays.
func on_card_placed(_state: Dictionary, _tile: BoardCell, _card: TileCard) -> void:
	pass


func on_day_started(_state: Dictionary) -> void:
	pass

#endregion


#region --- Stations ---

## Meals served on a Station type to reach levels 2 to 6, from the old serve leveling.
## FLAGGED (Dec 18 2026): serve leveling was removed (Station levels come only from free levels), so
## nothing calls this hook and it has no effect. Chef rework pending (Pitmaster, Chef de Cuisine).
func level_thresholds(_station_type: StationType, default_thresholds: Array[int]) -> Array[int]:
	return default_thresholds


## True when the chef keeps every perk offered at a Station level 3 or 6 pick instead of one. The
## event-Day pick (PerkManager.pick) is always one.
func takes_every_station_pick() -> bool:
	return false

#endregion


#region --- Merchant ---

## Extra tile cards on the merchant shelf.
func extra_merchant_tile_slots() -> int:
	return 0


## Merchant rerolls that cost nothing at the start of each visit.
func free_merchant_rerolls() -> int:
	return 0

#endregion
