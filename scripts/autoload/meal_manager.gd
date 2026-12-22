extends RunStateOwner

## The Meals the player owns (Fresh Board Each Day, design: the "Agreed plan" tab of the project doc
## "Fresh Board Each Day"). Meals are not in the deck: each Prep offers OFFER_SIZE Meals to pick 1
## from (MealOfferOverlay). There is no limit to how many the player holds, and Meals can't be sold.
## In Prep the owned Meals not on the board sit in the prep hand (RoundFlow.PrepStage.CARDS) and
## are played onto the Meal slots like cards; a placed Meal can still be moved or swapped by drag or
## clicks (Board.move_in_prep). A placed Meal's board card is a copy. Placed Meals stay on their slots
## from Day to Day (the Night doesn't clear them and can't lock them); in Prep they can be moved,
## swapped, replaced by a hand Meal or taken back to the hand with a right click (unplace, through
## Board.return_prep_card_to_hand), and only the owned Meals not on the board come to the hand.
##
## Rerolls: FREE_REROLLS per run, then REROLL_BASE_PRICE Gold rising by REROLL_PRICE_STEP each paid
## reroll (the climb carries over the run). Offers come from the Meals the chef can see
## (CardCatalog.get_draw_pool) that are not owned, at most MAX_PER_COURSE of one course; Day 1's
## offer starts with the chef's signature Meals (ChefRegistry.get_signature_meal_ids). All numbers untuned.

signal owned_changed
signal offer_changed

const OFFER_SIZE := 3
## No offer holds more than this many Meals of one course (MealCard.Course).
const MAX_PER_COURSE := 2
const FREE_REROLLS := 2
const REROLL_BASE_PRICE := 3
const REROLL_PRICE_STEP := 1

## Owned Meal ids, in the order they were picked.
var owned_ids: Array[String] = []
## Meal ids on offer this Prep. Empty once today's pick is taken.
var offer_ids: Array[String] = []
## True once today's Meal has been picked (or skipped).
var picked_today := false
var free_rerolls_left := FREE_REROLLS
## Paid rerolls this run (sets the next price).
var paid_rerolls := 0
## Offers rolled this run, so every roll has its own RNG stream.
var _offers_rolled := 0
## The Day this Prep's offer was rolled for.
var _offer_day := 0
## True while apply_run_state runs: the save's hand and board are restored as saved.
var _restoring := false


func _ready() -> void:
	owned_changed.connect(_return_unplaced_to_hand)
	EventBus.card_played.connect(func(_card_ui: CardUI) -> void: _return_unplaced_to_hand())


func reset_for_new_run() -> void:
	owned_ids.clear()
	offer_ids.clear()
	picked_today = false
	free_rerolls_left = FREE_REROLLS
	paid_rerolls = 0
	_offers_rolled = 0
	_offer_day = 0
	owned_changed.emit()
	offer_changed.emit()


#region Offer

## Meals each offer shows: OFFER_SIZE plus the Wider Menu event perk (PerkManager.extra_meal_choices).
func offer_size() -> int:
	return OFFER_SIZE + PerkManager.extra_meal_choices()


## Called when Prep opens. Rolls today's offer once per Day (a Continue keeps the saved one).
func on_prep_started() -> void:
	if _offer_day == GameManager.current_round:
		return
	_offer_day = GameManager.current_round
	picked_today = false
	_roll_offer()


func can_pick() -> bool:
	return not picked_today and not offer_ids.is_empty()


## Takes offer_ids[index]. False when it can't (no pick left).
func pick_offer(index: int) -> bool:
	if not can_pick() or index < 0 or index >= offer_ids.size():
		return false
	var meal_id := offer_ids[index]
	owned_ids.append(meal_id)
	picked_today = true
	offer_ids.clear()
	CollectionStats.record_pick(CollectionStats.GROUP_CARD, meal_id)
	var template := template_for(meal_id)
	if template != null:
		CollectionStats.record_deck_card(template)
	owned_changed.emit()
	offer_changed.emit()
	return true


## Adds a Meal from outside the offer (a debug tool, a pack, a card effect). False when it is already
## owned.
func gain(meal_id: String) -> bool:
	if owns(meal_id) or template_for(meal_id) == null:
		return false
	owned_ids.append(meal_id)
	owned_changed.emit()
	return true


## Gives up today's pick.
func skip_offer() -> void:
	picked_today = true
	offer_ids.clear()
	offer_changed.emit()


## 0 while a free reroll is left.
func reroll_price() -> int:
	if free_rerolls_left > 0:
		return 0
	return REROLL_BASE_PRICE + REROLL_PRICE_STEP * paid_rerolls


func can_reroll() -> bool:
	return not picked_today and not offer_ids.is_empty() and EconomyManager.can_afford(reroll_price())


func reroll() -> bool:
	if not can_reroll():
		return false
	var price := reroll_price()
	if free_rerolls_left > 0:
		free_rerolls_left -= 1
	else:
		paid_rerolls += 1
		EconomyManager.remove(price)
	_roll_offer()
	return true


func _roll_offer() -> void:
	_offers_rolled += 1
	var rng := RunRng.create_rng("meal_offer:%d" % _offers_rolled)
	var picked: Array[String] = []
	var course_counts: Dictionary[int, int] = {}
	if GameManager.current_round <= 1 and _offers_rolled == 1:
		for meal_id: String in ChefRegistry.get_signature_meal_ids(GameManager.selected_chef):
			if picked.size() < offer_size() and meal_id not in owned_ids and meal_id not in picked:
				_try_offer(meal_id, picked, course_counts)
	var pool: Array[String] = []
	for meal_id: String in ChefRegistry.meal_pool_ids():
		if meal_id not in owned_ids and meal_id not in picked:
			pool.append(meal_id)
	RunRng.shuffle_with(rng, pool)
	for meal_id: String in pool:
		if picked.size() >= offer_size():
			break
		_try_offer(meal_id, picked, course_counts)
	offer_ids = picked
	offer_changed.emit()


## Adds meal_id to the offer unless MAX_PER_COURSE of its course are already in it.
func _try_offer(meal_id: String, picked: Array[String], course_counts: Dictionary[int, int]) -> void:
	var template := template_for(meal_id)
	if template == null:
		return
	var course := int(template.course)
	var count: int = course_counts.get(course, 0)
	if count >= MAX_PER_COURSE:
		return
	course_counts[course] = count + 1
	picked.append(meal_id)

#endregion

#region Owned

func owns(meal_id: String) -> bool:
	return meal_id in owned_ids


## The template for an owned Meal id.
static func template_for(meal_id: String) -> MealCard:
	return CardCatalog.get_tile_card_by_id(meal_id) as MealCard


## The board spot holding meal_id, or null.
func placed_cell(board: Board, meal_id: String) -> BoardCell:
	if board == null:
		return null
	for cell: BoardCell in board.get_all_cells_with_cards():
		if cell.active_tile_card is MealCard and cell.active_tile_card.id == meal_id:
			return cell
	return null


func is_placed(meal_id: String) -> bool:
	return placed_cell(StationManager.get_board(), meal_id) != null


## Owned Meals not on the board.
func unplaced_ids() -> Array[String]:
	var ids: Array[String] = []
	for meal_id: String in owned_ids:
		if not is_placed(meal_id):
			ids.append(meal_id)
	return ids


## In Prep after the offer, a Meal that left the board (swapped out by a hand Meal, taken back from
## its slot) or was gained comes back to the hand. Not for the bots: they place Meals straight on the
## board (place) and play Prep's hand without them.
func _return_unplaced_to_hand() -> void:
	if _restoring:
		return
	if RoundFlow.is_in_prep() and not RoundFlow.is_choosing_meal() and not PlaytestContext.skip_presentation:
		DeckManager.deal_meals(unplaced_ids())

#endregion

#region Placement

## True when meal_id may go on cell now (the Meal moves there if it is already placed, and the Meal
## on cell, if any, swaps into its old spot or goes back to the list).
func can_place(board: Board, meal_id: String, cell: BoardCell) -> bool:
	if board == null or cell == null or not owns(meal_id):
		return false
	if not board.is_meal_slot(cell.coordinates) or cell.is_placement_blocked():
		return false
	var from := placed_cell(board, meal_id)
	if from == cell:
		return false
	var template := template_for(meal_id)
	if template == null:
		return false
	# Meals go only on a Station that is home to them: a type of their family, or no type.
	var segment := board.get_segment_index(cell.coordinates)
	if not StationManager.is_meal_home(segment, template):
		return false
	# A Station never holds two copies of one Meal. The one moving and the one leaving don't count.
	for other: BoardCell in board.get_cells_in_segment(segment):
		if other == cell or other == from:
			continue
		if other.active_tile_card != null and other.active_tile_card.id == meal_id:
			return false
	var occupant := cell.active_tile_card
	if occupant != null and from != null:
		# The occupant swaps into from: it must not repeat on from's Station either.
		var from_segment := board.get_segment_index(from.coordinates)
		if from_segment != segment and not StationManager.is_meal_home(from_segment, occupant):
			return false
		if from_segment != segment:
			for other: BoardCell in board.get_cells_in_segment(from_segment):
				if other != from and other.active_tile_card != null and other.active_tile_card.id == occupant.id:
					return false
	return true


## Places meal_id on cell (see can_place). Returns false when it can't.
func place(board: Board, meal_id: String, cell: BoardCell) -> bool:
	if not can_place(board, meal_id, cell):
		return false
	var from := placed_cell(board, meal_id)
	var occupant_id := ""
	if cell.active_tile_card != null:
		occupant_id = cell.active_tile_card.id
		NightManager.forget_lock(cell.coordinates)
		cell.remove_tile_card()
	if from != null:
		NightManager.forget_lock(from.coordinates)
		from.remove_tile_card()
		if occupant_id != "" and owns(occupant_id):
			from.place_tile_card(template_for(occupant_id))
	cell.place_tile_card(template_for(meal_id))
	_after_board_change(board)
	owned_changed.emit()
	return true


## Takes a placed Meal back to the list.
func unplace(board: Board, cell: BoardCell) -> bool:
	if board == null or cell == null or not (cell.active_tile_card is MealCard):
		return false
	NightManager.forget_lock(cell.coordinates)
	cell.remove_tile_card()
	_after_board_change(board)
	owned_changed.emit()
	return true


func _after_board_change(board: Board) -> void:
	if board != null:
		board.refresh_board_output_chips()
	StationManager.evaluate_station_types()

#endregion

#region Run save

func run_state_key() -> String:
	return "meals"


func capture_run_state() -> Dictionary:
	return {
		"owned": owned_ids.duplicate(),
		"offer": offer_ids.duplicate(),
		"picked_today": picked_today,
		"free_rerolls_left": free_rerolls_left,
		"paid_rerolls": paid_rerolls,
		"offers_rolled": _offers_rolled,
		"offer_day": _offer_day,
	}


func apply_run_state(state: Dictionary) -> void:
	owned_ids.assign(state.get("owned", []))
	offer_ids.assign(state.get("offer", []))
	picked_today = bool(state.get("picked_today", false))
	free_rerolls_left = int(state.get("free_rerolls_left", FREE_REROLLS))
	paid_rerolls = int(state.get("paid_rerolls", 0))
	_offers_rolled = int(state.get("offers_rolled", 0))
	_offer_day = int(state.get("offer_day", 0))
	# The saved hand already holds the unplaced Meals, and the board isn't restored yet (every Meal
	# would read as unplaced), so this emit must not deal Meals into the hand.
	_restoring = true
	owned_changed.emit()
	_restoring = false
	offer_changed.emit()

#endregion
