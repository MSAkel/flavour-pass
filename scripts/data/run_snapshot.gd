class_name RunSnapshot
extends RefCounted

## A finished (or abandoned) run's totals for lifetime stats and run history. Built by
## GameManager.build_run_snapshot, or from a resume save when a run is abandoned. Never saved as such.

var is_win: bool = false
var chef_id: String = ""
## Difficulty.Level index (0-based).
var difficulty: int = 0
var rounds_completed: int = 0
var peak_gold_held: int = 0
var gold_earned: int = 0
var peak_segment_score_single_turn: int = 0
var peak_triggers_single_turn: int = 0
