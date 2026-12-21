extends Control

@onready var run_stats_panel: PanelContainer = $RunStatsPanel
@onready var played_as_label: Label = $RunStatsPanel/VBoxContainer/PlayedAsLabel
@onready var highest_score_value: Label = $RunStatsPanel/VBoxContainer/HighestScoreValue
@onready var round_value: Label = $RunStatsPanel/VBoxContainer/RoundValue
@onready var gold_earned_value: Label = $RunStatsPanel/VBoxContainer/GoldEarnedValue
@onready var card_triggers_label: Label = $RunStatsPanel/VBoxContainer/CardTriggersLabel
@onready var card_triggers_value: Label = $RunStatsPanel/VBoxContainer/CardTriggersValue
@onready var seed_value: Label = $RunStatsPanel/VBoxContainer/SeedContainer/SeedValue

@onready var _animations: AnimationPlayer = $AnimationPlayer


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
	# Deferred so the entrance has claimed the panel before focus lands.
	call_deferred("_focus_continue")


## InputManager menu hook.
func focus_default() -> void:
	_focus_continue()


## Seats keyboard and gamepad focus on Continue Run rather than the Copy Seed button.
func _focus_continue() -> void:
	if not visible:
		return
	MenuFocus.grab_named(self, "ContinueButton")


## The entrance animation (victory_screen_animations.tres) rises, grows and fades the stats panel in
## on its offset transform, which moves what is drawn, not the layout.
func _play_entrance_animation() -> void:
	_animations.stop(true)
	_animations.play(&"entrance")
	_animations.advance(0.0)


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
