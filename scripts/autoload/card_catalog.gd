extends Node

## Every TileCard on disk, loaded once at startup, and the lookups on it. The run's draw pool is the
## catalogue filtered by the bound chef (GameManager.chef).

const CARDS_DIR := "res://resources/cards/"

## Every card resource loaded from disk at startup, sorted by id.
var tile_cards_pool: Array[TileCard] = []
## Same pool keyed by card id. Startup load and get_tile_card_by_id share this index.
var _tile_cards_by_id: Dictionary = {}


func _ready() -> void:
	_load_tile_cards_from_directory(CARDS_DIR)
	if tile_cards_pool.is_empty():
		push_error("No tile cards loaded into pool from " + CARDS_DIR)
	_sort_tile_cards_pool()


func get_tile_card_by_id(card_id: String) -> TileCard:
	return _tile_cards_by_id.get(card_id) as TileCard


## Every card this run can draw: the whole pool minus cards the chef never sees (Forager).
## Card picks, the auto-granted card, the merchant and mid-run random cards draw from this.
func get_draw_pool() -> Array[TileCard]:
	return GameManager.chef.filter_pool(tile_cards_pool)


## Recursively load every .tres TileCard under resources/cards, skipping duplicate ids.
## The folder walk is ResourceDirectory, which works in exported builds.
func _load_tile_cards_from_directory(dir_path: String) -> void:
	for resource_path: String in ResourceDirectory.tres_paths(dir_path):
		var card := ResourceLoader.load(resource_path) as TileCard
		if card == null:
			push_error("Failed to load card: " + resource_path)
			continue

		if _tile_cards_by_id.has(card.id):
			continue

		tile_cards_pool.append(card)
		_tile_cards_by_id[card.id] = card


func _sort_tile_cards_pool() -> void:
	tile_cards_pool.sort_custom(func(a: TileCard, b: TileCard) -> bool:
		return a.id < b.id
	)
