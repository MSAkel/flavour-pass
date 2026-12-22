class_name StationPickerRow
extends PanelContainer

## One line of the StationPicker: a Station type (StationMenuEntry with its level), or "No station",
## over a button with a hover and focus look. A type already on another row is dimmed and can't be
## picked.

## The player picked this line. type_id is "" for "No station".
signal picked(type_id: String)

## How see-through a type already on another row is. Untuned.
const TAKEN_ALPHA := 0.4

var type_id := ""

@onready var button: Button = %Button
@onready var _entry: StationMenuEntry = %Entry
@onready var _no_station: Label = %NoStation


func _ready() -> void:
	button.pressed.connect(func() -> void: picked.emit(type_id))
	button.mouse_entered.connect(_on_hovered)
	button.focus_entered.connect(_on_hovered)


## station_type null is the "No station" line. cards are the row's regular-spot cards.
func setup(station_type: StationType, cards: Array[TileCard], taken: bool) -> void:
	type_id = station_type.id if station_type != null else ""
	_entry.visible = station_type != null
	_no_station.visible = station_type == null
	if station_type != null:
		_entry.setup(station_type, cards)
		_entry.show_level(StationManager.get_type_level(station_type.id))
	button.disabled = taken
	button.focus_mode = Control.FOCUS_NONE if taken else Control.FOCUS_ALL
	_entry.modulate.a = TAKEN_ALPHA if taken else 1.0


func can_pick() -> bool:
	return not button.disabled


func _on_hovered() -> void:
	if can_pick():
		AudioManager.play_ui_hover()
