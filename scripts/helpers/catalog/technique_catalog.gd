class_name TechniqueCatalog
extends RefCounted

## Loads technique resources once and drafts merchant offers from that pool.

const TECHNIQUE_DIR := "res://resources/techniques/"

static var _pool: Array[TechniqueCard] = []
static var _by_id: Dictionary = {}


static func ensure_loaded() -> void:
	if not _pool.is_empty():
		return
	_load_from_directory(TECHNIQUE_DIR)
	_pool.sort_custom(func(a: TechniqueCard, b: TechniqueCard) -> bool:
		return a.id < b.id
	)


static func get_all() -> Array[TechniqueCard]:
	ensure_loaded()
	return _pool


## Every Technique the player has unlocked (ContentUnlocks), for lists the player browses.
static func get_unlocked() -> Array[TechniqueCard]:
	var unlocked: Array[TechniqueCard] = []
	for technique: TechniqueCard in get_all():
		if ContentUnlocks.is_technique_unlocked(technique.id):
			unlocked.append(technique)
	return unlocked


static func get_by_id(technique_id: String) -> TechniqueCard:
	ensure_loaded()
	return _by_id.get(technique_id) as TechniqueCard


## Rarity-weighted draft with no repeats. exclude_ids keeps owned technique off the shelf; locked
## ones (ContentUnlocks) are never drawn.
static func draw(
	count: int,
	rng: RandomNumberGenerator,
	exclude_ids: Array[String] = []
) -> Array[TechniqueCard]:
	ensure_loaded()
	var available: Array[TechniqueCard] = []
	for technique: TechniqueCard in _pool:
		if technique.id not in exclude_ids and ContentUnlocks.is_technique_unlocked(technique.id):
			available.append(technique)

	var drawn: Array[TechniqueCard] = []
	for _i in count:
		if available.is_empty():
			break
		var rarity := CardLoot.roll_rarity(CardLoot.RARITY_WEIGHTS, rng)
		var candidates: Array[TechniqueCard] = []
		for technique: TechniqueCard in available:
			if technique.rarity == rarity:
				candidates.append(technique)
		# Fall back to any remaining technique when the rolled rarity is sold out.
		var bucket := candidates if not candidates.is_empty() else available
		var picked: TechniqueCard = bucket[rng.randi_range(0, bucket.size() - 1)]
		available.erase(picked)
		drawn.append(picked.duplicate(true))
	return drawn


static func _load_from_directory(dir_path: String) -> void:
	for resource_path: String in ResourceDirectory.tres_paths(dir_path):
		var technique := ResourceLoader.load(resource_path) as TechniqueCard
		if technique == null or technique.id.is_empty():
			push_error("TechniqueCatalog: failed to load %s" % resource_path)
			continue
		if _by_id.has(technique.id):
			continue
		_pool.append(technique)
		_by_id[technique.id] = technique
