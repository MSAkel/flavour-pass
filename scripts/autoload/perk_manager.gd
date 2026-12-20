extends RunStateOwner

## Run perks (Fresh Board Each Day, design: the "Agreed plan" tab of the project doc "Fresh Board Each
## Day"). Two kinds share owned_ids:
## - Station perks, from the Station level 3 and 6 picks (StationManager, take), id
##   "<type id>:choice|capstone:<index>": each works on every Station of its type while its setup is met
##   (StationManager.get_active_perks).
## - Event perks (EventPerks, user Dec 15 2026): after an event Day (EventManager.EVENT_ROUNDS) but the
##   last, the perk pick before the Night offers OFFER_SIZE of them not owned yet and the player keeps 1 (every chef,
##   Chef de Cuisine included: keeping every option is for Station picks only). Some act once when taken (_apply), the
##   rest through the queries in "Event perk effects". UPGRADE_TWO, STATION_LEVELS and CULL_KIND wait
##   in pending_choices for the player's choice (PerkPanel; the bots answer it themselves).
## Names are placeholders; numbers untuned.

signal perks_changed
signal offer_changed
## The Stations' extra regular spots changed (FRONT_SLOTS, BACK_SLOTS). The board adds them.
signal board_slots_changed

const OFFER_SIZE := 2
## The perk pick after event Days (EventPerks).
const EVENT_DAY_PERKS_ENABLED := true

## Station perk ids: "<station type id>:choice:<index>" or "<station type id>:capstone:<index>".
const CHOICE_TAG := "choice"
const CAPSTONE_TAG := "capstone"

var owned_ids: Array[String] = []
var offer_ids: Array[String] = []
var _offers_rolled := 0
## Taken event perks still waiting for the player's choice, oldest first.
var pending_choices: Array[String] = []
## Free Merchant rerolls banked by MERCHANT_REROLLS, used after a visit's own free ones.
var merchant_rerolls := 0
## True once SECOND_CHANCE gave its extra Turn.
var second_chance_used := false


func reset_for_new_run() -> void:
	owned_ids.clear()
	offer_ids.clear()
	_offers_rolled = 0
	pending_choices.clear()
	merchant_rerolls = 0
	second_chance_used = false
	board_slots_changed.emit()
	perks_changed.emit()
	offer_changed.emit()


## True when this Day's Service is followed by a perk pick (before the Night): an event Day that is not the run's last.
func offers_after_day(day: int) -> bool:
	if not EVENT_DAY_PERKS_ENABLED:
		return false
	return day in EventManager.EVENT_ROUNDS and day < ScoreProgression.RUN_LENGTH_ROUNDS


func has(perk_id: String) -> bool:
	return perk_id in owned_ids


#region Pool

## The event-Day offer pool (EventPerks.IDS).
func pool_ids() -> Array[String]:
	return EventPerks.IDS.duplicate()


## The StationPerk behind a Station perk id, or null (an unknown id).
static func station_perk(perk_id: String) -> StationPerk:
	var parts := perk_id.split(":")
	if parts.size() != 3:
		return null
	var station_type := StationManager.get_station_type_by_id(parts[0])
	if station_type == null:
		return null
	var options := station_type.choice_options if parts[1] == CHOICE_TAG else station_type.capstone_options
	var index := int(parts[2])
	if index < 0 or index >= options.size():
		return null
	return options[index]


## The Station type a Station perk works on ("" for an unknown id).
static func station_type_of(perk_id: String) -> String:
	var parts := perk_id.split(":")
	return parts[0] if parts.size() == 3 else ""


## Owned Station perks that work on Stations of type_id.
func station_perks_for_type(type_id: String) -> Array[StationPerk]:
	var perks: Array[StationPerk] = []
	if type_id.is_empty():
		return perks
	for perk_id: String in owned_ids:
		if station_type_of(perk_id) == type_id:
			var perk := station_perk(perk_id)
			if perk != null:
				perks.append(perk)
	return perks


## The name an owned Station perk gives every card with this id (StationPerk.card_name), or "".
## Card.name reads it.
func card_name(card_id: String) -> String:
	for perk_id: String in owned_ids:
		var perk := station_perk(perk_id)
		if perk != null:
			var renamed := perk.card_name(card_id)
			if not renamed.is_empty():
				return renamed
	return ""


## Player-facing name: the event perk's or Station perk's title.
static func title(perk_id: String) -> String:
	if EventPerks.is_event_perk(perk_id):
		return EventPerks.title(perk_id)
	var perk := station_perk(perk_id)
	return perk.title if perk != null else perk_id


## Player-facing rules text ({tokens} intact).
static func description(perk_id: String) -> String:
	if EventPerks.is_event_perk(perk_id):
		return EventPerks.description(perk_id)
	var perk := station_perk(perk_id)
	return perk.description if perk != null else ""

#endregion

#region Offer

## Rolls the event perk offer: OFFER_SIZE perks not owned yet.
func roll_offer() -> void:
	_offers_rolled += 1
	var rng := RunRng.create_rng("perk_offer:%d" % _offers_rolled)
	var pool: Array[String] = []
	for perk_id: String in pool_ids():
		if not has(perk_id):
			pool.append(perk_id)
	RunRng.shuffle_with(rng, pool)
	offer_ids = pool.slice(0, OFFER_SIZE)
	offer_changed.emit()


## Keeps offer_ids[index], one event perk for every chef. -1 skips.
func pick(index: int) -> void:
	if index >= 0 and index < offer_ids.size():
		_take(offer_ids[index])
	offer_ids.clear()
	offer_changed.emit()
	perks_changed.emit()
	for seg in StationManager.get_station_count():
		EventBus.station_state_changed.emit(seg)


func _take(perk_id: String) -> void:
	if has(perk_id):
		return
	owned_ids.append(perk_id)
	if EventPerks.is_event_perk(perk_id):
		_apply(perk_id)


## Keeps these perks (a Station level 3 or 6 pick, StationManager.resolve_choice).
func take(perk_ids: Array[String]) -> void:
	for perk_id: String in perk_ids:
		_take(perk_id)
	perks_changed.emit()
	for seg in StationManager.get_station_count():
		EventBus.station_state_changed.emit(seg)

#endregion

#region Event perks taken

## An event perk was just taken: the ones that act once act now; the ones that ask for a choice wait in
## pending_choices.
func _apply(perk_id: String) -> void:
	match perk_id:
		EventPerks.MEAL_REROLLS:
			MealManager.free_rerolls_left += EventPerks.MEAL_REROLL_GAIN
			MealManager.offer_changed.emit()
		EventPerks.MERCHANT_REROLLS:
			merchant_rerolls += EventPerks.MERCHANT_REROLL_GAIN
		EventPerks.GOLD:
			EconomyManager.add(EventPerks.GOLD_GAIN)
		EventPerks.UPGRADE_GAMBLE:
			_upgrade_gamble()
		EventPerks.LOCKS:
			NightManager.bonus_locks += EventPerks.LOCK_GAIN
			NightManager.locks_changed.emit()
		EventPerks.FRONT_SLOTS, EventPerks.BACK_SLOTS:
			board_slots_changed.emit()
		_:
			if EventPerks.needs_choice(perk_id) and not choice_options(perk_id).is_empty():
				pending_choices.append(perk_id)


## UPGRADE_GAMBLE: upgrades GAMBLE_UPGRADES random deck cards, then destroys GAMBLE_DESTROYS random
## others (never below DeckManager.MIN_DECK_SIZE). Board cards count as deck cards (reach_cards).
func _upgrade_gamble() -> void:
	var rng := RunRng.create_rng("event_perk:%s:%d" % [EventPerks.UPGRADE_GAMBLE, GameManager.current_round])
	var upgradable := upgradable_cards()
	RunRng.shuffle_with(rng, upgradable)
	var upgraded := upgradable.slice(0, EventPerks.GAMBLE_UPGRADES)
	for card: TileCard in upgraded:
		_upgrade_card(card)
	var others: Array[TileCard] = []
	for card: TileCard in reach_cards():
		if not upgraded.has(card):
			others.append(card)
	RunRng.shuffle_with(rng, others)
	var destroyed := 0
	for card: TileCard in others:
		if destroyed >= EventPerks.GAMBLE_DESTROYS or reach_size() <= DeckManager.MIN_DECK_SIZE:
			break
		if _destroy_card(card):
			destroyed += 1
	DeckManager.piles_changed.emit()


## The cards the deck-card event perks (UPGRADE_TWO, UPGRADE_GAMBLE, CULL_KIND) work on: the deck's
## piles plus every card on the board but the Meals. The pick comes before the Night, so cards the
## Night would send back to the deck are still on the board; they count as they did when the pick
## followed the Night (user, Dec 20 2026). Last Night's locks count too: tonight's are not picked yet.
func reach_cards() -> Array[TileCard]:
	var cards := DeckManager.all_cards()
	cards.append_array(_board_cards())
	return cards


## How many cards reach_cards holds, for the DeckManager.MIN_DECK_SIZE floor.
func reach_size() -> int:
	return DeckManager.deck_size() + _board_cards().size()


func _board_cards() -> Array[TileCard]:
	var cards: Array[TileCard] = []
	var board := StationManager.get_board()
	if board == null or not is_instance_valid(board):
		return cards
	for cell: BoardCell in board.get_all_cells_with_cards():
		if not (cell.active_tile_card is MealCard):
			cards.append(cell.active_tile_card)
	return cards


## The board cell holding card, or null when it is a deck card.
func _board_cell_of(card: TileCard) -> BoardCell:
	var board := StationManager.get_board()
	if board == null or not is_instance_valid(board):
		return null
	return board.get_cell_for_tile_card(card)


## Upgrades a reach_cards card: a deck card at once, a board card through the board's upgrade.
func _upgrade_card(card: TileCard) -> void:
	var cell := _board_cell_of(card)
	if cell != null:
		CondimentBoardEffects.upgrade_placed_at(cell)
	else:
		card.upgraded = true


## Destroys a reach_cards card for good, a board card as a deck card would be (no board destroy
## hooks, no Ward). False when the card was in neither.
func _destroy_card(card: TileCard) -> bool:
	var cell := _board_cell_of(card)
	if cell == null:
		return DeckManager.remove_card(card)
	NightManager.forget_lock(cell.coordinates)
	cell.map.destroy_placed_tile_card(card)
	cell.map.refresh_board_output_chips()
	StationManager.evaluate_station_types()
	RunLedger.record_card_destroyed(card)
	TechniqueManager.after_deck_card_destroyed(card)
	return true


## The oldest taken perk still waiting for its choice, or "".
func pending_choice() -> String:
	return pending_choices[0] if not pending_choices.is_empty() else ""


## What the player can choose for perk_id: Station type ids (STATION_LEVELS) or the Ingredient kinds
## the deck holds (CULL_KIND). UPGRADE_TWO picks deck cards instead (upgradable_cards).
func choice_options(perk_id: String) -> Array[String]:
	var options: Array[String] = []
	match perk_id:
		EventPerks.STATION_LEVELS:
			for station_type: StationType in StationManager.get_station_types():
				options.append(station_type.id)
		EventPerks.CULL_KIND:
			var counts := kind_counts()
			for kind: StringName in IngredientKindRules.RULE_KINDS:
				if int(counts.get(kind, 0)) > 0:
					options.append(String(kind))
		EventPerks.UPGRADE_TWO:
			if not upgradable_cards().is_empty():
				options.append(EventPerks.UPGRADE_TWO)
	return options


## Deck cards per Ingredient kind (IngredientKindRules.rule_kind), board cards included (reach_cards).
func kind_counts() -> Dictionary:
	var counts := {}
	for card: TileCard in reach_cards():
		var kind := IngredientKindRules.rule_kind(card)
		if kind != &"":
			counts[kind] = int(counts.get(kind, 0)) + 1
	return counts


## Player-facing label for one of choice_options(perk_id).
func choice_label(perk_id: String, option: String) -> String:
	match perk_id:
		EventPerks.STATION_LEVELS:
			var station_type := StationManager.get_station_type_by_id(option)
			if station_type != null:
				return "%s (Level %d)" % [station_type.display_name, StationManager.get_type_level(option)]
		EventPerks.CULL_KIND:
			return "%s (%d cards)" % [EventPerks.kind_name(StringName(option)), int(kind_counts().get(StringName(option), 0))]
	return option


## False for a kind whose removal would take the deck below DeckManager.MIN_DECK_SIZE.
func can_choose(perk_id: String, option: String) -> bool:
	if perk_id == EventPerks.CULL_KIND:
		var count := int(kind_counts().get(StringName(option), 0))
		return reach_size() - count >= DeckManager.MIN_DECK_SIZE
	return option in choice_options(perk_id)


## Answers the oldest pending choice (STATION_LEVELS: a Station type id; CULL_KIND: a kind tag).
func resolve_choice(option: String) -> bool:
	var perk_id := pending_choice()
	if perk_id.is_empty() or not can_choose(perk_id, option):
		return false
	match perk_id:
		EventPerks.STATION_LEVELS:
			StationManager.add_free_level(option, EventPerks.STATION_LEVEL_GAIN)
		EventPerks.CULL_KIND:
			var kind := StringName(option)
			for card: TileCard in reach_cards():
				if IngredientKindRules.rule_kind(card) == kind:
					_destroy_card(card)
	pending_choices.remove_at(0)
	RunSaveManager.request_autosave()
	return true


## Deck cards UPGRADE_TWO can upgrade, board cards included (reach_cards).
func upgradable_cards() -> Array[TileCard]:
	var cards: Array[TileCard] = []
	for card: TileCard in reach_cards():
		if card.can_upgrade():
			cards.append(card)
	return cards


## Answers a pending UPGRADE_TWO: upgrades up to UPGRADE_PICKS of these deck cards.
func resolve_upgrades(cards: Array[TileCard]) -> bool:
	if pending_choice() != EventPerks.UPGRADE_TWO:
		return false
	var done := 0
	for card: TileCard in cards:
		if done >= EventPerks.UPGRADE_PICKS:
			break
		if card != null and card.can_upgrade() and reach_cards().has(card):
			_upgrade_card(card)
			done += 1
	pending_choices.remove_at(0)
	DeckManager.piles_changed.emit()
	RunSaveManager.request_autosave()
	return true


## Drops the oldest pending choice unanswered (nothing left to choose).
func skip_choice() -> void:
	if not pending_choices.is_empty():
		pending_choices.remove_at(0)

#endregion

#region Event perk effects

## Cards drawn each Turn on top of DeckManager.HOUR_DRAW (negative: fewer).
func extra_hour_draw() -> int:
	var extra := 0
	if has(EventPerks.BIG_HAND):
		extra += EventPerks.HAND_SIZE_STEP
	if has(EventPerks.SMALL_HAND):
		extra -= EventPerks.HAND_SIZE_STEP
	return extra


## Hand Discards a Day on top of DeckManager.HAND_DISCARDS_PER_DAY (negative: fewer).
func extra_discards() -> int:
	var extra := 0
	if has(EventPerks.SMALL_HAND):
		extra += EventPerks.HAND_SIZE_STEP
	if has(EventPerks.BIG_HAND):
		extra -= EventPerks.HAND_SIZE_STEP
	return extra


## True when cards left in the hand stay for the next Turn (HELD_HAND).
func keeps_hand() -> bool:
	return has(EventPerks.HELD_HAND)


## Most cards the hand may hold after a Turn's draw, or -1 for no limit.
func hand_limit() -> int:
	return EventPerks.HELD_HAND_LIMIT if keeps_hand() else -1


func extra_meal_choices() -> int:
	return EventPerks.EXTRA_MEAL_CHOICES if has(EventPerks.MEAL_CHOICE) else 0


func pack_discount() -> int:
	return EventPerks.PACK_PRICE_CUT if has(EventPerks.PACK_DISCOUNT) else 0


## Board rows (Stations, top first) that have an extra regular spot.
func extra_slot_rows() -> Array[int]:
	var rows: Array[int] = []
	if has(EventPerks.FRONT_SLOTS):
		rows.append_array(EventPerks.FRONT_ROWS)
	if has(EventPerks.BACK_SLOTS):
		rows.append_array(EventPerks.BACK_ROWS)
	return rows


## Uses one banked free Merchant reroll. False when none is left.
func use_merchant_reroll() -> bool:
	if merchant_rerolls <= 0:
		return false
	merchant_rerolls -= 1
	return true


## The Day ended short of its goal: SECOND_CHANCE gives one more Turn, once a run. True when it did.
func use_second_chance() -> bool:
	if second_chance_used or not has(EventPerks.SECOND_CHANCE):
		return false
	second_chance_used = true
	return true

#endregion

#region Run save

func run_state_key() -> String:
	return "perks"


func capture_run_state() -> Dictionary:
	return {
		"owned": owned_ids.duplicate(),
		"offer": offer_ids.duplicate(),
		"offers_rolled": _offers_rolled,
		"pending_choices": pending_choices.duplicate(),
		"merchant_rerolls": merchant_rerolls,
		"second_chance_used": second_chance_used,
	}


func apply_run_state(state: Dictionary) -> void:
	owned_ids.assign(state.get("owned", []))
	offer_ids.assign(state.get("offer", []))
	_offers_rolled = int(state.get("offers_rolled", 0))
	pending_choices.assign(state.get("pending_choices", []))
	merchant_rerolls = int(state.get("merchant_rerolls", 0))
	second_chance_used = bool(state.get("second_chance_used", false))
	perks_changed.emit()
	offer_changed.emit()
	board_slots_changed.emit()

#endregion
