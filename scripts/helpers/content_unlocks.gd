class_name ContentUnlocks
extends RefCounted

## Content that starts locked: it is never offered (Merchant, packs) and the Collection doesn't list
## it until a run unlocks it. Chefs keep their own rules (ChefProgression.chef_unlocks); this table is
## for everything else. Unlocks are stored in CollectionStats' "unlocks" section, so they never lock
## again, and the main menu shows each new one once (UnlockReveal).
##
## Every rule here is a test placeholder, untuned.

## Unlocked when any run ends in a win or a loss. An abandoned run doesn't count.
const RUN_END_UNLOCKS: Array[String] = [
	"technique:tasting_spoon",
]


static func is_technique_unlocked(technique_id: String) -> bool:
	return is_unlocked(UnlockedItem.create(UnlockedItem.KIND_TECHNIQUE, technique_id))


## True unless the item is in a table above and no run has unlocked it yet. Unlock all opens
## everything; the playtest bots, fuzz runs and CI ignore the locks (as they do chef locks).
static func is_unlocked(item: UnlockedItem) -> bool:
	if not is_lockable(item.key()):
		return true
	if ProfileManager.is_unlock_all() or PlaytestContext.skip_presentation:
		return true
	return CollectionStats.is_content_unlock_stored(item.key())


static func is_lockable(key: String) -> bool:
	return key in RUN_END_UNLOCKS


## What a finished run (won or lost) unlocks.
static func unlocks_for_run_end() -> Array[String]:
	return RUN_END_UNLOCKS.duplicate()
