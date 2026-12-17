extends RunStateOwner

## The run's deck: draw pile, hand and discard pile.
##
## Each chef starts with every Ingredient and Kitchenware (ChefRegistry.build_starting_deck). Meals
## are not in the deck (Fresh Board Each Day): they are owned (MealManager), and in Prep the ones not
## on the board join the prep hand (deal_meals) to be placed. A Meal in the hand is in no pile. Every
## Hour draws HOUR_DRAW cards. The Hour ends after PLAYS_PER_HOUR plays or when the player ends it,
## and the cards left in the hand are discarded. Each new Day shuffles every pile back into the draw
## pile. When the draw pile runs out partway through a draw, the discard pile is shuffled in.
##
## One copy per card: a played card leaves the deck and lives on the board until it leaves the board
## (return_from_board): the Night clears it (draw pile) unless it is locked, a replacement sends it
## to the discard pile, Bad Review sends locked cards to the draw pile. A destroyed board card is gone
## for good, and a card merged onto its board copy is used up. The board instance is a copy of the
## deck card (BoardCell.place_tile_card) and the deck gets a fresh copy of it back (make_deck_card),
## keeping its upgrade (TileCard.upgraded).
##
## The Hand scene shows this hand and the playtest bot plays from it. All numbers are untuned.

## A card joined the hand (draw or debug add).
signal cards_drawn(cards: Array[TileCard])
## The hand was emptied into the discard pile at the end of an Hour.
signal hand_discarded
## Some cards left the hand while the rest stay (the bots taking Prep's Meals out). The Hand flings
## them off.
signal hand_cards_discarded(cards: Array[TileCard])
## Any pile changed size. The deck counters listen to this.
signal piles_changed

const HOUR_DRAW := 5
const PLAYS_PER_HOUR := 3
## Prep (before Turn 1, Fresh Board Each Day): draw this many (the Meals join the same hand), place up
## to PREP_PLAYS of them, no cook. Untuned. Hand Discards can't be used in Prep.
const PREP_DRAW := 3
const PREP_PLAYS := 3
## Hand discards per Day (reset each Day). One discard throws away the whole hand and draws as many
## new cards. It does not use a play. Untuned.
const HAND_DISCARDS_PER_DAY := 4
## The removal service can't take the deck below this. A Day can play 12 cards, and a draw with
## both piles empty comes up short rather than failing. Untuned.
const MIN_DECK_SIZE := 10

## Where a card that joins the deck goes.
enum Destination {
	## Next card drawn. Several cards waiting for the top are drawn latest first.
	TOP,
	## A random spot in the draw pile.
	SHUFFLE,
	DISCARD,
	## Straight into the hand. Debug tools only.
	HAND,
}

## Why a card joined the deck. The source decides the pile (destination_for).
enum Source {
	PICK,
	MERCHANT,
	PACK,
	## Duplicate Order.
	COPY,
	DEBUG,
}

## Index 0 is the top of the pile.
var draw_pile: Array[TileCard] = []
var hand: Array[TileCard] = []
var discard_pile: Array[TileCard] = []
## Cards waiting to go on top of the draw pile at the next draw, after any Day reshuffle.
## Latest first, so the card picked last is drawn first.
var _top_queue: Array[TileCard] = []
var plays_this_hour := 0
## Hand discards left this Day (discard_hand).
var discards_left := HAND_DISCARDS_PER_DAY
## True while discard_hand redraws, so the Hand flings the old cards instead of dropping them.
var is_redrawing := false
## True while end_day puts away a hand the last Hour did not discard, so the Hand slides it away.
var is_ending_day := false
## Station kit ids the starting deck was built from (shown for random kitchens).
var kitchen_station_ids: Array[String] = []
## Each shuffle or random insert uses its own keyed RNG, so saves and what-ifs replay the same.
var _rng_ops := 0
var _day_reshuffle_pending := false
## False until a run's deck is dealt. Turn signals before that draw nothing.
var _run_active := false
## Removal service uses this visit. The price climbs within a visit and resets on the next.
var removals_this_visit := 0

const REMOVAL_BASE_PRICE := 3
const REMOVAL_PRICE_STEP := 1


func _ready() -> void:
	EventBus.turn_ended.connect(_on_turn_ended)
	EventBus.turn_started.connect(_on_turn_started)
	EventBus.merchant_closed.connect(_on_merchant_closed)


#region Run flow

func reset_for_new_run() -> void:
	draw_pile.clear()
	hand.clear()
	discard_pile.clear()
	_top_queue.clear()
	kitchen_station_ids.clear()
	plays_this_hour = 0
	discards_left = discards_per_day()
	_rng_ops = 0
	_day_reshuffle_pending = false
	_run_active = false
	removals_this_visit = 0
	piles_changed.emit()


## Deals a new run: shuffles the starting deck into the draw pile. Day 1's Prep draws the first hand
## (RoundFlow).
func start_run(cards: Array[TileCard], station_ids: Array[String] = []) -> void:
	reset_for_new_run()
	kitchen_station_ids = station_ids.duplicate()
	for card: TileCard in cards:
		if card != null:
			draw_pile.append(card)
	_shuffle(draw_pile)
	_run_active = true
	piles_changed.emit()


## Hand discards each Day: HAND_DISCARDS_PER_DAY less the difficulty's cut (Level 3 and up).
## Event perks add or take one (PerkManager.extra_discards).
func discards_per_day() -> int:
	return maxi(0, HAND_DISCARDS_PER_DAY - Difficulty.get_hand_discard_reduction(GameManager.selected_difficulty) + PerkManager.extra_discards())


## Cards a Turn draws: HOUR_DRAW plus event perks (PerkManager.extra_hour_draw), and no more than the
## hand limit allows when cards stay in the hand (PerkManager.hand_limit).
func hour_draw() -> int:
	var count := maxi(0, HOUR_DRAW + PerkManager.extra_hour_draw())
	var limit := PerkManager.hand_limit()
	if limit >= 0:
		var held := 0
		for card: TileCard in hand:
			if not (card is MealCard):
				held += 1
		count = clampi(limit - held, 0, count)
	return count


## The new Day's first draw reshuffles every pile (RoundFlow calls this as the Day starts).
func start_day() -> void:
	_day_reshuffle_pending = true
	discards_left = discards_per_day()
	piles_changed.emit()


## Shuffles every pile back together now if the new Day's reshuffle is still owed. Prep calls it as it
## opens, before the Meal offer, so the piles show the new Day while Prep's cards wait.
func apply_day_reshuffle() -> void:
	if _run_active and _day_reshuffle_pending:
		_reshuffle_for_day()
		piles_changed.emit()


## Draws the Hour's hand (hour_draw cards, joining the cards kept from the last Hour, if any).
func begin_hour() -> void:
	_draw_new_hand(hour_draw())


## Draws Prep's cards and deals meal_ids (the owned Meals not on the board) into the same hand
## (RoundFlow, as Prep opens). Plays are capped at PREP_PLAYS while in Prep; Meals use none.
func begin_prep(meal_ids: Array[String]) -> void:
	_draw_new_hand(PREP_DRAW)
	deal_meals(meal_ids)


## Prep: puts the owned Meals in meal_ids that the hand doesn't hold yet into it, as fresh copies.
## Placing one uses no play and it joins no pile. Returns how many Meals the hand holds now.
func deal_meals(meal_ids: Array[String]) -> int:
	var held: Array[String] = []
	for card: TileCard in hand:
		if card is MealCard:
			held.append(card.id)
	var dealt: Array[TileCard] = []
	for meal_id: String in meal_ids:
		var template := MealManager.template_for(meal_id)
		if template == null or meal_id in held:
			continue
		var card := make_deck_card(template)
		hand.append(card)
		dealt.append(card)
		held.append(meal_id)
	if not dealt.is_empty():
		piles_changed.emit()
		cards_drawn.emit(dealt)
	return held.size()


func hand_has_meals() -> bool:
	for card: TileCard in hand:
		if card is MealCard:
			return true
	return false


## Takes every Meal out of the hand (they stay owned). The bots place Meals straight on the board.
func drop_meals_from_hand() -> void:
	var leaving: Array[TileCard] = []
	for card: TileCard in hand:
		if card is MealCard:
			leaving.append(card)
	_take_from_hand(leaving)


func _take_from_hand(cards: Array[TileCard]) -> void:
	if cards.is_empty():
		return
	for card: TileCard in cards:
		hand.erase(card)
	piles_changed.emit()
	hand_cards_discarded.emit(cards)


## Service is starting: the prep hand is gone and Turn 1's draw comes next (turn_started).
func begin_service() -> void:
	plays_this_hour = 0


func _draw_new_hand(count: int) -> void:
	if not _run_active:
		return
	plays_this_hour = 0
	if _day_reshuffle_pending:
		_reshuffle_for_day()
	_apply_top_queue()
	var drawn: Array[TileCard] = []
	for _i in count:
		var card := _draw_one()
		if card == null:
			break
		hand.append(card)
		drawn.append(card)
	piles_changed.emit()
	if not drawn.is_empty():
		cards_drawn.emit(drawn)


## Moves the hand to the discard pile. Runs when the Hour ends. A Meal in the hand joins no pile.
## keep_cards (a Service Hour ending under the HELD_HAND event perk) leaves the hand as it is.
func end_hour(keep_cards: bool = false) -> void:
	plays_this_hour = 0
	if hand.is_empty() or keep_cards:
		return
	for card: TileCard in hand:
		if not (card is MealCard):
			discard_pile.append(card)
	hand.clear()
	piles_changed.emit()
	hand_discarded.emit()


## The Day is over: no card stays in the hand through the Day summary and the Merchant. The last
## Hour's end has usually discarded it already; a Day ended another way (the sandbox's Complete
## Day) still leaves cards, and they go to the discard pile here.
func end_day() -> void:
	if hand.is_empty():
		return
	is_ending_day = true
	end_hour()
	is_ending_day = false


## A hand card was played onto the board: it leaves the deck (the board holds it now, or it was used
## up by a merge). A Meal (Prep) just leaves the hand and uses no play.
func play(card: TileCard) -> void:
	var index := hand.find(card)
	if index < 0:
		push_warning("DeckManager: played a card that is not in the hand.")
		return
	hand.remove_at(index)
	if card is MealCard:
		piles_changed.emit()
		return
	plays_this_hour += 1
	piles_changed.emit()


## Prep: a card played this Prep was taken back off the board (Board.return_prep_card_to_hand). A
## fresh deck card of it, upgraded kept, joins the hand and its play is given back. Returns the hand
## card, or null for a Meal (Meals go back through deal_meals).
func take_back_to_hand(board_card: TileCard) -> TileCard:
	if board_card == null or board_card is MealCard:
		return null
	var card := make_deck_card(board_card)
	hand.append(card)
	plays_this_hour = maxi(0, plays_this_hour - 1)
	piles_changed.emit()
	var drawn: Array[TileCard] = [card]
	cards_drawn.emit(drawn)
	return card


## True once the Hour's (or Prep's) plays are used up or the hand is empty.
func is_hour_finished() -> bool:
	return plays_this_hour >= plays_limit() or hand.is_empty()


## Plays allowed with the current hand: PREP_PLAYS in Prep (Meals use none), else PLAYS_PER_HOUR.
## In Prep the hand stays after its plays are used (Meals can still be placed) until Start Service.
func plays_limit() -> int:
	return PREP_PLAYS if RoundFlow.is_in_prep() else plays_per_hour()


## Plays in a Service Turn today: PLAYS_PER_HOUR, fewer under Short Prep.
func plays_per_hour() -> int:
	return mini(PLAYS_PER_HOUR, EventManager.short_prep_plays()) if EventManager.active_event == EventManager.Type.SHORT_PREP else PLAYS_PER_HOUR


func plays_left() -> int:
	return maxi(0, plays_limit() - plays_this_hour)


## True when card may leave the hand now: a Meal always (no play), a deck card while plays are left.
func can_play_from_hand(card: TileCard) -> bool:
	return card is MealCard or plays_left() > 0


## True when a discard is left this Day and there is a hand to throw away. Not in Prep.
func can_discard_hand() -> bool:
	return _run_active and discards_left > 0 and not hand.is_empty() and not RoundFlow.is_in_prep()


## Throws the whole hand on the discard pile and draws as many new cards (the draw pile reshuffles
## the discard pile in when it runs out, so the new hand can hold cards just thrown away). Uses one
## of the Day's discards, not a play. Returns false when no discard is left.
func discard_hand() -> bool:
	if not can_discard_hand():
		return false
	discards_left -= 1
	var count := hand.size()
	discard_pile.append_array(hand)
	hand.clear()
	is_redrawing = true
	hand_discarded.emit()
	var drawn: Array[TileCard] = []
	for _i in count:
		var card := _draw_one()
		if card == null:
			break
		hand.append(card)
		drawn.append(card)
	piles_changed.emit()
	if not drawn.is_empty():
		cards_drawn.emit(drawn)
	is_redrawing = false
	return true


func _on_turn_ended() -> void:
	end_hour(PerkManager.keeps_hand())


func _on_turn_started() -> void:
	begin_hour()


func _on_merchant_closed() -> void:
	removals_this_visit = 0

#endregion

#region Gaining and removing cards

static func destination_for(source: Source) -> Destination:
	match source:
		Source.PICK:
			return Destination.TOP
		Source.DEBUG:
			return Destination.HAND
	return Destination.SHUFFLE


## Adds a copy of card to the deck. The pile follows from source. Returns the deck copy.
## Pool cards are shared templates, so the deck always keeps its own instance.
## Meals never join the deck: a Meal goes to the owned Meals instead (MealManager.gain, which refuses
## one already owned or past the limit) and this returns null.
func gain_card(card: TileCard, source: Source) -> TileCard:
	if card == null:
		return null
	if card is MealCard:
		MealManager.gain(card.id)
		return null
	var copy := make_deck_card(card)
	match destination_for(source):
		Destination.TOP:
			_top_queue.push_front(copy)
		Destination.SHUFFLE:
			_insert_shuffled(copy)
		Destination.DISCARD:
			discard_pile.append(copy)
		Destination.HAND:
			hand.append(copy)
			var drawn: Array[TileCard] = [copy]
			cards_drawn.emit(drawn)
	piles_changed.emit()
	CollectionStats.record_deck_card(copy)
	# Picked counts only the player's own choices, not copies or debug cards.
	if source == Source.PICK or source == Source.MERCHANT or source == Source.PACK:
		CollectionStats.record_pick(CollectionStats.GROUP_CARD, copy.id)
	# Save and tutorial listeners treat this as "a card joined the deck".
	EventBus.tile_card_selected.emit(copy)
	return copy


## A board card left the board without being destroyed (the Night, a replacement, Bad Review): a
## fresh deck card of it, upgraded kept, goes to destination (TOP and HAND are treated as SHUFFLE).
## Meals never join the deck.
func return_from_board(board_card: TileCard, destination: Destination = Destination.SHUFFLE) -> TileCard:
	if board_card == null or board_card is MealCard:
		return null
	var card := make_deck_card(board_card)
	if destination == Destination.DISCARD:
		discard_pile.append(card)
	else:
		_insert_shuffled(card)
	piles_changed.emit()
	return card


## A clean deck instance of card: a fresh copy with its upgrade, no board state.
static func make_deck_card(card: TileCard) -> TileCard:
	var copy := card.duplicate(true) as TileCard
	copy.upgraded = card.upgraded
	copy.activation_count = 0
	copy.is_garnished = false
	copy.is_active = true
	return copy


## Every card in the deck, whatever pile it sits in. Cards on the board and Meals in Prep's hand are
## not deck cards.
func all_cards() -> Array[TileCard]:
	var cards: Array[TileCard] = []
	cards.append_array(_top_queue)
	cards.append_array(draw_pile)
	for card: TileCard in hand:
		if not (card is MealCard):
			cards.append(card)
	cards.append_array(discard_pile)
	return cards


func deck_size() -> int:
	var held := 0
	for card: TileCard in hand:
		if not (card is MealCard):
			held += 1
	return _top_queue.size() + draw_pile.size() + held + discard_pile.size()


## The cards still to draw this Day, cards queued for the top included. Order is not meaningful.
func draw_pile_cards() -> Array[TileCard]:
	var cards: Array[TileCard] = []
	cards.append_array(_top_queue)
	cards.append_array(draw_pile)
	return cards


func draw_pile_size() -> int:
	return _top_queue.size() + draw_pile.size()


func can_remove_card() -> bool:
	return deck_size() > MIN_DECK_SIZE


func removal_price() -> int:
	return REMOVAL_BASE_PRICE + REMOVAL_PRICE_STEP * removals_this_visit


## Merchant removal service, step 1: pays for one removal. The player then picks a card or skips,
## and skipping does not refund the Gold. False when the deck is at its minimum or Gold is short.
func pay_for_removal() -> bool:
	if not can_remove_card() or not EconomyManager.can_afford(removal_price()):
		return false
	var price := removal_price()
	# Count it first, so the gold_changed refresh already shows the next price.
	removals_this_visit += 1
	EconomyManager.remove(price)
	return true


## Merchant removal service in one go: pays and destroys a deck card for good. The bots use it.
func buy_removal(card: TileCard) -> bool:
	if not all_cards().has(card) or not pay_for_removal():
		return false
	return remove_card(card)


## Destroys a deck card for good (the removal service). Board cards are not deck cards and are not
## touched. Techniques that react to destroyed cards hear it.
func remove_card(card: TileCard) -> bool:
	for pile: Array[TileCard] in [_top_queue, draw_pile, hand, discard_pile]:
		var index := pile.find(card)
		if index >= 0:
			pile.remove_at(index)
			piles_changed.emit()
			RunLedger.record_card_destroyed(card)
			TechniqueManager.after_deck_card_destroyed(card)
			return true
	return false

#endregion

#region Piles

## Out of Stock cards are skipped: they stay where they are in the draw pile until the Day ends.
func _draw_one() -> TileCard:
	var index := _first_drawable(draw_pile)
	if index < 0:
		if _first_drawable(discard_pile) < 0:
			return null
		draw_pile.append_array(discard_pile)
		discard_pile.clear()
		_shuffle(draw_pile)
		index = _first_drawable(draw_pile)
		if index < 0:
			return null
	return draw_pile.pop_at(index)


func _first_drawable(pile: Array[TileCard]) -> int:
	for i in pile.size():
		if not EventManager.is_card_out_of_stock(pile[i]):
			return i
	return -1


func _reshuffle_for_day() -> void:
	_day_reshuffle_pending = false
	for card: TileCard in hand:
		if not (card is MealCard):
			draw_pile.append(card)
	draw_pile.append_array(discard_pile)
	hand.clear()
	discard_pile.clear()
	_shuffle(draw_pile)


func _apply_top_queue() -> void:
	if _top_queue.is_empty():
		return
	var queued := _top_queue.duplicate()
	_top_queue.clear()
	# Latest first, so it ends up on the very top.
	queued.reverse()
	for card: TileCard in queued:
		draw_pile.push_front(card)


func _insert_shuffled(card: TileCard) -> void:
	var rng := _next_rng()
	draw_pile.insert(rng.randi_range(0, draw_pile.size()), card)


func _shuffle(pile: Array[TileCard]) -> void:
	RunRng.shuffle_with(_next_rng(), pile)


func _next_rng() -> RandomNumberGenerator:
	_rng_ops += 1
	return RunRng.create_rng("deck:%d" % _rng_ops)

#endregion

#region Save / load and what-if snapshots

func run_state_key() -> String:
	return "deck"


func capture_run_state() -> Dictionary:
	return {
		"top_queue": _ids_of(_top_queue),
		"draw": _ids_of(draw_pile),
		"hand": _ids_of(hand),
		"discard": _ids_of(discard_pile),
		"plays_this_hour": plays_this_hour,
		"rng_ops": _rng_ops,
		"day_reshuffle_pending": _day_reshuffle_pending,
		"discards_left": discards_left,
		"kitchen": kitchen_station_ids.duplicate(),
		"removals_this_visit": removals_this_visit,
		"run_active": _run_active,
	}


func apply_run_state(state: Dictionary) -> void:
	_top_queue = _cards_of(state.get("top_queue", []))
	draw_pile = _cards_of(state.get("draw", []))
	hand = _cards_of(state.get("hand", []))
	discard_pile = _cards_of(state.get("discard", []))
	plays_this_hour = int(state.get("plays_this_hour", 0))
	_rng_ops = int(state.get("rng_ops", 0))
	_day_reshuffle_pending = bool(state.get("day_reshuffle_pending", false))
	discards_left = int(state.get("discards_left", discards_per_day()))
	kitchen_station_ids.assign(state.get("kitchen", []))
	# Saves from when every Hour had a card pick: the Hour's draw waited for that pick. Draw it now.
	if bool(state.get("draw_pending", false)) and hand.is_empty() and not RoundFlow.is_transitioning():
		begin_hour.call_deferred()
	removals_this_visit = int(state.get("removals_this_visit", 0))
	_run_active = bool(state.get("run_active", not state.is_empty()))
	# RoundFlow restores first. A save taken between Days (summary, Merchant) that still holds a
	# hand would let those cards be played there: they go to the discard pile, which the next Day
	# reshuffles anyway.
	if RoundFlow.is_transitioning() and not hand.is_empty():
		discard_pile.append_array(hand)
		hand.clear()
	piles_changed.emit()


## Shallow copy of every pile for the playtest bot's what-ifs. Cards are not copied.
func capture_snapshot() -> Dictionary:
	return {
		"top_queue": _top_queue.duplicate(),
		"draw": draw_pile.duplicate(),
		"hand": hand.duplicate(),
		"discard": discard_pile.duplicate(),
		"plays_this_hour": plays_this_hour,
		"rng_ops": _rng_ops,
		"day_reshuffle_pending": _day_reshuffle_pending,
		"removals_this_visit": removals_this_visit,
	}


func restore_snapshot(state: Dictionary) -> void:
	_top_queue.assign(state["top_queue"])
	draw_pile.assign(state["draw"])
	hand.assign(state["hand"])
	discard_pile.assign(state["discard"])
	plays_this_hour = int(state["plays_this_hour"])
	_rng_ops = int(state["rng_ops"])
	_day_reshuffle_pending = bool(state["day_reshuffle_pending"])
	removals_this_visit = int(state["removals_this_visit"])
	piles_changed.emit()


static func _ids_of(cards: Array[TileCard]) -> Array:
	var entries: Array = []
	for card: TileCard in cards:
		if card.upgraded:
			entries.append({"id": String(card.id), "upgraded": true})
		else:
			entries.append(String(card.id))
	return entries


static func _cards_of(entries: Array) -> Array[TileCard]:
	var cards: Array[TileCard] = []
	for entry: Variant in entries:
		var card_id := ""
		var upgraded := false
		if entry is Dictionary:
			card_id = String((entry as Dictionary).get("id", ""))
			upgraded = bool((entry as Dictionary).get("upgraded", false))
		else:
			card_id = String(entry)
		var template := CardCatalog.get_tile_card_by_id(card_id)
		if template == null:
			push_warning("DeckManager: saved deck card '%s' is not in the pool." % card_id)
			continue
		var card := make_deck_card(template)
		card.upgraded = upgraded
		cards.append(card)
	return cards

#endregion
