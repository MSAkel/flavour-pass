class_name BoardTechniqueAnchors
extends RefCounted

## Technique seat anchors: where Technique payouts float and where their bolts start. The Technique
## row UI pushes its screen positions here. Board keeps the public methods and forwards here.

var _map: Board
var _layout: BoardLayout
var _screen_centers: Array[Vector2] = []
var _screen_float_points: Array[Vector2] = []


func setup(map: Board, layout: BoardLayout) -> void:
	_map = map
	_layout = layout


## Screen positions of the technique cells, pushed by the technique column UI. Empty on headless boards.
func set_screen_centers(centers: Array[Vector2], float_points: Array[Vector2] = []) -> void:
	_screen_centers = centers
	_screen_float_points = float_points


## Scene-global point under a technique slot where its Flavour, Mult, xMult and Gold payouts float.
## Without the technique UI (headless boards) it falls back to the cooking Station's badge.
func get_float_anchor_global(slot_index: int, station_index: int) -> Vector2:
	if slot_index >= 0 and slot_index < _screen_float_points.size() and _map.is_inside_tree():
		var canvas_xform: Transform2D = _map.base_layer.get_global_transform_with_canvas()
		return _map.to_global(canvas_xform.affine_inverse() * _screen_float_points[slot_index])
	return _map.get_segment_float_anchor_global(station_index)


## Map-local center of the technique cell linked to a station. The column is fixed on screen,
## so its position is converted back through the camera. Headless boards have no column
## and fall back to the row's first spot.
func get_anchor_local(segment_index: int) -> Vector2:
	if segment_index >= 0 and segment_index < _screen_centers.size() and _map.is_inside_tree():
		var canvas_xform: Transform2D = _map.base_layer.get_global_transform_with_canvas()
		return canvas_xform.affine_inverse() * _screen_centers[segment_index]
	var rows: Array = _layout.get_spatial_rows()
	if segment_index < 0 or segment_index >= rows.size() or rows[segment_index].is_empty():
		return Vector2.ZERO
	return _map.base_layer.map_to_local(rows[segment_index][0])


## Bolt from a technique cell to the spot its effect just reached.
func play_bolt(segment_index: int, target: BoardCell) -> void:
	if target == null or PlaytestContext.skip_presentation:
		return
	_map.trigger_link_overlay.play_bolt_between(
		get_anchor_local(segment_index),
		_map.base_layer.map_to_local(target.coordinates)
	)
