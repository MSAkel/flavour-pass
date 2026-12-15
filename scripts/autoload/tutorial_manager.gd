extends Node

## Decides which tutorial hint shows next and remembers what the player has already seen.
##
## Progress lives in its own profile file, never in the run save, so losing or abandoning a run
## keeps it. A hint only counts as seen once the player dismisses it: quitting while one is on
## screen brings it back. Hints key off game state ("owns a condiment"), not off a moment in the
## run, so a missed hint returns the next time its state is true, in this run or a later one.

signal hint_shown(id: StringName)
signal hint_dismissed(id: StringName)
## Seen set or enabled flag changed. The tips archive and settings redraw from it.
signal progress_changed

const SAVE_FILE_NAME := "tutorial_progress.save"
const _StationManagerScript := preload("res://scripts/autoload/station_manager.gd")

## Tests point this at a scratch file so they never touch the player's progress.
## Empty: the active profile's file (ProfileManager). Tests set a scratch path.
var save_path := ""
var hints_enabled := true
## Headless runs and the playtest bot never show hints. Tests set this to run the queue anyway.
var force_active_for_tests := false

var _seen: Dictionary = {}
var _queue: Array[StringName] = []
var _active_id: StringName = &""
## Save key of the active hint. Differs from _active_id for per-chef hints.
var _active_seen_key: StringName = &""
var _active_action: Callable = Callable()
var _active_action_signal: StringName = &""
## The run's TutorialOverlay. Null outside a run scene.
var _overlay: Node = null
var _dragging := false
var _resolving := false
## Turns resolved since the game opened. Gates the later basics tips (TutorialHints.BASICS_LATER).
var _turns_resolved := 0
var _loaded := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# _process only pumps the queue, so it runs only while a hint waits (_update_processing).
	set_process(false)
	ensure_loaded()
	EventBus.card_drag_started.connect(func(_card: CardUI) -> void: _dragging = true)
	EventBus.card_drag_ended.connect(func(_card: CardUI, _outcome: int) -> void: _dragging = false)
	EventBus.technique_drag_started.connect(func(_slot: int) -> void: _dragging = true)
	EventBus.technique_drag_ended.connect(func() -> void: _dragging = false)
	EventBus.condiment_drag_started.connect(func(_slot: int) -> void: _dragging = true)
	EventBus.condiment_drag_ended.connect(func() -> void: _dragging = false)
	EventBus.turn_ended.connect(_on_turn_ended)
	EventBus.turn_started.connect(_on_turn_started)
	EventBus.card_played.connect(_on_card_played)
	EventBus.tile_card_selected.connect(func(_card: TileCard) -> void: _check_state_hints())
	# Catch-up checks when the state a hint reads changes (they used to run on a 0.5 s timer).
	EventBus.hand_card_added.connect(func(_card: CardUI) -> void: _check_state_hints())
	EventBus.round_changed.connect(func(_round: int) -> void: _check_state_hints())
	EventBus.station_state_changed.connect(func(_segment: int) -> void: _check_state_hints())
	EventBus.technique_roster_changed.connect(_check_state_hints)
	EventBus.event_changed.connect(_check_state_hints)
	EventBus.run_state_loaded.connect(_check_state_hints)
	EventBus.technique_added.connect(func(_slot: int) -> void: request(&"technique"))
	EventBus.condiment_belt_changed.connect(_on_condiment_belt_changed)
	EventBus.station_type_changed.connect(func(_segment: int, _type: String) -> void:
		# No Station type tip while the Station UI is hidden (StationManager.SHOW_STATION_UI).
		if StationManager.SHOW_STATION_UI:
			request(&"station_type")
	)
	EventBus.station_leveled_up.connect(func(_segment: int, _level: int) -> void: request(&"station_level"))
	EventBus.event_reveal_finished.connect(func() -> void: request(&"event_active"))
	EventBus.game_ended.connect(_clear_queue)
	UiManager.active_panel_changed.connect(_on_active_panel_changed)


## Runs only while a hint is queued and none is on screen; it waits here for the drag, the Turn
## resolve, the pause and the hint's screen to clear, since pause flips without a signal.
func _process(_delta: float) -> void:
	if _active_id != &"" or _queue.is_empty() or not _can_run():
		return
	if _dragging or _resolving or get_tree().paused:
		return
	var next := _pick_next()
	if next != &"":
		_show(next)


#region Public API

func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var data := AtomicSaveFile.read_var_dictionary(_save_path())
	hints_enabled = bool(data.get("hints_enabled", true))
	_seen.clear()
	var seen_ids: Variant = data.get("seen", [])
	if seen_ids is Array:
		for seen_id: Variant in seen_ids:
			_seen[StringName(String(seen_id))] = true


## Re-read progress from save_path. Tests use this to check what reached disk; ProfileManager calls
## it after a profile switch.
func reload() -> void:
	_loaded = false
	ensure_loaded()
	progress_changed.emit()


func _save_path() -> String:
	return save_path if not save_path.is_empty() else ProfileManager.path(SAVE_FILE_NAME)


func is_seen(id: StringName) -> bool:
	return _seen.has(id)


## True for per-chef hints once any chef's version was seen. The tips archive uses this.
func has_seen_any(id: StringName) -> bool:
	if _seen.has(id):
		return true
	var prefix := String(id) + ":"
	for seen_id: StringName in _seen:
		if String(seen_id).begins_with(prefix):
			return true
	return false


## Hints are on and this is a real, presented game (not headless, not the playtest bot).
func is_live() -> bool:
	if not hints_enabled:
		return false
	if force_active_for_tests:
		return true
	return DisplayServer.get_name() != "headless" and not PlaytestContext.skip_presentation


## Queue a hint, or a chain's first unseen step. No-op when seen, disabled, or already queued.
func request(id: StringName) -> void:
	if not hints_enabled:
		return
	if TutorialHints.CHAINS.has(id):
		id = _first_unseen_step(id)
		if id == &"":
			return
	if not TutorialHints.has(id) or _seen.has(_seen_key(id)):
		return
	if id == _active_id or id in _queue:
		return
	_queue.append(id)
	_update_processing()


func mark_seen(id: StringName) -> void:
	if _seen.has(id):
		return
	_seen[id] = true
	_save()
	progress_changed.emit()


func set_enabled(value: bool) -> void:
	ensure_loaded()
	if hints_enabled == value:
		return
	hints_enabled = value
	if not value:
		_clear_queue()
		if _overlay != null and _active_id != &"":
			_overlay.close_hint()
		_finish_active()
	_save()
	progress_changed.emit()
	if value:
		_check_run_start_hints()


## Every hint becomes unseen and hints turn back on.
func reset_all() -> void:
	ensure_loaded()
	_seen.clear()
	hints_enabled = true
	_save()
	progress_changed.emit()
	if _overlay != null:
		_check_run_start_hints()


## Welcome screen "Skip tutorial": the basics chain is done, contextual hints stay on.
func skip_basics() -> void:
	for step: StringName in TutorialHints.chain_steps(&"basics"):
		_seen[step] = true
	for later: StringName in TutorialHints.BASICS_LATER:
		_seen[later] = true
	_queue = _queue.filter(func(queued: StringName) -> bool: return TutorialHints.chain_of(queued) != &"basics")
	_update_processing()
	_save()
	progress_changed.emit()


## The overlay calls this when the player dismisses the active hint.
func dismiss_active() -> void:
	if _active_id == &"":
		return
	var finished_id := _active_id
	mark_seen(_active_seen_key)
	_finish_active()
	hint_dismissed.emit(finished_id)
	# Chains run back to back. Their next step jumps ahead of anything else queued.
	var chain_id := TutorialHints.chain_of(finished_id)
	if chain_id != &"" and hints_enabled:
		var next_step := _first_unseen_step(chain_id)
		if next_step != &"" and not next_step in _queue:
			_queue.push_front(next_step)
			_update_processing()


## The active hint's screen went away before it finished. It returns, unseen, when the screen is back.
func suspend_active() -> void:
	if _active_id == &"":
		return
	var suspended_id := _active_id
	_finish_active()
	_queue.push_front(suspended_id)
	_update_processing()


## Body text for a hint, with run-specific details filled in.
func get_body(id: StringName) -> String:
	var body := String(TutorialHints.get_def(id).get("body", ""))
	if id == TutorialHints.REROLL_HINT:
		return body % EconomyManager.get_free_rerolls_per_day()
	return body


## Step number (1-based) and step count for chain dots. (0, 0) outside a chain.
func get_chain_progress(id: StringName) -> Vector2i:
	var chain_id := TutorialHints.chain_of(id)
	if chain_id == &"":
		return Vector2i.ZERO
	var steps := TutorialHints.chain_steps(chain_id)
	return Vector2i(steps.find(id) + 1, steps.size())

#endregion


#region Overlay binding

func register_overlay(overlay: Node) -> void:
	_overlay = overlay
	_clear_queue()
	_finish_active()
	_dragging = false
	_resolving = false
	_check_run_start_hints()
	_update_processing()


func unregister_overlay(overlay: Node) -> void:
	if _overlay != overlay:
		return
	_overlay = null
	_clear_queue()
	_finish_active()
	_update_processing()

#endregion


#region Triggers

func _on_turn_ended() -> void:
	_resolving = true
	_turns_resolved += 1


func _on_turn_started() -> void:
	_resolving = false
	_check_state_hints()
	# One tip per resolved Turn, so they spread out.
	if _overlay != null and _turns_resolved >= 1:
		request(&"basics_score")
	if _overlay != null and _turns_resolved >= 2:
		request(&"basics_hour_end")


func _on_card_played(_card_ui: CardUI) -> void:
	_check_state_hints()


func _on_condiment_belt_changed() -> void:
	if _belt_has_condiment():
		request(&"condiments")
	# Bin It's count rides on the same signal.
	_check_state_hints()


func _on_active_panel_changed(panel: Control) -> void:
	if panel == null:
		return
	match String(panel.name):
		"CardSelectionUI":
			request(&"card_pick")
		"Merchant":
			request(&"merchant")
		"PerkPanel":
			request(&"station_perk")


## Hints for a run that just opened, fresh or continued.
func _check_run_start_hints() -> void:
	if _overlay == null:
		return
	request(&"basics")
	_check_state_hints()


## Catch-up: queue every unseen hint whose game state is already true.
## Covers continued runs and moments the player quit through.
func _check_state_hints() -> void:
	if _overlay == null or not hints_enabled:
		return
	var board := _board()
	if _hand_matches_board(board):
		request(&"overplay")
	if GameManager.current_round >= 2:
		request(&"event_preview")
	if _has_technique():
		request(&"technique")
	if _belt_has_condiment():
		request(&"condiments")
	# Bin It: once a board card could be binned, from the first Day the run has one.
	if CondimentManager.bin_it_count > 0 and board != null and not board.get_all_cells_with_cards().is_empty():
		request(&"bin_it")
	if board != null:
		for segment in board.get_segment_count():
			if StationManager.get_station_type(segment) != null:
				request(&"station_type")
			if StationManager.get_level(segment) > _StationManagerScript.START_LEVEL:
				request(&"station_level")
	if EventManager.active_event != -1:
		request(&"event_active")

#endregion


#region State checks

func _board() -> Board:
	# board_group is also on a child TileMapLayer. Skip anything that is not the map.
	for node in get_tree().get_nodes_in_group(CondimentManager.BOARD_GROUP):
		if node is Board and node.is_node_ready():
			return node as Board
	return null


func _hand_cards() -> Array[TileCard]:
	var cards: Array[TileCard] = []
	var hand := get_tree().get_first_node_in_group("run_hand")
	if hand == null:
		return cards
	for child in hand.get_children():
		if child is CardUI and (child as CardUI).card is TileCard:
			cards.append((child as CardUI).card as TileCard)
	return cards


func _hand_matches_board(board: Board) -> bool:
	if board == null:
		return false
	var seated_ids := {}
	for seated: TileCard in board.get_all_placed_tile_cards():
		seated_ids[seated.id] = true
	for card: TileCard in _hand_cards():
		if seated_ids.has(card.id):
			return true
	return false


func _has_technique() -> bool:
	for technique in TechniqueManager.slots:
		if technique != null:
			return true
	return false


func _belt_has_condiment() -> bool:
	for condiment in CondimentManager.belt:
		if condiment != null:
			return true
	return false

#endregion


#region Queue

func _can_run() -> bool:
	return _overlay != null and is_live()


## Highest priority hint whose screen is up. Ties keep request order.
func _pick_next() -> StringName:
	var best: StringName = &""
	var best_priority := -1
	for id: StringName in _queue:
		var def := TutorialHints.get_def(id)
		var priority := int(def.get("priority", 0))
		if priority <= best_priority:
			continue
		if not _overlay.is_context_ready(int(def.get("context", 0))):
			continue
		best = id
		best_priority = priority
	return best


func _show(id: StringName) -> void:
	_queue.erase(id)
	if _seen.has(_seen_key(id)) or not _is_still_relevant(id):
		_update_processing()
		return
	_active_id = id
	_update_processing()
	_active_seen_key = _seen_key(id)
	var def := TutorialHints.get_def(id)
	var action_signal: StringName = def.get("action_signal", &"")
	if action_signal != &"" and EventBus.has_signal(action_signal):
		_active_action_signal = action_signal
		_active_action = _on_active_action_done.unbind(_signal_arg_count(EventBus, action_signal))
		EventBus.connect(action_signal, _active_action)
	_overlay.show_hint(id)
	hint_shown.emit(id)


## A hint can wait a whole Day for its screen, and its state may be gone by then
## (Technique sold, Condiment used, Station lost its type). Stale hints are dropped unseen;
## _check_state_hints queues them again once their state is back.
func _is_still_relevant(id: StringName) -> bool:
	match id:
		&"event_active":
			return EventManager.active_event != -1
		&"station_type":
			return _any_segment(func(segment: int) -> bool: return StationManager.get_station_type(segment) != null)
		&"station_level":
			return _any_segment(func(segment: int) -> bool: return StationManager.get_level(segment) > _StationManagerScript.START_LEVEL)
		&"technique":
			return _has_technique()
		&"condiments":
			return _belt_has_condiment()
		&"overplay":
			return _hand_matches_board(_board())
	return true


func _any_segment(qualifies: Callable) -> bool:
	var board := _board()
	if board == null:
		return false
	for segment in board.get_segment_count():
		if qualifies.call(segment):
			return true
	return false


func _on_active_action_done() -> void:
	if _active_id == &"":
		return
	if _overlay != null:
		_overlay.close_hint()
	dismiss_active()


func _finish_active() -> void:
	if _active_action_signal != &"" and EventBus.is_connected(_active_action_signal, _active_action):
		EventBus.disconnect(_active_action_signal, _active_action)
	_active_action = Callable()
	_active_action_signal = &""
	_active_id = &""
	_active_seen_key = &""
	_update_processing()


func _clear_queue() -> void:
	_queue.clear()
	_update_processing()


## The queue pump runs exactly while there is work: a run overlay, a queued hint and none showing.
## Call after every change to _queue, _active_id or _overlay.
func _update_processing() -> void:
	set_process(_overlay != null and _active_id == &"" and not _queue.is_empty())


func _first_unseen_step(chain_id: StringName) -> StringName:
	for step: StringName in TutorialHints.chain_steps(chain_id):
		if not _seen.has(step):
			return step
	return &""


## Save key for a hint. Old saves also hold per-chef keys (chef_speciality:<chef>) from a removed hint.
func _seen_key(id: StringName) -> StringName:
	return id


static func _signal_arg_count(target: Object, signal_name: StringName) -> int:
	for info: Dictionary in target.get_signal_list():
		if info["name"] == signal_name:
			return (info["args"] as Array).size()
	return 0


func _save() -> void:
	var seen_ids: Array[String] = []
	for id: StringName in _seen:
		seen_ids.append(String(id))
	seen_ids.sort()
	AtomicSaveFile.write_var(_save_path(), {
		"hints_enabled": hints_enabled,
		"seen": seen_ids,
	})

#endregion
