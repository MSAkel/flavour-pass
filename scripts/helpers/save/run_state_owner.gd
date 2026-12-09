class_name RunStateOwner
extends Node

## An autoload whose run state rides in the run save, under run_state_key().
## RunSaveManager.run_state_owners() lists every one in restore order; PlaytestSim snapshots them too.


## The run save key this owner's state is stored under.
func run_state_key() -> String:
	return ""


## True when this owner restores after the board is rebuilt (it reads placed cards).
func restores_after_map() -> bool:
	return false


func capture_run_state() -> Dictionary:
	return {}


func apply_run_state(_state: Dictionary) -> void:
	pass
