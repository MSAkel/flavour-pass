extends Panel

@onready var round_score: Label = $PanelContainer/ContentMarginContainer/ContentBoxContainer/ScoreContainer/RoundScore
@onready var gold_earned: Label = $PanelContainer/ContentMarginContainer/ContentBoxContainer/GoldContainer/GoldEarned
@onready var remaining_turns_rewards_container: VBoxContainer = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer
@onready var base_gold_label: Label = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer/RewardBreakdownPanel/RewardBreakdownRows/BaseGoldRow/BaseGoldValue
@onready var early_gold_row: HBoxContainer = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer/RewardBreakdownPanel/RewardBreakdownRows/EarlyGoldRow
@onready var early_gold_label: Label = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer/RewardBreakdownPanel/RewardBreakdownRows/EarlyGoldRow/EarlyGoldValue
@onready var early_gold_title: Label = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer/RewardBreakdownPanel/RewardBreakdownRows/EarlyGoldRow/EarlyGoldTitle
@onready var meal_gold_row: HBoxContainer = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer/RewardBreakdownPanel/RewardBreakdownRows/MealGoldRow
@onready var meal_gold_label: Label = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer/RewardBreakdownPanel/RewardBreakdownRows/MealGoldRow/MealGoldValue
@onready var meal_gold_title: Label = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer/RewardBreakdownPanel/RewardBreakdownRows/MealGoldRow/MealGoldTitle

@onready var card: PanelContainer = $PanelContainer
@onready var title_label: Label = $PanelContainer/Control/DayCompleteLabel
@onready var score_row: Control = $PanelContainer/ContentMarginContainer/ContentBoxContainer/ScoreContainer
@onready var base_gold_row: Control = $PanelContainer/ContentMarginContainer/ContentBoxContainer/RemainingTurnsRewardsContainer/RewardBreakdownPanel/RewardBreakdownRows/BaseGoldRow

const CARD_POP_TIME := 0.18
const ROW_STEP := 0.09
const ROW_POP_TIME := 0.16
const ROW_PEAK_SCALE := 1.05
const STAMP_START_SCALE := 1.6
const STAMP_TIME := 0.16

var _intro_tween: Tween


func _ready() -> void:
	hide()
	PadMenu.register(self, focus_default)
	UiManager.show_round_complete_panel.connect(_on_show_panel)


func _on_show_panel() -> void:
	UiManager.show_panel(self)
	# Read while round advance and turn_started are still deferred so gold earned this turn
	# still reflects the completed round.
	round_score.text = str(GameManager.total_round_score)
	gold_earned.text = str(EconomyManager.earned_this_turn)

	var reward: Dictionary = EconomyManager.last_speed_reward
	var skipped_turns: int = reward.get("skipped_turns", 0)

	remaining_turns_rewards_container.visible = true
	base_gold_label.text = "+%d" % reward.get("base_gold", 0)

	var has_early_bonus := skipped_turns > 0
	early_gold_row.visible = has_early_bonus

	if has_early_bonus:
		early_gold_title.text = "Early finish (x%d per turn)" % EconomyManager.GOLD_PER_UNUSED_TURN
		early_gold_label.text = "+%d" % reward.get("early_gold", 0)

	# Gold for each different Meal on the board at the end of the Day.
	var unique_meals: int = reward.get("unique_meals", 0)
	meal_gold_row.visible = unique_meals > 0
	if unique_meals > 0:
		meal_gold_title.text = "Different Meals (%d per %d)" % [
			EconomyManager.GOLD_PER_UNIQUE_MEAL_SET, EconomyManager.UNIQUE_MEALS_PER_GOLD,
		]
		meal_gold_label.text = "+%d" % reward.get("meal_gold", 0)

	# Deferred so the panel is laid out and visible before the button takes focus.
	call_deferred("_focus_continue")
	_play_intro()


## Card pops up, rows appear in order with a small overshoot, then the title is stamped on.
func _play_intro() -> void:
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	var rows: Array[Control] = [score_row, base_gold_row]
	if early_gold_row.visible:
		rows.append(early_gold_row)
	if meal_gold_row.visible:
		rows.append(meal_gold_row)
	if PlaytestContext.skip_presentation:
		_reset_intro_state(rows)
		return

	card.scale = Vector2.ZERO
	title_label.modulate.a = 0.0
	for row: Control in rows:
		row.modulate.a = 0.0
	# Layout sizes are only known after a frame; pivots must sit at each control's centre.
	await get_tree().process_frame
	if not visible:
		_reset_intro_state(rows)
		return
	card.pivot_offset = card.size / 2.0
	title_label.pivot_offset = title_label.size / 2.0
	for row: Control in rows:
		row.pivot_offset = row.size / 2.0

	var tween := create_tween()
	_intro_tween = tween
	tween.tween_property(card, "scale", Vector2.ONE, CARD_POP_TIME) \
		.from(Vector2(0.6, 0.6)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(card, "modulate:a", 1.0, CARD_POP_TIME * 0.6).from(0.0)
	for row: Control in rows:
		tween.tween_callback(_pop_row.bind(row)).set_delay(ROW_STEP)
	# Stamp: big and transparent, slams down to size, card gives a small thump.
	tween.tween_interval(ROW_POP_TIME)
	tween.tween_callback(func() -> void: title_label.scale = Vector2.ONE * STAMP_START_SCALE)
	tween.tween_property(title_label, "modulate:a", 1.0, STAMP_TIME * 0.5)
	tween.parallel().tween_property(title_label, "scale", Vector2.ONE, STAMP_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(card, "scale", Vector2.ONE * 1.025, 0.05).set_ease(Tween.EASE_OUT)
	tween.tween_property(card, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _pop_row(row: Control) -> void:
	row.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_property(row, "scale", Vector2.ONE * ROW_PEAK_SCALE, ROW_POP_TIME * 0.5) \
		.from(Vector2.ONE * 0.9).set_ease(Tween.EASE_OUT)
	tween.tween_property(row, "scale", Vector2.ONE, ROW_POP_TIME * 0.5).set_ease(Tween.EASE_IN_OUT)


func _reset_intro_state(rows: Array[Control]) -> void:
	card.scale = Vector2.ONE
	card.modulate.a = 1.0
	title_label.scale = Vector2.ONE
	title_label.modulate.a = 1.0
	for row: Control in rows:
		row.scale = Vector2.ONE
		row.modulate.a = 1.0


## InputManager menu hook.
func focus_default() -> void:
	_focus_continue()


## Seats keyboard and gamepad focus on the only action this summary offers.
func _focus_continue() -> void:
	if not visible:
		return
	MenuFocus.grab_named(self, "ContinueButton")


func _on_continue_button_pressed() -> void:
	hide()
	# RoundFlow owns what comes next, this screen only reports that it was dismissed.
	RoundFlow.notify_summary_confirmed()
