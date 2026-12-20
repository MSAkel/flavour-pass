extends Control

## The perk pick after an event Day's Service, before the Night (Fresh Board Each Day, event perks: EventPerks):
## PerkManager.OFFER_SIZE perks, keep one (every chef; Chef de Cuisine keeps both only at Station picks).
## RoundFlow opens it (UiManager.show_perk_panel). A kept perk that asks for a choice
## (PerkManager.pending_choice) then turns the panel into that choice: a Station type or an Ingredient
## kind (choice_scene buttons in ChoiceGrid), or the deck viewer's upgrade pick for Sharpen Up. Any
## Station level pick the levels bring waits too; then it moves on to the Night.

const TITLE := "Pick a perk"
const BODY := "Keep one."
const STATION_LEVELS_BODY := "Choose a Station type to gain %d levels."
const CULL_KIND_BODY := "Choose an Ingredient kind to destroy from your deck."

@export var option_scene: PackedScene
@export var choice_scene: PackedScene

@onready var _title: Label = %Title
@onready var _options: HBoxContainer = %Options
@onready var _choice_grid: GridContainer = %ChoiceGrid
@onready var _body: Label = %Body
@onready var _center: Control = $Center

var _finishing := false
## The taken perk is flying into the chef portrait (PerkPickFlight); presses wait.
var _flying := false


func _ready() -> void:
	hide()
	add_to_group(UiManager.BOARD_INPUT_BLOCKER_GROUP)
	add_to_group("run_perk_panel")
	PadMenu.register(self, focus_default)
	UiManager.show_perk_panel.connect(_on_show)
	EventBus.run_state_loaded.connect(hide)


func _on_show() -> void:
	if PlaytestContext.skip_presentation:
		return
	_finishing = false
	_flying = false
	UiManager.show_panel(self)
	if PerkManager.offer_ids.is_empty():
		# A Continue after the pick: answer what is still waiting.
		_continue()
		return
	_build()
	call_deferred("focus_default")


## InputManager menu hook.
func focus_default() -> void:
	if not visible:
		return
	if _choice_grid.visible:
		for child: Node in _choice_grid.get_children():
			if child is Button and not (child as Button).disabled:
				(child as Button).grab_focus()
				return
		return
	if _options.get_child_count() > 0:
		var button := _options.get_child(0).get_node_or_null("%TakeButton") as Button
		if button != null:
			button.grab_focus()


func _build() -> void:
	_clear(_options)
	_clear(_choice_grid)
	_center.modulate.a = 1.0
	_options.show()
	_choice_grid.hide()
	_title.text = TITLE
	_body.text = BODY
	for i in PerkManager.offer_ids.size():
		var perk_id := PerkManager.offer_ids[i]
		var option := option_scene.instantiate() as Control
		(option.get_node("%NameLabel") as Label).text = PerkManager.title(perk_id)
		(option.get_node("%TextLabel") as Label).text = CardKeywordGlossary.to_plain(PerkManager.description(perk_id))
		var button := option.get_node("%TakeButton") as Button
		button.text = "Take"
		button.pressed.connect(_on_take_pressed.bind(i))
		_options.add_child(option)
	PerkPickFlight.appear(_option_controls())


func _option_controls() -> Array[Control]:
	var controls: Array[Control] = []
	for child: Node in _options.get_children():
		controls.append(child as Control)
	return controls


func _clear(container: Node) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()


## Works outside RoundFlow's PERK_PICK step too: the sandbox opens the panel mid-run (its
## notify_perk_picked is then ignored).
func _on_take_pressed(index: int) -> void:
	if _flying or PerkManager.offer_ids.is_empty():
		return
	AudioManager.play_sfx(UISounds.CLICK)
	PerkManager.pick(index)
	RunSaveManager.request_autosave()
	# The taken card flies into the chef portrait before a choice or the Night.
	_flying = true
	var taken: Array[Control] = [_options.get_child(index) as Control]
	await PerkPickFlight.play(taken, self, _center, PerkPickFlight.chef_portrait_target(get_tree()))
	_flying = false
	if not is_inside_tree():
		return
	_continue()


## Shows the next waiting choice, or moves on once none is left.
func _continue() -> void:
	var perk_id := PerkManager.pending_choice()
	if perk_id.is_empty():
		_finish()
		return
	if PerkManager.choice_options(perk_id).is_empty():
		PerkManager.skip_choice()
		_continue()
		return
	if perk_id == EventPerks.UPGRADE_TWO:
		_open_upgrade_pick()
		return
	_build_choice(perk_id)


func _build_choice(perk_id: String) -> void:
	_clear(_options)
	_clear(_choice_grid)
	_center.modulate.a = 1.0
	_options.hide()
	_choice_grid.show()
	_title.text = PerkManager.title(perk_id)
	_body.text = STATION_LEVELS_BODY % EventPerks.STATION_LEVEL_GAIN if perk_id == EventPerks.STATION_LEVELS else CULL_KIND_BODY
	for option: String in PerkManager.choice_options(perk_id):
		var button := choice_scene.instantiate() as Button
		button.text = PerkManager.choice_label(perk_id, option)
		button.disabled = not PerkManager.can_choose(perk_id, option)
		button.pressed.connect(_on_choice_pressed.bind(option))
		_choice_grid.add_child(button)
	call_deferred("focus_default")


func _on_choice_pressed(option: String) -> void:
	if not PerkManager.resolve_choice(option):
		return
	AudioManager.play_sfx(UISounds.CLICK)
	_continue()


func _open_upgrade_pick() -> void:
	var viewer := get_tree().get_first_node_in_group("deck_viewer") as DeckViewer
	if viewer == null:
		PerkManager.skip_choice()
		_continue()
		return
	hide()
	viewer.open_upgrade()
	await viewer.closed
	UiManager.show_panel(self)
	_continue()


## Every choice answered: waits for any Station level pick the perk brought, then the Night.
func _finish() -> void:
	if _finishing:
		return
	_finishing = true
	hide()
	UiManager.release_panel(self)
	while StationManager.has_pending_choice() and is_inside_tree():
		await StationManager.choice_resolved
	RoundFlow.notify_perk_picked()
