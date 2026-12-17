extends StationPerk

## Multiplies the Station's whole Mult by factor once its cards are done, before the Techniques'
## after-the-cards phase (Sauce level 3).
@export var factor: float = 1.0


func on_station_finished(seg: int, board: Board) -> void:
	if board.cooking_segment != seg or is_equal_approx(factor, 1.0):
		return
	board.multiply_turn_multiplicative_mult_for_segment(seg, factor)
