class_name StationMenu
extends PanelContainer

## A typed Station badge's hover panel, laid out as a restaurant menu: the Station's level,
## the cards its setup needs (covered ones marked), whether its perks are off (broken setup), its
## perks ("House Specials": level perk, level 3 and 6 picks) and where its extra Flavour and Mult come from right now
## (StationManager.get_bonus_breakdown). A Station with no type has no menu: its badge shows a text
## tooltip instead (StationBadge.show_tooltip). The list of types is the StationPicker.
## Opens on EventBus.show_station_menu. Anything that sets or clears the tooltip closes it.

## Space between the menu and the badge it opens beside.
const GAP := 14.0

@export var special_scene: PackedScene
@export var breakdown_row_scene: PackedScene

@onready var _station_icon: TextureRect = %StationIcon
@onready var _station_name: Label = %StationName
@onready var _level: Label = %Level
@onready var _setup_entry: StationMenuEntry = %SetupEntry
@onready var _breakdown_divider: Control = %BreakdownDivider
@onready var _breakdown: VBoxContainer = %Breakdown
@onready var _specials_divider: Control = %SpecialsDivider
@onready var _specials: VBoxContainer = %Specials

## Bumped by every show and hide, so a show that is still measuring can tell it is stale.
var _request := 0


func _ready() -> void:
	EventBus.show_station_menu.connect(_on_show_station_menu)
	EventBus.toggle_tooltip.connect(_on_toggle_tooltip)
	EventBus.show_tooltip_above.connect(_on_show_tooltip_above)
	EventBus.show_tooltip_beside.connect(_on_show_tooltip_above)
	hide()


## cards are the row's regular-spot cards.
func _on_show_station_menu(segment_index: int, cards: Array[TileCard], element_rect: Rect2) -> void:
	var station_type := StationManager.get_station_type(segment_index)
	if station_type == null:
		return
	_request += 1
	var request := _request
	_fill_header(segment_index, station_type)
	_setup_entry.setup(station_type, cards)
	_fill_specials(segment_index, station_type)
	_fill_breakdown(segment_index)

	# Wrapped text only knows its height after a layout pass, so lay out unseen first.
	modulate.a = 0.0
	show()
	for frame in 2:
		await get_tree().process_frame
		if request != _request:
			return
		reset_size()
	place_beside(self, element_rect)
	modulate.a = 1.0


func _on_toggle_tooltip(_is_visible: bool, _text: String, _element_rect: Rect2 = Rect2()) -> void:
	_close()


func _on_show_tooltip_above(_text: String, _element_rect: Rect2) -> void:
	_close()


func _close() -> void:
	_request += 1
	hide()


func _fill_header(segment_index: int, station_type: StationType) -> void:
	_station_icon.texture = station_type.icon
	_station_name.text = StationManager.get_station_name(segment_index)
	_level.text = "Level %d" % StationManager.get_level(segment_index)


func _fill_specials(segment_index: int, station_type: StationType) -> void:
	for child: Node in _specials.get_children():
		_specials.remove_child(child)
		child.queue_free()
	# The level perk, then the perks taken at levels 3 and 6.
	var perks: Array[StationPerk] = []
	var level := StationManager.get_level(segment_index)
	var level_perk := station_type.perk_for_level(level)
	if level_perk != null and level > StationManager.START_LEVEL:
		perks.append(level_perk)
	perks.append_array(PerkManager.station_perks_for_type(station_type.id))
	for perk: StationPerk in perks:
		var special := special_scene.instantiate() as StationMenuSpecial
		_specials.add_child(special)
		special.setup(perk.title, perk.description)
	# No perks yet: the section and its title stay hidden.
	_specials.visible = not perks.is_empty()
	_specials_divider.visible = _specials.visible


func _fill_breakdown(segment_index: int) -> void:
	for child: Node in _breakdown.get_children():
		_breakdown.remove_child(child)
		child.queue_free()
	var rows := StationManager.get_bonus_breakdown(segment_index)
	for row: Dictionary in rows:
		var line := breakdown_row_scene.instantiate() as StationMenuBreakdownRow
		_breakdown.add_child(line)
		line.setup(row)
	_breakdown.visible = not rows.is_empty()
	_breakdown_divider.visible = _breakdown.visible


## Puts panel right of the element, or left of it when there is no room, level with it and kept on
## screen. The StationPicker uses it too.
static func place_beside(panel: Control, element_rect: Rect2) -> void:
	var viewport_size := panel.get_viewport_rect().size
	var target := Vector2(element_rect.end.x + GAP, element_rect.get_center().y - panel.size.y * 0.5)
	if target.x + panel.size.x > viewport_size.x:
		target.x = element_rect.position.x - GAP - panel.size.x
	panel.position = target.clamp(Vector2.ZERO, (viewport_size - panel.size).max(Vector2.ZERO)).floor()
