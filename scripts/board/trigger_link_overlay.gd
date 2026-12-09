class_name TriggerLinkOverlay
extends Node2D

## Chained-trigger bolts during turn resolution.

const TriggerLinkBurstScript := preload("res://scenes/animations/trigger_link_burst.gd")

var _map: Board


func setup(map: Board) -> void:
	_map = map


func play_bolt(from_cell: BoardCell, to_cell: BoardCell) -> void:
	if _map == null or from_cell == null or to_cell == null or from_cell == to_cell:
		return

	play_bolt_between(_cell_center_local(from_cell), _cell_center_local(to_cell))


## Bolt between two map-local points. Technique slots sit off the grid and use this directly.
func play_bolt_between(from_pos: Vector2, to_pos: Vector2) -> void:
	if _map == null or from_pos.is_equal_approx(to_pos):
		return
	TriggerLinkBurstScript.spawn(self, from_pos, to_pos)


func _cell_center_local(cell: BoardCell) -> Vector2:
	return _map.base_layer.map_to_local(cell.coordinates)
