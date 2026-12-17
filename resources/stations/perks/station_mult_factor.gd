extends StationPerk

## Multiplies this Station's total Mult by mult_factor once its cards are done, before the
## Techniques' after-the-cards phase.
@export var mult_factor: float = 1.75


func on_station_finished(seg: int, map: Board) -> void:
	if map == null or is_equal_approx(mult_factor, 1.0):
		return
	map.multiply_turn_multiplicative_mult_for_segment(seg, mult_factor)
	map.create_floating_text(
		map.get_segment_float_anchor_global(seg),
		CountingNumber.format_multiplicative_mult(mult_factor),
		TechniqueContext.MULT_COLOR,
		TileCard.ICON_MULT,
		null,
		false,
		true
	)
