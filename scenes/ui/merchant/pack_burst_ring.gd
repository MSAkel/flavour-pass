@tool
class_name PackBurstRing
extends Control

## An expanding oval outline that thins and fades as it grows. PackBurst's animation drives
## progress from 0 to 1; @tool so scrubbing that animation in the editor draws it.

const POINTS := 64

@export var color := Color(1.0, 0.86, 0.5, 1.0)
@export var start_radius := 30.0
@export var end_radius := 360.0
@export var oval := Vector2(1.7, 1.0)
@export var start_width := 14.0
@export var end_width := 2.0
@export_range(0.0, 1.0) var progress := 0.0:
	set(value):
		progress = value
		queue_redraw()


func _draw() -> void:
	if progress <= 0.0:
		return
	var radius := lerpf(start_radius, end_radius, progress)
	var outline := PackedVector2Array()
	for i in POINTS + 1:
		var angle := TAU * float(i) / float(POINTS)
		outline.append(Vector2(cos(angle) * oval.x, sin(angle) * oval.y) * radius)
	draw_polyline(outline, Color(color, color.a * (1.0 - progress)), lerpf(start_width, end_width, progress), true)
