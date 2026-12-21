class_name GoalFlames
extends GPUParticles2D

## Flames under the Turn total when a Turn reaches the Day's goal. The whole look (amount, speeds,
## colours, size curve) lives in goal_flames.tscn: press Emitting in the editor to preview it. The
## scene's amount and velocity are the full blaze, which only the biggest goal-clearing Turn reaches.
## Code only places the flames under the digits and says how strong this Turn burns.

## Share of the scene's amount a Turn that just reaches the goal burns with. Untuned.
@export_range(0.0, 1.0) var min_amount_ratio := 0.49
## Velocity of a Turn that just reaches the goal, as a share of the scene's. Untuned.
@export_range(0.0, 1.0) var min_velocity_ratio := 0.625

var _material: ParticleProcessMaterial
var _full_velocity := Vector2.ZERO


func _ready() -> void:
	# Local to the scene, so changing it here never changes another instance.
	_material = process_material as ParticleProcessMaterial
	_full_velocity = Vector2(_material.initial_velocity_min, _material.initial_velocity_max)


## Starts burning. [param strength] runs 0 (just reached the goal) to 1 (the full blaze);
## [param half_width] is half the width of the digits the flames burn under.
func ignite(strength: float, half_width: float) -> void:
	amount_ratio = lerpf(min_amount_ratio, 1.0, strength)
	var velocity := _full_velocity * lerpf(min_velocity_ratio, 1.0, strength)
	_material.initial_velocity_min = velocity.x
	_material.initial_velocity_max = velocity.y
	_material.emission_box_extents.x = half_width
	emitting = true


## Stops new flames; the ones in the air burn out.
func douse() -> void:
	emitting = false
