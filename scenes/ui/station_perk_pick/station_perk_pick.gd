class_name StationPerkPick
extends Control

## The Station level 3 and level 6 perk pick (StationManager.CHOICE_LEVEL, CAPSTONE_LEVEL): the first
## time a Station type reaches one of those levels, keep one of its options for the rest of the run (a
## chef who takes every Station pick keeps them all). Opens over the board, the Night panel included,
## and the Hour waits until a perk is taken. The look lives in station_perk_pick.tscn and
## perk_option.tscn.

const TITLE := "%s · Level %d"
const BODY_ONE := "Keep one perk for this Station type for the rest of the run."
const BODY_ALL := "You keep both perks for this Station type for the rest of the run."

@export var option_scene: PackedScene

@onready var _title: Label = %Title
@onready var _body: Label = %Body
@onready var _options: HBoxContainer = %Options
@onready var _center: Control = $Center

var _picking := false
var _type_id := ""


func _ready() -> void:
	hide()
	add_to_group(UiManager.BOARD_INPUT_BLOCKER_GROUP)
	PadMenu.register(self, focus_default)
	EventBus.station_choice_requested.connect(_on_choice_requested)
	EventBus.run_state_loaded.connect(hide)


func _on_choice_requested(type_id: String, level: int) -> void:
	if PlaytestContext.skip_presentation:
		return
	var station_type := StationManager.get_station_type_by_id(type_id)
	if station_type == null:
		return
	_picking = false
	_type_id = type_id
	_build(station_type, level)
	show()
	move_to_front()
	EventBus.toggle_tooltip.emit(false, "", Rect2())
	AudioManager.play_sfx(UISounds.CARD_REVEAL)
	focus_default.call_deferred()


func _build(station_type: StationType, level: int) -> void:
	for child: Node in _options.get_children():
		_options.remove_child(child)
		child.queue_free()
	_center.modulate.a = 1.0
	var takes_all := GameManager.chef.takes_every_station_pick()
	_title.text = TITLE % [station_type.display_name, level]
	_body.text = BODY_ALL if takes_all else BODY_ONE
	var perk_ids := StationManager.get_pending_choice_perk_ids()
	for i in perk_ids.size():
		var option := option_scene.instantiate() as Control
		(option.get_node("%NameLabel") as Label).text = PerkManager.title(perk_ids[i])
		(option.get_node("%TextLabel") as Label).text = CardKeywordGlossary.to_plain(PerkManager.description(perk_ids[i]))
		var button := option.get_node("%TakeButton") as Button
		button.text = "Take both" if takes_all else "Take"
		button.pressed.connect(_on_take_pressed.bind(i))
		_options.add_child(option)
	PerkPickFlight.appear(_option_controls())


func _option_controls() -> Array[Control]:
	var controls: Array[Control] = []
	for child: Node in _options.get_children():
		controls.append(child as Control)
	return controls


## InputManager menu hook.
func focus_default() -> void:
	if visible and _options.get_child_count() > 0:
		var button := _options.get_child(0).get_node_or_null("%TakeButton") as Button
		if button != null:
			button.grab_focus()


func _on_take_pressed(index: int) -> void:
	if _picking or not StationManager.has_pending_choice():
		return
	_picking = true
	AudioManager.play_sfx(UISounds.CLICK)
	# The taken card (every card for a chef who keeps them all) flies into its Station's badge; the
	# Turn waits on the pick until it lands.
	var flown: Array[Control] = []
	for child: Node in _options.get_children():
		if GameManager.chef.takes_every_station_pick() or child.get_index() == index:
			flown.append(child as Control)
	await PerkPickFlight.play(flown, self, _center, PerkPickFlight.station_badge_target(_type_id))
	hide()
	# The next waiting pick (if any) opens this panel again from station_choice_requested.
	StationManager.resolve_choice(index)
