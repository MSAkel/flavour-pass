class_name CardIcon
extends Control

## Reusable card picture. Flat rounded square in the card type accent plus the subject icon, not a baked composite.
## Use this wherever you only need the picture, hand cards, inspect panels, lists.
## Board tokens that sit on cells use CardIconUI, which embeds this scene.

## Fraction inset on each side so pixel-art subjects sit inside the cell silhouette.
## 16px of a 112px board token, which is an 80px subject box.
const SUBJECT_CELL_INSET := 16.0 / 112.0
## Cell outline thickness as a fraction of the cell radius. 3.5px on a 112px board token.
const CELL_OUTLINE_RATIO := 3.5 / 56.0
const CELL_OUTLINE_COLOR := Color(0, 0, 0, 1)
## Square token half side as a fraction of the control radius. 46px of 56 sits inside the 104px board tile.
const TOKEN_HALF_RATIO := 46.0 / 56.0

## Off for hosts that draw their own backdrop, such as the card face frame.
@export var show_cell := true

# Set while a tile card is shown. The cell is drawn in _draw so it stays a plain accent fill.
var _draws_cell := false
var _cell_color := Color.WHITE

# Stands in for the whole picture when there is no card to show, such as an empty spot.
@onready var _placeholder: TextureRect = $Placeholder
# Inset inside the cell for tile cards. Fills the whole control otherwise.
@onready var _subject: TextureRect = $Subject


func setup(card: Card) -> void:
	if not is_node_ready():
		await ready
	if card == null:
		show_empty(FeastStatIcons.PLACEHOLDER)
		return
	var in_cell := card is TileCard and show_cell
	_set_drawn_cell(in_cell, CardTypeColors.for_card(card))
	_apply_subject_layout(in_cell)
	_placeholder.hide()
	_subject.texture = card.icon if card.icon != null else FeastStatIcons.PLACEHOLDER
	_subject.show()


## Empty cell inspect, or any single texture that should fill the control.
func show_empty(texture: Texture2D) -> void:
	if not is_node_ready():
		await ready
	_set_drawn_cell(false)
	_subject.hide()
	_placeholder.texture = texture
	_placeholder.show()


func _set_drawn_cell(enabled: bool, color: Color = Color.WHITE) -> void:
	_draws_cell = enabled
	_cell_color = color
	queue_redraw()


## Rounded square centered in the control. Drawn behind the child TextureRects.
func _draw() -> void:
	if not _draws_cell:
		return
	var center := size * 0.5
	var radius := minf(center.x, center.y)
	var outline_width := radius * CELL_OUTLINE_RATIO
	# The outline is stroked along its own center line, so pull the ring in by half its width.
	var corners := CellShape.rounded_square(center, token_half_extent(radius) - outline_width * 0.5)
	draw_colored_polygon(corners, _cell_color)

	# rounded_square starts mid-edge, so closing on the first point leaves no notch at a corner.
	var ring := corners.duplicate()
	ring.append(corners[0])
	draw_polyline(ring, CELL_OUTLINE_COLOR, outline_width, true)


## Half side of the square token for a control of this radius.
static func token_half_extent(radius: float) -> float:
	return radius * TOKEN_HALF_RATIO


func _apply_subject_layout(fits_in_cell: bool) -> void:
	if fits_in_cell:
		_subject.anchor_left = SUBJECT_CELL_INSET
		_subject.anchor_top = SUBJECT_CELL_INSET
		_subject.anchor_right = 1.0 - SUBJECT_CELL_INSET
		_subject.anchor_bottom = 1.0 - SUBJECT_CELL_INSET
	else:
		_subject.set_anchors_preset(Control.PRESET_FULL_RECT)
	_subject.offset_left = 0.0
	_subject.offset_top = 0.0
	_subject.offset_right = 0.0
	_subject.offset_bottom = 0.0
