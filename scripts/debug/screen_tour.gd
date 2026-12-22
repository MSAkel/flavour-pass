extends Node

## Screenshot tour for screen size and text size checks. Opens the screens a player reads (menus, a
## Day with a full hand and board, tooltips, Merchant, packs, deck viewer, Station picks, Day summary,
## pause and settings, game over, Collection) and saves one PNG each.
##
## Run it windowed, with user:// redirected so no real save is touched:
##   APPDATA=<scratch dir> godot --path . --resolution 1280x800 res://scenes/debug/screen_tour.tscn -- --out=<dir>
## Flags: --out=<dir> (default user://screen_tour), --text-scale=1.25, --only=<name,name>.
## 11b_day_live switches Text size on the open Day screen (needs the setting).

const CHEF_ID := "sous_chef"
const SEED := "SCREENTOUR"
const WINDOW_SIZE := Vector2i(1280, 800)

var _out_dir := "user://screen_tour"
var _only: PackedStringArray = []
var _text_scale := 1.0
var _shots: Array[String] = []


func _ready() -> void:
	# The tour changes scenes, which would free this node. Run from a copy on the root instead.
	if not has_meta("driver"):
		var driver: Node = (get_script() as GDScript).new()
		driver.set_meta("driver", true)
		get_tree().root.add_child.call_deferred(driver)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--only="):
			_only = arg.trim_prefix("--only=").split(",", false)
		elif arg.begins_with("--text-scale="):
			_text_scale = arg.trim_prefix("--text-scale=").to_float()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	TutorialManager.hints_enabled = false
	GameSettings.ensure_loaded()
	GameSettings.set_display_mode(GameSettings.DISPLAY_MODE_WINDOWED)
	GameSettings.set_resolution(WINDOW_SIZE)
	DisplayServer.window_set_size(WINDOW_SIZE)
	_apply_text_scale()
	await _wait(0.5)
	await _tour()
	print("[screen_tour] saved %d shots to %s" % [_shots.size(), ProjectSettings.globalize_path(_out_dir)])
	RunSaveManager.delete_save()
	get_tree().quit()


func _apply_text_scale() -> void:
	# Looked up by name, so the tour also runs on builds from before the setting existed.
	var settings_script: GDScript = load("res://scripts/resources/game_settings.gd")
	var names: Array[String] = []
	for method: Dictionary in settings_script.get_script_method_list():
		names.append(String(method["name"]))
	if names.has("set_text_scale"):
		settings_script.call("set_text_scale", _text_scale)
	elif not is_equal_approx(_text_scale, 1.0):
		push_warning("[screen_tour] this build has no Text size setting")


func _tour() -> void:
	# Menus.
	var menu := await _open_scene(ScenePaths.MAIN_MENU)
	await _shot("01_main_menu")
	if _wants("02_settings"):
		menu.call("_on_options_pressed")
		await _shot("02_settings")
		menu.call("_on_settings_closed")
	if _wants("03_profiles"):
		menu.call("_on_profile_button_pressed")
		await _shot("03_profiles")
		menu.call("_on_profile_panel_closed")
	if _wants("04_tips"):
		menu.call("_on_tips_button_pressed")
		await _shot("04_tips")
		menu.call("_on_tips_closed")

	if _wants_any(["05_chef_select", "06_chef_select_seeded"]):
		var chef_select := await _open_scene(ScenePaths.CHEF_SELECTION)
		await _shot("05_chef_select")
		var seeded := _find_first(chef_select, "SeededRunPanel") as SeededRunPanel
		if seeded != null:
			seeded.seeded_run_toggle.button_pressed = true
			seeded.seed_input.text = "ABC123"
			await _shot("06_chef_select_seeded")

	if _wants_any(["07_collection_menu", "08_collection_cards", "09_collection_chefs"]):
		var collection := await _open_scene(ScenePaths.COLLECTION)
		await _shot("07_collection_menu")
		# Pages: 0 Cards, 3 Chefs.
		for entry: Array in [[0, "08_collection_cards"], [3, "09_collection_chefs"]]:
			if not _wants(entry[1]):
				continue
			collection.call("_show_page", int(entry[0]))
			await _wait(0.3)
			var grid := collection.get("list_grid") as GridContainer
			if grid != null and grid.get_child_count() > 0:
				collection.call("_on_tile_chosen", grid.get_child(mini(2, grid.get_child_count() - 1)))
			await _shot(String(entry[1]))

	if _wants("10_stats"):
		await _open_scene(ScenePaths.STATS)
		await _shot("10_stats")

	await _run_screens()


func _run_screens() -> void:
	RunSaveManager.delete_save()
	GameManager.selected_chef = ChefRegistry.get_chef_by_id(CHEF_ID)
	RunRng.begin_new_run(SEED)
	await _open_scene(ScenePaths.MAIN)
	await _wait(2.5)
	_hide_debug_overlay()
	var hand := get_tree().get_first_node_in_group("run_hand") as Hand
	await _wait_until(func() -> bool: return hand != null and not hand.is_hand_hidden())
	await _shot("10b_prep")
	# Start Service, then show the Day with Turn 1's hand.
	# Close Day 1's Meal offer (Skip), so Start Service can be pressed.
	if RoundFlow.is_choosing_meal():
		MealManager.skip_offer()
		RoundFlow.notify_meal_offer_done()
		var offer := _find_first(get_tree().root, "MealOfferOverlay") as Control
		if offer != null:
			offer.hide()
	await _wait_until(func() -> bool: return hand.can_end_hour())
	if _wants("10c_station_picker"):
		# Another row holds a type, so the list shows one that can't be picked.
		StationManager.set_station_type(2, StationManager.get_station_types()[2].id)
		var run_board := get_tree().get_first_node_in_group("board_group") as Board
		run_board.request_station_picker_at(run_board.get_meal_slot_coords(1)[0])
		await _shot("10c_station_picker")
		var picker := StationPicker.find_open(get_tree())
		if picker != null:
			picker.close()
		StationManager.set_station_type(2, "")
	# Row 0 gets a type, so the Day's shots show a typed Station.
	StationManager.set_station_type(0, StationManager.get_station_types()[0].id)
	hand.end_hour()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.IDLE and not hand.is_hand_hidden())
	await _fill_board()
	await _wait(1.0)
	await _shot("11_day")
	if _wants("11b_day_live"):
		# Switches Text size on the open screen: the shot should match a run started at that size.
		var settings_script: GDScript = load("res://scripts/resources/game_settings.gd")
		var live_scale := 1.25 if is_equal_approx(_text_scale, 1.0) else 1.0
		settings_script.call("set_text_scale", live_scale)
		await _shot("11b_day_live")
		settings_script.call("set_text_scale", _text_scale)

	if _wants("12_tooltip_card"):
		var cards := _hand_cards(hand)
		if not cards.is_empty():
			var card: CardUI = cards[mini(2, cards.size() - 1)]
			card.call("_show_keyword_tooltips")
			if card.card is MealCard:
				EventBus.meal_rules_hovered.emit(card.card as MealCard, null, card)
			await _shot("12_tooltip_card")
			card.call("_hide_keyword_tooltips")
			EventBus.meal_rules_hovered.emit(null, null, card)

	if _wants("13_tooltip_board"):
		var board := get_tree().get_first_node_in_group("board_group") as Board
		var cell := _first_filled_cell(board)
		if cell != null:
			board.tile_panel.set_cell(cell, board.get_tile_screen_rect(cell.coordinates))
			board.tile_panel.show()
			await _shot("13_tooltip_board")
			board.tile_panel.hide()

	if _wants("13b_station_menu"):
		var badge := _find_first(get_tree().root, "StationBadge") as StationBadge
		if badge != null:
			badge.show_tooltip()
			await _shot("13b_station_menu")
			badge.hide_tooltip()

	if _wants("13c_no_station_tooltip"):
		for node: Node in get_tree().root.find_children("*", "StationBadge", true, false):
			var untyped_badge := node as StationBadge
			if untyped_badge != null and StationManager.get_station_type(untyped_badge.segment_index) == null:
				untyped_badge.show_tooltip()
				await _shot("13c_no_station_tooltip")
				untyped_badge.hide_tooltip()
				break

	if _wants("14_deck_viewer"):
		var viewer := get_tree().get_first_node_in_group("deck_viewer") as DeckViewer
		if viewer != null:
			viewer.open_view()
			await _shot("14_deck_viewer")
			viewer.close()

	if _wants("16_pause"):
		var pause := _find_by_script_name(get_tree().root, "pause_menu.gd")
		if pause != null:
			pause.call("_open_pause_menu")
			await _shot("16_pause")
			pause.call("_on_settings_pressed")
			await _shot("17_pause_settings")
			pause.call("_on_settings_closed")
			pause.call("_close_pause_menu")
			await _wait(0.3)

	GameManager.debug_meet_round_goal_and_complete()
	await _wait_until(func() -> bool: return RoundFlow.is_in_night())
	await _wait(2.0)
	var night_board := get_tree().get_first_node_in_group("board_group") as Board
	var occupied := night_board.get_all_cells_with_cards() if night_board != null else []
	if not occupied.is_empty():
		NightManager.toggle_lock(night_board, (occupied[0] as BoardCell).coordinates)
	await _shot("17b_night")
	if _wants("17a_level_pick"):
		# A type reaching level 3 opens its perk pick over the Night.
		var type_id := StationManager.get_station_type_id(0)
		StationManager.add_free_level(type_id, maxi(0, StationManager.CHOICE_LEVEL - StationManager.get_type_level(type_id)))
		await _shot("17a_level_pick")
		if StationManager.has_pending_choice():
			var picker := _find_first(get_tree().root, "StationPerkPick") as Control
			if picker != null:
				picker.hide()
			StationManager.resolve_choice(0)
	var night :=get_tree().get_first_node_in_group("run_night_panel") as Control
	if night != null:
		(night.get_node("%ConfirmButton") as Button).pressed.emit()
	await _shot("17c_board_clear", 0.18)
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.SUMMARY)
	await _shot("18_day_summary", 2.0)
	if _wants("18b_perk"):
		# The summary opens with a delay: let it, so it doesn't cover the perk panel.
		await get_tree().create_timer(2.0).timeout
		PerkManager.roll_offer()
		UiManager.show_perk_panel.emit()
		await _shot("18b_perk")
		var perk_panel := get_tree().get_first_node_in_group("run_perk_panel") as Control
		var perk_options := perk_panel.get_node_or_null("%Options") if perk_panel != null else null
		if perk_options != null and perk_options.get_child_count() > 0:
			# The pointer over the first card: its hover highlight and grow.
			_move_pointer((perk_options.get_child(0) as Control).get_global_rect().get_center())
			await _shot("18b_perk_hover", 0.4)
			_move_pointer(Vector2.ZERO)
		if perk_panel != null:
			perk_panel.hide()
		PerkManager.offer_ids.clear()
	if _wants("18c_perk_choice"):
		# A kept event perk's choice (Menu Cut: an Ingredient kind).
		PerkManager.pending_choices.assign([EventPerks.CULL_KIND])
		UiManager.show_perk_panel.emit()
		await _shot("18c_perk_choice")
		var choice_panel := get_tree().get_first_node_in_group("run_perk_panel") as Control
		if choice_panel != null:
			choice_panel.hide()
		PerkManager.pending_choices.clear()
	if _wants("18d_extra_spots"):
		# Front and Back Counter: every Station gains a regular spot on its left.
		var owned_before := PerkManager.owned_ids.duplicate()
		PerkManager.owned_ids.append_array([EventPerks.FRONT_SLOTS, EventPerks.BACK_SLOTS])
		PerkManager.board_slots_changed.emit()
		await _shot("18d_extra_spots")
		PerkManager.owned_ids.assign(owned_before)
		PerkManager.board_slots_changed.emit()
	RoundFlow.notify_summary_confirmed()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.MERCHANT)
	EconomyManager.add(40)
	await _shot("19_merchant", 1.5)

	var merchant := get_tree().get_first_node_in_group("run_merchant")
	if _wants("20_merchant_tooltip") and merchant != null:
		var stock_card := _first_visible_card(merchant)
		if stock_card != null:
			stock_card.grab_focus()
			stock_card.call("_on_focus_entered")
			await _shot("20_merchant_tooltip")
			stock_card.call("_on_focus_exited")

	if _wants("21_pack_opening") and merchant != null:
		var contents: Array[Card] = []
		var pool := CardCatalog.get_draw_pool()
		for i in 3:
			contents.append(pool[(i * 7) % pool.size()])
		var pack := merchant.get("_pack_opening") as PackOpening
		pack.present(MerchantPacks.Kind.INGREDIENTS, contents)
		await _shot("21_pack_opening", 1.5)
		pack.close()
		await _wait(0.3)

	if _wants("22_game_over"):
		EventBus.game_ended.emit()
		await _shot("22_game_over", 1.5)


func _fill_board() -> void:
	var board := get_tree().get_first_node_in_group("board_group") as Board
	if board == null:
		return
	var pool := DeckManager.draw_pile.duplicate()
	var placed := 0
	for card: TileCard in pool:
		if placed >= 10:
			break
		for cell: BoardCell in board.get_cells_in_trigger_order():
			if cell.active_tile_card == null and card.can_play_on(cell):
				card.play_on(cell, false)
				placed += 1
				await _wait(0.05)
				break


func _first_filled_cell(board: Board) -> BoardCell:
	if board == null:
		return null
	for cell: BoardCell in board.get_cells_in_trigger_order():
		if cell.active_tile_card != null:
			return cell
	return null


func _first_visible_card(root: Node) -> CardUI:
	for node in root.find_children("*", "CardUI", true, false):
		var card := node as CardUI
		if card.is_visible_in_tree():
			return card
	return null


func _hand_cards(hand: Hand) -> Array[CardUI]:
	var cards: Array[CardUI] = []
	for child in hand.get_children():
		if child is CardUI and not child.is_queued_for_deletion():
			cards.append(child as CardUI)
	return cards


func _hide_debug_overlay() -> void:
	var overlay := _find_by_script_name(get_tree().root, "run_sandbox_overlay.gd") as CanvasLayer
	if overlay != null:
		overlay.visible = false


func _find_by_script_name(root: Node, file_name: String) -> Node:
	for node in root.find_children("*", "", true, false):
		var script := node.get_script() as Script
		if script != null and script.resource_path.ends_with(file_name):
			return node
	return null


func _find_first(root: Node, type_name: String) -> Node:
	var found := root.find_children("*", type_name, true, false)
	return found[0] if not found.is_empty() else null


func _open_scene(path: String) -> Node:
	get_tree().change_scene_to_file.call_deferred(path)
	await _wait(1.5)
	return get_tree().current_scene


## Moves the pointer to a viewport position with a real motion event (warp_mouse sends none).
func _move_pointer(viewport_pos: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = get_viewport().get_final_transform() * viewport_pos
	motion.global_position = motion.position
	Input.parse_input_event(motion)


func _wants(shot_name: String) -> bool:
	if _only.is_empty():
		return true
	for prefix in _only:
		if shot_name.begins_with(prefix) or shot_name.contains(prefix):
			return true
	return false


func _wants_any(names: Array) -> bool:
	for shot_name: String in names:
		if _wants(shot_name):
			return true
	return false


func _shot(shot_name: String, settle: float = 0.8) -> void:
	if not _wants(shot_name):
		return
	await _wait(settle)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out_dir, shot_name]
	image.save_png(path)
	_save_text_dump("%s/%s.json" % [_out_dir, shot_name])
	_shots.append(shot_name)
	print("[screen_tour] %s %dx%d" % [shot_name, image.get_width(), image.get_height()])


## Every visible one-line text control with its font size and its rect in screenshot pixels, so
## `measure_screen_text.py` can crop it and count the drawn pixels.
func _save_text_dump(path: String) -> void:
	var entries: Array = []
	for node in get_tree().root.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.is_visible_in_tree() or control.size.x < 2.0 or control.size.y < 2.0:
			continue
		var text := ""
		var font_size := 0
		var lines := 1
		if control is Label:
			var label := control as Label
			text = label.text
			font_size = label.get_theme_font_size("font_size")
			lines = label.get_line_count()
		elif control is Button:
			text = (control as Button).text
			font_size = control.get_theme_font_size("font_size")
		elif control is RichTextLabel:
			var rich := control as RichTextLabel
			text = rich.get_parsed_text()
			font_size = rich.get_theme_font_size("normal_font_size")
			lines = rich.get_line_count()
		elif control is LineEdit:
			text = (control as LineEdit).text
			font_size = control.get_theme_font_size("font_size")
		if text.strip_edges().is_empty() or font_size <= 0:
			continue
		var xform := get_tree().root.get_final_transform() * control.get_global_transform_with_canvas()
		var rect := xform * Rect2(Vector2.ZERO, control.size)
		var view := Rect2(Vector2.ZERO, Vector2(get_viewport().get_texture().get_size()))
		if not view.intersects(rect):
			continue
		var canvas_scale := xform.get_scale().y
		entries.append({
			"path": String(get_tree().root.get_path_to(control)),
			"text": text.substr(0, 60),
			"font_size": font_size,
			"screen_px": float(font_size) * xform.get_scale().y,
			"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
			"lines": lines,
			"canvas_scale": canvas_scale,
		})
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(entries, " "))


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _wait_until(condition: Callable, limit: float = 30.0) -> void:
	var waited := 0.0
	while not bool(condition.call()) and waited < limit:
		await _wait(0.1)
		waited += 0.1
