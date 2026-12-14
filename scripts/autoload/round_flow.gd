extends RunStateOwner

## Owns the ordered round-transition sequence so no single screen decides what comes next.
## Fresh Board Each Day (Dec 13): the Day's last cook (or the goal met early) -> Night overlay and
## Night screen -> reward screen (summary) -> merchant -> day intro ("Day N", "Prep") -> event reveal
## -> Prep -> Service overlay -> Turn 1. Prep runs in stages (PrepStage): the Meal offer overlay, then
## the owned Meals not on the board come to the hand to be placed, then PREP_DRAW cards are drawn and
## up to PREP_PLAYS placed (no cook).
## A new run starts at the day intro (begin_first_day).
## There is no end-of-Day card pick any more (user, Nov 23): new cards come only from the Merchant
## and packs. CARD_PICK stays in Step so the code that reads it keeps compiling; nothing enters it,
## and a save sitting on it resumes at the Merchant. CARD_PICK_ENABLED brings the step back.
const CARD_PICK_ENABLED := false  # Kept on purpose (user, Dec 8); revisit in a future cleanup.

enum Step {
	## Normal play. No transition is running.
	IDLE,
	SUMMARY,
	CARD_PICK,
	MERCHANT,
	EVENT_REVEAL,
	VICTORY,
	DAY_INTRO,
	## Before Turn 1. Cards can be played (no cook); is_transitioning() is false.
	PREP,
	## The Night screen, after the Day's last cook and before the reward screen.
	NIGHT,
	## The Service overlay between Prep and Turn 1.
	SERVICE_INTRO,
	## The reward screen's perk pick after an event Day (PerkManager), before the Merchant.
	PERK_PICK,
}

## Prep's stages, in order.
enum PrepStage {
	## The Meal offer overlay (MealOfferOverlay): pick 1 of the offered Meals, reroll or skip.
	OFFER,
	## The hand holds the owned Meals not on the board. Placing them uses no play. Ends when the
	## hand is empty or the player is done (notify_prep_meals_done).
	MEALS,
	## The hand holds PREP_DRAW deck cards, up to PREP_PLAYS placed. Start Service ends Prep.
	CARDS,
}

## Force-completes the reveal step when the banner never reports back, so a missing or
## freed banner node cannot strand the run mid-transition. The overlay waits for a click,
## so this is only a failsafe, not a read timer.
const EVENT_REVEAL_TIMEOUT := 120.0
## Same failsafe for the day intro, which plays by itself in well under this.
const DAY_INTRO_TIMEOUT := 6.0
## Same failsafe for the Service and Night overlays.
const PHASE_INTRO_TIMEOUT := 6.0
## Same failsafe for the Night's board-clear animation, which runs well under a second.
const BOARD_CLEAR_TIMEOUT := 4.0
## Overlay titles. Player-facing text.
const PREP_TITLE := "Prep"
const SERVICE_TITLE := "Service"
const SERVICE_COMPLETE_TITLE := "Service Complete"
const NIGHT_TITLE := "Night"

var _step: Step = Step.IDLE
var _prep_stage: PrepStage = PrepStage.CARDS
## Armed when a round advance lands on an event round. RoundFlow owns this, not EventManager.
var _event_reveal_armed := false
## The victory branch advances the round after the merchant instead of at the summary.
var _advance_round_after_merchant := false
## Event that governed the round being left. The reward card pick still belongs to that
## round, so an event starting on the next round must not change it.
var _outgoing_event := -1
## Round that owns a transition card pick. Set when entering CARD_PICK.
var _transition_card_pick_round := 1
## Identity check so a stale timeout cannot complete a newer reveal.
var _reveal_timeout_token: SceneTreeTimer = null
## The Night leads to the victory screen (the run's last Day) instead of the reward screen.
var _night_leads_to_victory := false
## True while the Night's overlays play (Service Complete, then Night), before the Night screen opens.
var _night_intro_playing := false
## The Night's overlays still to play after the current one.
var _night_intro_titles: Array[String] = []
## True while the board-clear animation plays after the Night. The next step is already set.
var _awaiting_board_clear := false
## The board cards in that animation, freed by the failsafe if the animation never reports back.
var _clearing_cards: Array[CardIconUI] = []


func _ready() -> void:
	EventBus.merchant_closed.connect(_on_merchant_closed)
	EventBus.event_reveal_finished.connect(_on_event_reveal_finished)
	EventBus.day_intro_finished.connect(_on_day_intro_finished)
	EventBus.phase_intro_finished.connect(_on_phase_intro_finished)
	EventBus.board_clear_finished.connect(_on_board_clear_finished)


## True between Days: no Turn is being played and nothing can be played from the hand.
## Prep is not a transition: its hand can be played (DeckManager.PREP_PLAYS), with no cook.
func is_transitioning() -> bool:
	return _step != Step.IDLE and _step != Step.PREP


func is_in_prep() -> bool:
	return _step == Step.PREP


func get_prep_stage() -> PrepStage:
	return _prep_stage


## True in Prep while the hand holds the owned Meals to place.
func is_placing_meals() -> bool:
	return _step == Step.PREP and _prep_stage == PrepStage.MEALS


## True in Prep while the Meal offer is open.
func is_choosing_meal() -> bool:
	return _step == Step.PREP and _prep_stage == PrepStage.OFFER


func is_in_night() -> bool:
	return _step == Step.NIGHT


## True while an event reveal is queued but has not played yet.
func has_armed_event_reveal() -> bool:
	return _event_reveal_armed


## True between the round advancing and the day intro. The HUD keeps showing the old day.
func is_day_reveal_pending() -> bool:
	return (_step == Step.CARD_PICK or _step == Step.MERCHANT) and not _advance_round_after_merchant


func is_transition_card_pick() -> bool:
	return _step == Step.CARD_PICK


func get_transition_card_pick_round() -> int:
	return _transition_card_pick_round


func get_step() -> Step:
	return _step


#region Entry points

## A fresh run: parks the flow at the day intro so the hand stays down until Day 1's Prep.
## main.gd calls play_first_day_intro once the scene's entrance has played.
func prepare_first_day() -> void:
	_abort_transition()
	_step = Step.DAY_INTRO


## Plays Day 1's intro (Day 1 + Prep), then Prep. Headless runs go straight to Prep.
func play_first_day_intro() -> void:
	if _step != Step.DAY_INTRO:
		return
	_arm_event_reveal()
	_start_day_intro()


## Starts the transition for a completed round that still has rounds left to play.
func begin_round_transition() -> void:
	_advance_round_after_merchant = false
	_night_leads_to_victory = false
	_outgoing_event = EventManager.active_event
	_enter_night(true)


## Starts the transition for the run's final event round.
## The Night, then the victory screen; the merchant runs before the next round begins.
func begin_victory_transition() -> void:
	_advance_round_after_merchant = true
	_night_leads_to_victory = true
	_outgoing_event = EventManager.active_event
	_enter_night(true)

#endregion

#region Step completion callbacks

## The Night screen was confirmed. The board resets (NightManager.clear_board) at once, then the
## board-clear animation plays and the reward screen (or victory) opens. A save during the
## animation already sits on the next step.
func notify_night_confirmed() -> void:
	if _step != Step.NIGHT or _night_intro_playing:
		return
	var board := _find_board()
	var flying := NightManager.clear_board(board)
	var kept := NightManager.kept_card_uis(board)
	EventBus.night_ended.emit()
	var next := Step.VICTORY if _night_leads_to_victory else Step.SUMMARY
	if PlaytestContext.skip_presentation or (flying.is_empty() and kept.is_empty()):
		_enter_step(next)
		return
	_step = next
	_awaiting_board_clear = true
	_clearing_cards = flying
	RunSaveManager.request_autosave()
	EventBus.board_clear_requested.emit(flying, kept)
	_start_board_clear_timeout()


## The Meal offer was picked from or skipped: the owned Meals not on the board come to the hand.
func notify_meal_offer_done() -> void:
	if not is_choosing_meal():
		return
	_begin_prep_meals()
	RunSaveManager.request_autosave()


## The Meals are placed (or the player is done with them): Meals left in the hand go back to the
## owned list and Prep's cards are drawn.
func notify_prep_meals_done() -> void:
	if not is_placing_meals():
		return
	_prep_stage = PrepStage.CARDS
	DeckManager.begin_prep()
	EventBus.prep_stage_changed.emit()
	RunSaveManager.request_autosave()


## Prep's plays are used up: the rest of the prep hand goes to the discard pile. Prep stays open
## (Meals and Station types can still be set) until notify_prep_finished.
func notify_prep_cards_done() -> void:
	if _step != Step.PREP or _prep_stage != PrepStage.CARDS:
		return
	_put_prep_hand_away()


## Start Service: Prep ends, the Service overlay plays, then Turn 1. Only once Prep's cards are out.
func notify_prep_finished() -> void:
	if _step != Step.PREP or _prep_stage != PrepStage.CARDS:
		return
	_put_prep_hand_away()
	EventBus.prep_ended.emit()
	if PlaytestContext.skip_presentation:
		_finish_transition()
		return
	_enter_step(Step.SERVICE_INTRO)

func notify_summary_confirmed() -> void:
	if _step != Step.SUMMARY:
		return

	# The round bonus has to land before the merchant so the player can spend it there.
	var finished_day := GameManager.current_round
	GameManager.advance_round()
	_arm_event_reveal()
	if PerkManager.offers_after_day(finished_day):
		PerkManager.roll_offer()
		_enter_step(Step.PERK_PICK)
		return
	_enter_step(Step.CARD_PICK if CARD_PICK_ENABLED else Step.MERCHANT)


## The reward screen's perk was picked (or skipped): on to the Merchant.
func notify_perk_picked() -> void:
	if _step != Step.PERK_PICK:
		return
	_enter_step(Step.CARD_PICK if CARD_PICK_ENABLED else Step.MERCHANT)


func notify_victory_continue() -> void:
	if _step != Step.VICTORY:
		return

	_enter_step(Step.CARD_PICK if CARD_PICK_ENABLED else Step.MERCHANT)


func notify_card_picked() -> void:
	# Turn-loop card picks happen outside a transition and must not drive the flow.
	if _step != Step.CARD_PICK:
		return

	_enter_step(Step.MERCHANT)


func _on_merchant_closed() -> void:
	if _step != Step.MERCHANT:
		return

	if _advance_round_after_merchant:
		_advance_round_after_merchant = false
		GameManager.advance_round()
		_arm_event_reveal()

	# The new Day starts here: the end-of-Day card pick and the merchant are behind us.
	EconomyManager.reset_rerolls()

	_start_day_intro()


func _start_day_intro() -> void:
	if PlaytestContext.skip_presentation:
		_step = Step.DAY_INTRO
		EventBus.day_intro_landed.emit(GameManager.current_round)
		_continue_after_day_intro()
		return

	_enter_step(Step.DAY_INTRO)


func _on_day_intro_finished() -> void:
	if _step != Step.DAY_INTRO:
		return

	_reveal_timeout_token = null
	_continue_after_day_intro()


func _continue_after_day_intro() -> void:
	if _event_reveal_armed:
		_event_reveal_armed = false
		# Reveal before the turn starts so the banner leads into the effects it describes.
		if EventManager.play_reveal():
			_enter_step(Step.EVENT_REVEAL)
			return

	_begin_prep()


func _on_event_reveal_finished() -> void:
	if _step != Step.EVENT_REVEAL:
		return

	_begin_prep()


func _on_board_clear_finished() -> void:
	if not _awaiting_board_clear:
		return
	_awaiting_board_clear = false
	_clearing_cards.clear()
	_enter_step(_step)


func _start_board_clear_timeout() -> void:
	var timer := get_tree().create_timer(BOARD_CLEAR_TIMEOUT, false)
	_reveal_timeout_token = timer
	await timer.timeout
	if _reveal_timeout_token != timer or not _awaiting_board_clear:
		return
	push_warning("RoundFlow: board clear never reported back, continuing.")
	for card_ui: CardIconUI in _clearing_cards:
		if is_instance_valid(card_ui):
			card_ui.queue_free()
	_on_board_clear_finished()


## The board StationManager is bound to (the playtest board isn't in board_group), else the run's.
func _find_board() -> Board:
	var bound := StationManager.get_board()
	if bound != null and is_instance_valid(bound):
		return bound
	return get_tree().get_first_node_in_group("board_group") as Board


func _on_phase_intro_finished() -> void:
	_reveal_timeout_token = null
	match _step:
		Step.SERVICE_INTRO:
			_finish_transition()
		Step.NIGHT:
			if _night_intro_playing:
				if not _night_intro_titles.is_empty():
					_play_next_night_intro()
					return
				_night_intro_playing = false
				UiManager.show_night_panel.emit()
				RunSaveManager.request_autosave()

#endregion

#region Step machine

func _enter_step(step: Step) -> void:
	_step = step

	match step:
		Step.SUMMARY:
			UiManager.show_round_complete_panel.emit()
		Step.VICTORY:
			EventBus.event_banner_hidden.emit()
			EventBus.all_events_completed.emit()
		Step.CARD_PICK:
			# Summary already advanced the round. Victory keeps the completed round number.
			if _advance_round_after_merchant:
				_transition_card_pick_round = GameManager.current_round
			else:
				_transition_card_pick_round = maxi(1, GameManager.current_round - 1)
			UiManager.show_cards_choice_panel.emit()
		Step.MERCHANT:
			UiManager.show_merchant_panel.emit()
		Step.PERK_PICK:
			UiManager.show_perk_panel.emit()
		Step.EVENT_REVEAL:
			_start_reveal_timeout()
		Step.DAY_INTRO:
			EventBus.day_intro_requested.emit(GameManager.current_round)
			_start_day_intro_timeout()
		Step.PREP:
			EventBus.prep_started.emit()
			UiManager.show_prep_panel.emit()
			if _prep_stage == PrepStage.OFFER:
				UiManager.show_meal_offer.emit()
		Step.SERVICE_INTRO:
			EventBus.phase_intro_requested.emit(SERVICE_TITLE)
			_start_phase_intro_timeout(Step.SERVICE_INTRO)

	RunSaveManager.request_autosave()


## Opens the Night: its overlays first (with_intro: Service Complete, then Night), then the Night screen.
func _enter_night(with_intro: bool) -> void:
	_step = Step.NIGHT
	NightManager.on_night_started(_find_board())
	EventBus.night_started.emit()
	if with_intro and not PlaytestContext.skip_presentation:
		_night_intro_playing = true
		_night_intro_titles = [SERVICE_COMPLETE_TITLE, NIGHT_TITLE]
		_play_next_night_intro()
	else:
		_night_intro_playing = false
		_night_intro_titles.clear()
		UiManager.show_night_panel.emit()
	RunSaveManager.request_autosave()


## The new Day's Prep: every pile reshuffles and Prep opens on the Meal offer, or
## straight on the Meals when there is nothing to offer.
func _play_next_night_intro() -> void:
	EventBus.phase_intro_requested.emit(_night_intro_titles.pop_front())
	_start_phase_intro_timeout(Step.NIGHT)


func _begin_prep() -> void:
	_reveal_timeout_token = null
	# Every pile shuffles back together as the new Day opens.
	DeckManager.start_day()
	DeckManager.apply_day_reshuffle()
	NightManager.hide_badges(_find_board())
	_step = Step.PREP
	MealManager.on_prep_started()
	_prep_stage = PrepStage.OFFER
	if not MealManager.can_pick():
		_begin_prep_meals()
	_enter_step(Step.PREP)


## Deals the owned Meals not on the board into the hand. With none, Prep's cards come at once.
func _begin_prep_meals() -> void:
	_prep_stage = PrepStage.MEALS
	if DeckManager.deal_meals(MealManager.unplaced_ids()) == 0:
		_prep_stage = PrepStage.CARDS
		DeckManager.begin_prep()
	EventBus.prep_stage_changed.emit()


func _put_prep_hand_away() -> void:
	if DeckManager.hand.is_empty():
		return
	DeckManager.end_hour()
	EventBus.prep_hand_put_away.emit()


## The single place a transition ends and play resumes.
func _finish_transition() -> void:
	_reveal_timeout_token = null
	_step = Step.IDLE
	_event_reveal_armed = false
	_advance_round_after_merchant = false
	_outgoing_event = -1

	# Before the technique hooks, so Shift Shuffle's locked seats are in place for them.
	EventManager.on_day_started()
	TechniqueManager.on_day_started()
	StationManager.on_day_started()
	GameManager.chef.on_day_started()
	# Prep already reshuffled the piles (DeckManager.start_day) and drew its own hand.
	DeckManager.begin_service()
	EventBus.turn_started.emit()
	RunSaveManager.request_autosave()


func _arm_event_reveal() -> void:
	_event_reveal_armed = EventManager.active_event != -1


func _start_reveal_timeout() -> void:
	var timer := get_tree().create_timer(EVENT_REVEAL_TIMEOUT)
	_reveal_timeout_token = timer
	await timer.timeout

	if _reveal_timeout_token == timer and _step == Step.EVENT_REVEAL:
		push_warning("RoundFlow: event reveal never reported back, continuing the round.")
		_finish_transition()


func _start_phase_intro_timeout(step: Step) -> void:
	var timer := get_tree().create_timer(PHASE_INTRO_TIMEOUT, false)
	_reveal_timeout_token = timer
	await timer.timeout

	if _reveal_timeout_token == timer and _step == step:
		push_warning("RoundFlow: phase overlay never reported back, continuing.")
		_on_phase_intro_finished()


func _start_day_intro_timeout() -> void:
	var timer := get_tree().create_timer(DAY_INTRO_TIMEOUT, false)
	_reveal_timeout_token = timer
	await timer.timeout

	if _reveal_timeout_token == timer and _step == Step.DAY_INTRO:
		push_warning("RoundFlow: day intro never reported back, continuing the round.")
		EventBus.day_intro_landed.emit(GameManager.current_round)
		_on_day_intro_finished()

#endregion

#region Run save / load

func reset_for_new_run() -> void:
	_abort_transition()


## Drops any in-flight round transition so sandbox tools can teleport the run.
func debug_abort_transition() -> void:
	_abort_transition()


## Sandbox round jumps: open the jumped-to Day's Prep straight away (no intro, no event reveal).
func debug_begin_prep() -> void:
	_abort_transition()
	# A jump mid-Turn still holds a hand: it goes to the discard pile, which the reshuffle takes back.
	if not DeckManager.hand.is_empty():
		DeckManager.end_hour()
	_begin_prep()


func _abort_transition() -> void:
	_reveal_timeout_token = null
	_step = Step.IDLE
	_event_reveal_armed = false
	_advance_round_after_merchant = false
	_outgoing_event = -1
	_transition_card_pick_round = 1
	_night_leads_to_victory = false
	_night_intro_playing = false
	_night_intro_titles.clear()
	_awaiting_board_clear = false
	_clearing_cards.clear()


func run_state_key() -> String:
	return "round_flow"


func capture_run_state() -> Dictionary:
	return {
		"step": _step,
		"event_reveal_armed": _event_reveal_armed,
		"advance_round_after_merchant": _advance_round_after_merchant,
		"outgoing_event": _outgoing_event,
		"transition_card_pick_round": _transition_card_pick_round,
		"night_leads_to_victory": _night_leads_to_victory,
		"prep_stage": _prep_stage,
	}


func apply_run_state(state: Dictionary) -> void:
	_reveal_timeout_token = null
	_step = int(state.get("step", Step.IDLE)) as Step
	_event_reveal_armed = bool(state.get("event_reveal_armed", false))
	_advance_round_after_merchant = bool(state.get("advance_round_after_merchant", false))
	_outgoing_event = int(state.get("outgoing_event", -1))
	_transition_card_pick_round = int(state.get("transition_card_pick_round", GameManager.current_round))
	_night_leads_to_victory = bool(state.get("night_leads_to_victory", false))
	_prep_stage = int(state.get("prep_stage", PrepStage.CARDS)) as PrepStage
	_night_intro_playing = false
	_night_intro_titles.clear()


## Re-shows the panel the saved run was sitting on so a mid-transition save resumes in place.
func restore_after_load() -> void:
	if _step == Step.IDLE:
		return

	# A reveal cannot resume mid-animation. The event is already active and its banner
	# was restored docked, so the only thing left owed is the Day's Prep.
	if _step == Step.EVENT_REVEAL:
		_begin_prep()
		return

	# The HUD restored on the new day, so only what follows the intro is left.
	if _step == Step.DAY_INTRO:
		_continue_after_day_intro()
		return

	# Mid-Prep: the prep hand and board came back with the save. Prep opens again as it was.
	if _step == Step.PREP:
		_enter_step(Step.PREP)
		return

	# The Service overlay can't resume either: Turn 1 starts.
	if _step == Step.SERVICE_INTRO:
		_finish_transition()
		return

	if _step == Step.NIGHT:
		_enter_night(false)
		return

	if _step == Step.CARD_PICK and not CARD_PICK_ENABLED:
		_step = Step.MERCHANT

	_enter_step(_step)

#endregion
