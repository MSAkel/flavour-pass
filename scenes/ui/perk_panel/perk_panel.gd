extends Control

## The reward screen's perk pick after an event Day (Fresh Board Each Day): PerkManager.OFFER_SIZE
## perks, keep one (a chef who takes every Station pick keeps them all). RoundFlow opens it
## (UiManager.show_perk_panel) and moves on to the Merchant when a perk is taken.

@export var option_scene: PackedScene

@onready var _options: HBoxContainer = %Options
@onready var _body: Label = %Body


func _ready() -> void:
	hide()
	add_to_group("run_perk_panel")
	PadMenu.register(self, focus_default)
	UiManager.show_perk_panel.connect(_on_show)
	EventBus.run_state_loaded.connect(hide)


func _on_show() -> void:
	if PlaytestContext.skip_presentation:
		return
	_build()
	UiManager.show_panel(self)
	call_deferred("focus_default")


## InputManager menu hook.
func focus_default() -> void:
	if visible and _options.get_child_count() > 0:
		var button := _options.get_child(0).get_node_or_null("%TakeButton") as Button
		if button != null:
			button.grab_focus()


func _build() -> void:
	for child: Node in _options.get_children():
		child.queue_free()
	var takes_all := GameManager.chef.takes_every_station_pick()
	_body.text = "You keep both for the rest of the run." if takes_all else "Keep one for the rest of the run."
	for i in PerkManager.offer_ids.size():
		var perk_id := PerkManager.offer_ids[i]
		var option := option_scene.instantiate() as Control
		(option.get_node("%NameLabel") as Label).text = PerkManager.title(perk_id)
		(option.get_node("%TextLabel") as Label).text = CardKeywordGlossary.to_plain(PerkManager.description(perk_id))
		var button := option.get_node("%TakeButton") as Button
		button.text = "Take both" if takes_all else "Take"
		button.pressed.connect(_on_take_pressed.bind(i))
		_options.add_child(option)


func _on_take_pressed(index: int) -> void:
	if not RoundFlow.get_step() == RoundFlow.Step.PERK_PICK:
		return
	AudioManager.play_sfx(UISounds.CLICK)
	PerkManager.pick(index)
	hide()
	RoundFlow.notify_perk_picked()
