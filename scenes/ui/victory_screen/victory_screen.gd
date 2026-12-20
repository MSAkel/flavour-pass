extends Control

@onready var run_stats_panel: PanelContainer = $RunStatsPanel
@onready var played_as_label: Label = $RunStatsPanel/VBoxContainer/PlayedAsLabel
@onready var highest_score_value: Label = $RunStatsPanel/VBoxContainer/HighestScoreValue
@onready var round_value: Label = $RunStatsPanel/VBoxContainer/RoundValue
@onready var gold_earned_value: Label = $RunStatsPanel/VBoxContainer/GoldEarnedValue
@onready var card_triggers_label: Label = $RunStatsPanel/VBoxContainer/CardTriggersLabel
@onready var card_triggers_value: Label = $RunStatsPanel/VBoxContainer/CardTriggersValue
@onready var seed_value: Label = $RunStatsPanel/VBoxContainer/SeedContainer/SeedValue

const ENTRANCE_DURATION := 0.5

var _entrance_tween: Tween


func _ready() -> void:
	card_triggers_label.text = CardKeywordGlossary.to_plain("Card {triggers}")
	hide()
	PadMenu.register(self, focus_default)
	EventBus.all_events_completed.connect(_on_all_events_completed)


func _on_all_events_completed() -> void:
	played_as_label.text = GameManager.selected_chef.display_name if GameManager.selected_chef else "Unknown"
	highest_score_value.text = CountingNumber.format_int(GameManager.highest_round_score)
	round_value.text = str(GameManager.current_round)
	gold_earned_value.text = CountingNumber.format_int(EconomyManager.total_earned_this_run)
	card_triggers_value.text = CountingNumber.format_int(GameManager.total_card_activations)
	seed_value.text = RunRng.get_display_seed()
	UiManager.show_panel(self)
	_play_entrance_animation()
	# Archive while the live board still exists. Idempotent if Main Menu also archives.
	RunHistoryManager.archive_finished_run(true)
	# Deferred so the entrance tween has claimed the panel before focus lands.
	call_deferred("_focus_continue")


## InputManager menu hook.
func focus_default() -> void:
	_focus_continue()


## Seats keyboard and gamepad focus on Continue Run rather than the Copy Seed button.
func _focus_continue() -> void:
	if not visible:
		return
	MenuFocus.grab_named(self, "ContinueButton")


func _play_entrance_animation() -> void:
	if _entrance_tween and _entrance_tween.is_valid():
		_entrance_tween.kill()

	# The offset transform moves what is drawn, not the layout, so the panel can still resize meanwhile.
	run_stats_panel.offset_transform_position = Vector2(0.0, 36.0)
	run_stats_panel.offset_transform_scale = Vector2(0.82, 0.82)
	run_stats_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)

	_entrance_tween = create_tween().set_parallel(true)
	_entrance_tween.tween_property(run_stats_panel, "offset_transform_position", Vector2.ZERO, ENTRANCE_DURATION) \
		.set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	_entrance_tween.tween_property(run_stats_panel, "offset_transform_scale", Vector2.ONE, ENTRANCE_DURATION) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_entrance_tween.tween_property(run_stats_panel, "modulate", Color.WHITE, ENTRANCE_DURATION * 0.65) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _on_copy_seed_button_pressed() -> void:
	if not RunRng.copy_display_seed_to_clipboard():
		return
	AudioManager.play_sfx(UISounds.CLICK)


func _on_continue_pressed() -> void:
	hide()
	AudioManager.play_sfx(UISounds.CLICK)
	RoundFlow.notify_victory_continue()


func _on_back_to_menu_button_pressed() -> void:
	AudioManager.play_sfx(UISounds.CLICK)
	MetaProgressionManager.record_run_snapshot(GameManager.build_run_snapshot(true))
	RunHistoryManager.archive_finished_run(true)
	# Leaving from victory ends the run, so the main menu must not offer Continue.
	RunSaveManager.delete_save()
	get_tree().change_scene_to_file(ScenePaths.MAIN_MENU)
