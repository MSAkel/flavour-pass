class_name ScoreStreak
extends RefCounted

## Presentation only: counts card activations in the Turn that is resolving (first fires and
## retriggers both count) so each trigger can pop a little bigger and come a little sooner than the
## one before. BoardTurnResolver steps it and resets it at the start and end of every Turn.
## Never read by scoring: bots and headless runs never step it.

## Triggers in one Turn at which heat() reaches 1. Untuned.
const STREAK_FULL_AT := 12

static var _count: int = 0


## Counts one card activation and returns the new count.
static func step() -> int:
	_count += 1
	return _count


static func reset() -> void:
	_count = 0


## Activations counted so far this Turn.
static func count() -> int:
	return _count


## 0 for the first trigger of a Turn, rising to 1 at STREAK_FULL_AT triggers.
static func heat() -> float:
	if _count <= 1:
		return 0.0
	return clampf(float(_count - 1) / float(STREAK_FULL_AT - 1), 0.0, 1.0)
