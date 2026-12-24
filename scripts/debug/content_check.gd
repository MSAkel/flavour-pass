extends Node

## Content sanity check for CI: fails when content a shop depends on loads empty.
## Empty content raises no error. A moved Technique folder once left the catalog empty, the
## merchant's Technique slot vanished, and every other check stayed green.
## Prints [content] lines and exits 1 when any check fails.
##   godot --headless --path . res://scenes/debug/content_check.tscn

var _failures := 0


func _ready() -> void:
	# One frame so the autoloads finish their own setup.
	await get_tree().process_frame
	_check_techniques()
	_check_condiments()
	_check_tile_pool()
	_check_upgraded_descriptions()
	_check_meal_base_rule()
	_check_merchant_shelf()
	_check_chef_rewards()
	_check_unlock_all()
	_check_kit_card_ids()
	_check_stations()
	_check_scene_changes()
	await _check_text_size()
	if _failures > 0:
		print("[content] FAILED: %d check(s)" % _failures)
	else:
		print("[content] all checks passed")
	get_tree().quit(1 if _failures > 0 else 0)


func _check(check_name: String, passed: bool, detail: String) -> void:
	if passed:
		print("[content] PASS %s: %s" % [check_name, detail])
		return
	_failures += 1
	print("[content] FAIL %s: %s" % [check_name, detail])
	# Also an ERROR: line, which godot_checks.sh's log scan treats as a failure.
	push_error("Content check failed: %s (%s)" % [check_name, detail])


## Every card id in a Station kit or a chef's kit_swaps must name a real card. An unknown id is
## skipped without an error when a deck is built, so a renamed card (meat -> beef) went unnoticed.
func _check_kit_card_ids() -> void:
	var problems: Array[String] = []
	for kit: StationKit in ChefRegistry.get_station_kits():
		for card_id: String in kit.cards:
			if not _is_known_kit_entry(card_id):
				problems.append("%s kit: %s" % [kit.station_id, card_id])
	for chef: ChefDefinition in ChefRegistry.get_all_chefs():
		for swap: String in chef.kit_swaps:
			var halves := swap.split("=")
			if halves.size() != 2 or not _is_known_kit_entry(halves[1].strip_edges()):
				problems.append("%s kit_swaps: %s" % [chef.id, swap])
	_check("Kit card ids", problems.is_empty(),
		"every kit and kit swap names a real card" if problems.is_empty() else ", ".join(problems))


## Every scene change goes through ScenePaths.go_to, which frees the old scene as it leaves the tree.
func _check_scene_changes() -> void:
	var problems: Array[String] = []
	var regex := RegEx.create_from_string("change_scene_to_\\w+(\\.call_deferred)?\\(|reload_current_scene")
	var folders: Array[String] = ["res://scenes", "res://scripts", "res://resources"]
	var scripts_seen := 0
	while not folders.is_empty():
		var folder: String = folders.pop_back()
		for sub_folder: String in DirAccess.get_directories_at(folder):
			folders.append(folder.path_join(sub_folder))
		for file: String in DirAccess.get_files_at(folder):
			var path := folder.path_join(file)
			if file.get_extension() != "gd" or path in ["res://scripts/scene_paths.gd", "res://scripts/debug/content_check.gd"]:
				continue
			scripts_seen += 1
			if regex.search(FileAccess.get_file_as_string(path)) != null:
				problems.append(path)
	if scripts_seen == 0:
		problems.append("no scripts found")
	_check("Scene changes", problems.is_empty(),
		"all go through ScenePaths.go_to" if problems.is_empty() else "use ScenePaths.go_to in " + ", ".join(problems))


## Stations PR 1: every Station type has a default perk and a setup that names real cards, Bin It
## loads, and Throw Out is no longer a condiment.
func _check_stations() -> void:
	var problems: Array[String] = []
	for station_type: StationType in StationManager.get_station_types():
		if station_type.home_families.is_empty():
			problems.append("%s has no home families" % station_type.id)
		for family: int in station_type.home_families:
			if family == MealCard.Family.GRAIN or family <= MealCard.Family.NONE or family > MealCard.Family.GRAIN:
				problems.append("%s lists family %d (Grain Meals go on every Station)" % [station_type.id, family])
		for card_id: String in station_type.required_card_ids:
			if CardCatalog.get_tile_card_by_id(card_id) == null:
				problems.append("%s needs unknown card %s" % [station_type.id, card_id])
		if station_type.get_requirements().is_empty():
			problems.append("%s has no setup" % station_type.id)
	if CondimentManager.bin_it == null:
		problems.append("Bin It did not load")
	if CondimentCatalog.get_by_id("throw_out") != null:
		problems.append("Throw Out is still a condiment")
	_check("Stations", problems.is_empty(),
		"%d Station types with home families, Bin It loaded" % StationManager.get_station_types().size()
		if problems.is_empty() else ", ".join(problems))


func _is_known_kit_entry(card_id: String) -> bool:
	if card_id.begins_with(ChefDefinition.RANDOM_PREFIX):
		return true
	return CardCatalog.get_tile_card_by_id(card_id) != null


func _check_techniques() -> void:
	var count := TechniqueCatalog.get_all().size()
	_check("Technique catalog", count > 0, "%d Techniques loaded" % count)


func _check_condiments() -> void:
	var count := CondimentCatalog.get_all().size()
	_check("Condiment catalog", count > 0, "%d condiments loaded" % count)


## The merchant, card picks and packs draw from these. A type with no cards hides its pack.
func _check_tile_pool() -> void:
	var counts := {
		TileCard.TileCardType.INGREDIENT: 0,
		TileCard.TileCardType.KITCHENWARE: 0,
		TileCard.TileCardType.MEAL: 0,
	}
	for tile_card in CardCatalog.tile_cards_pool:
		if counts.has(tile_card.type):
			counts[tile_card.type] += 1
	var detail := "%d Ingredients, %d Kitchenware, %d Meals" % [
		counts[TileCard.TileCardType.INGREDIENT],
		counts[TileCard.TileCardType.KITCHENWARE],
		counts[TileCard.TileCardType.MEAL],
	]
	var all_present := true
	for type_count: int in counts.values():
		all_present = all_present and type_count > 0
	_check("Tile card pool", all_present, detail)


## Every Kitchenware needs its own upgraded text: without one, an upgraded card shows its regular text.
func _check_upgraded_descriptions() -> void:
	var missing: Array[String] = []
	for tile_card in CardCatalog.tile_cards_pool:
		if tile_card.type != TileCard.TileCardType.KITCHENWARE:
			continue
		var upgraded_card := tile_card.duplicate(true) as TileCard
		upgraded_card.upgraded = true
		if upgraded_card.get_description_text() == tile_card.get_description_text():
			missing.append(tile_card.id)
	_check("Upgraded Kitchenware text", missing.is_empty(), "missing: %s" % ", ".join(missing) if missing else "all set")


## Meal base rule (Nov 2026): no base Flavour, base Mult = +1 per named Ingredient in the recipe.
## Crème Brûlée (+7 Mult) and Grilled Steak (+45 Flavour) are the authored exceptions.
const MEAL_BASE_EXCEPTIONS := {"creme_brulee": 7, "grilled_steak": 45}


func _check_meal_base_rule() -> void:
	var wrong: PackedStringArray = []
	var meals := 0
	for tile_card in CardCatalog.tile_cards_pool:
		var meal := tile_card as MealCard
		if meal == null:
			continue
		meals += 1
		var expected: int = MEAL_BASE_EXCEPTIONS.get(meal.id, meal.recipe_required_card_ids.size())
		if meal.base_production_amount != expected:
			wrong.append("%s %d (want %d)" % [meal.id, meal.base_production_amount, expected])
	var detail := "%d Meals follow it" % meals if wrong.is_empty() else ", ".join(wrong)
	_check("Meal base Mult rule", wrong.is_empty(), detail)


## The exact symptom: the merchant fills its shelf, has a Technique to offer, and a Chef's Notebook can open.
func _check_merchant_shelf() -> void:
	var stock := Merchant.draw_shelf_stock(0)
	_check("Merchant shelf", stock.size() == Merchant.shelf_card_count(), "%d drawn" % stock.size())
	var techniques := TechniqueCatalog.draw(1, RandomNumberGenerator.new())
	_check("Merchant Technique stock", techniques.size() == 1, "%d drawn" % techniques.size())
	var notebook := MerchantPacks.draw_contents(MerchantPacks.Kind.TECHNIQUES, 0, 0)
	_check(
		"Chef's Notebook contents",
		notebook.size() == MerchantPacks.CARD_COUNT,
		"%d of %d Techniques" % [notebook.size(), MerchantPacks.CARD_COUNT]
	)


## Chef level rewards (ChefProgression): every written signature card exists and every reward
## level is a real chef level. The debug placeholder set is checked too, so the
## page it builds stays valid.
func _check_chef_rewards() -> void:
	for placeholders: int in [0, 1]:
		ChefProgression.placeholders_override = placeholders
		ChefProgression.reload_data()
		var problems: Array[String] = []
		var rewards := 0
		for chef: ChefDefinition in ChefRegistry.get_all_chefs():
			# Rewards not written yet (empty card id, text or name) show as locked slots.
			for entry: ChefSignatureCard in ChefProgression.get_signature_cards(chef.id):
				if not entry.card_id.is_empty():
					rewards += 1
					if CardCatalog.get_tile_card_by_id(entry.card_id) == null:
						problems.append("%s: no card %s" % [chef.id, entry.card_id])
				_check_reward_level(problems, chef.id, entry.level)
			for part: ChefBioPart in ChefProgression.get_bio_parts(chef.id):
				if not part.text.is_empty():
					rewards += 1
				_check_reward_level(problems, chef.id, part.level)
			var outfit := ChefProgression.get_outfit(chef.id)
			if not outfit.name.is_empty():
				rewards += 1
			_check_reward_level(problems, chef.id, outfit.level)
		var label := "Chef rewards (placeholder)" if placeholders == 1 else "Chef rewards"
		_check(label, problems.is_empty(), "%d rewards" % rewards if problems.is_empty() else "; ".join(problems))
	ChefProgression.placeholders_override = -1
	ChefProgression.reload_data()


func _check_reward_level(problems: Array[String], chef_id: String, level: int) -> void:
	if level < 2 or level > ChefProgression.MAX_LEVEL:
		problems.append("%s: reward at chef level %d" % [chef_id, level])


## Unlock all (ProfileManager) must open every lock the game has: chef rewards, Meal Story and Fun
## facts, "???" Meals and difficulty levels. A new lock that skips is_unlock_all() should get a line here.
func _check_unlock_all() -> void:
	var problems: Array[String] = []
	ProfileManager.unlock_all_override = 1
	if ChefProgression.reward_level_for_xp(0) != ChefProgression.MAX_LEVEL:
		problems.append("chef rewards stay at level %d" % ChefProgression.reward_level_for_xp(0))
	var meal_id := ""
	for card: TileCard in CardCatalog.tile_cards_pool:
		if card is MealCard:
			meal_id = card.id
			break
	var meal := CollectionStats.get_meal_stats(meal_id)
	for key: String in ["story", "facts", "discovered"]:
		if not bool(meal[key]):
			problems.append("Meal %s stays locked" % key)
	var last_difficulty := Difficulty.get_all_levels().size() - 1
	for chef: ChefDefinition in ChefRegistry.get_all_chefs():
		if not ChefProgression.is_difficulty_unlocked(chef.id, last_difficulty):
			problems.append("difficulty Level %d stays locked for %s" % [last_difficulty + 1, chef.id])
		if not ChefProgression.is_chef_unlocked(chef.id):
			problems.append("chef %s stays locked" % chef.id)
	for key: String in ContentUnlocks.RUN_END_UNLOCKS:
		var item := UnlockedItem.from_key(key)
		if item == null or not ContentUnlocks.is_unlocked(item):
			problems.append("%s stays locked" % key)
		elif item.kind == UnlockedItem.KIND_TECHNIQUE and TechniqueCatalog.get_by_id(item.id) == null:
			problems.append("%s names no Technique" % key)
	ProfileManager.unlock_all_override = 0
	if ChefProgression.reward_level_for_xp(0) != 1:
		problems.append("chef rewards unlocked without the flag")
	for chef: ChefDefinition in ChefRegistry.get_all_chefs():
		if not ChefProgression.is_difficulty_unlocked(chef.id, 0):
			problems.append("difficulty Level 1 locked for %s" % chef.id)
	ProfileManager.unlock_all_override = -1
	_check("Unlock all", problems.is_empty(), "every lock opens" if problems.is_empty() else "; ".join(problems))
	_check_chef_unlocks()


## Every chef has an unlock rule, the condition texts exist, and the rules unlock what they say.
## Headless runs never read or write the profile's stats, so stored unlocks are empty here and only
## the open-from-start chefs may be open.
func _check_chef_unlocks() -> void:
	var problems: Array[String] = []
	var all_ids: Array[String] = []
	ProfileManager.unlock_all_override = 0
	for chef: ChefDefinition in ChefRegistry.get_all_chefs():
		all_ids.append(chef.id)
		if not ChefProgression.chef_unlocks().has(chef.id):
			problems.append("%s has no unlock rule" % chef.id)
			continue
		var open := ChefProgression.is_chef_open_from_start(chef.id)
		if open != (chef.id == "sous_chef"):
			problems.append("%s open from start: %s" % [chef.id, open])
		if ChefProgression.is_chef_unlocked(chef.id) != open:
			problems.append("%s unlocked without a win" % chef.id)
		if not open and ChefProgression.get_unlock_condition_text(chef.id).is_empty():
			problems.append("%s has no condition text" % chef.id)
		var rule: ChefUnlockRule = ChefProgression.chef_unlocks()[chef.id]
		if not rule.station_id.is_empty() and StationManager.get_station_type_by_id(rule.station_id) == null:
			problems.append("%s needs unknown Station %s" % [chef.id, rule.station_id])
	ProfileManager.unlock_all_override = -1
	for chef_id: String in ChefProgression.chef_unlocks():
		if chef_id not in all_ids:
			problems.append("unlock rule for unknown chef %s" % chef_id)
	var by_bar := ChefProgression.check_chef_unlocks(ChefWinInfo.create(["bar_station", "pastry_station"] as Array[String], 100), ["sous_chef"])
	by_bar.sort()
	if by_bar != (["pastry_chef", "restaurateur", "sommelier"] as Array[String]):
		problems.append("a Bar + Pastry win with 100 Gold unlocks %s" % [by_bar])
	var others := all_ids.filter(func(id: String) -> bool: return id != "chef_de_cuisine")
	var won_others: Array[String] = []
	won_others.assign(others)
	if "chef_de_cuisine" not in ChefProgression.check_chef_unlocks(ChefWinInfo.new(), won_others):
		problems.append("winning with every other chef doesn't unlock the Chef de Cuisine")
	won_others.erase("restaurateur")
	if "chef_de_cuisine" in ChefProgression.check_chef_unlocks(ChefWinInfo.new(), won_others):
		problems.append("the Chef de Cuisine unlocks without a Restaurateur win")
	_check("Chef unlocks", problems.is_empty(), "%d chefs have rules" % all_ids.size() if problems.is_empty() else "; ".join(problems))


## Text size rules (UiText): 18 body and 14 minimum at 100%, the Text size setting scales the theme,
## scene overrides and code sizes and puts them back, the 1280x800 defaults, and no shipped scene
## sets a font size under 14.
func _check_text_size() -> void:
	var theme := ThemeDB.get_project_theme()
	var start_scale := UiText.get_scale()
	UiText.apply_scale(1.0)
	var problems: Array[String] = []
	if theme.get_font_size(&"font_size", &"Label") != UiText.BODY_SIZE:
		problems.append("theme Label is %d" % theme.get_font_size(&"font_size", &"Label"))
	if theme.get_font_size(&"font_size", &"SmallLabel") != UiText.MIN_SIZE:
		problems.append("theme SmallLabel is %d" % theme.get_font_size(&"font_size", &"SmallLabel"))
	var scene_label := Label.new()
	scene_label.add_theme_font_size_override(&"font_size", 30)
	var code_label := Label.new()
	add_child(scene_label)
	add_child(code_label)
	UiText.set_font_size(code_label, &"font_size", 20)
	UiText.apply_scale(1.25)
	await get_tree().process_frame
	var scaled := [theme.get_font_size(&"font_size", &"Label"), scene_label.get_theme_font_size(&"font_size"),
		code_label.get_theme_font_size(&"font_size"), UiText.size(UiText.MIN_SIZE)]
	if scaled != [23, 38, 25, 18]:
		problems.append("at 125%% theme, scene, code, size(14) are %s, want [23, 38, 25, 18]" % str(scaled))
	UiText.apply_scale(1.0)
	var restored := [theme.get_font_size(&"font_size", &"Label"), scene_label.get_theme_font_size(&"font_size"),
		code_label.get_theme_font_size(&"font_size")]
	if restored != [18, 30, 20]:
		problems.append("back at 100%% they are %s" % str(restored))
	scene_label.queue_free()
	code_label.queue_free()
	UiText.apply_scale(start_scale)
	if not is_equal_approx(GameSettings.default_text_scale_for(Vector2i(1280, 800)), 1.25):
		problems.append("a 1280x800 screen does not default to 125%")
	if not is_equal_approx(GameSettings.default_text_scale_for(Vector2i(1920, 1080)), 1.0):
		problems.append("a 1920x1080 screen does not default to 100%")
	if GameSettings.snap_resolution_to_preset(Vector2i(1280, 800)) != Vector2i(1280, 800):
		problems.append("1280x800 does not snap to its own preset")
	if not GameSettings.FRAME_RATE_LIMITS.has(40) or GameSettings.DEFAULT_FRAME_RATE_LIMIT != 60:
		problems.append("frame rate options lost 40 FPS or the 60 default")
	var small := _scene_font_sizes_below(UiText.MIN_SIZE)
	if not small.is_empty():
		problems.append("scene font sizes under %d: %s" % [UiText.MIN_SIZE, ", ".join(small.slice(0, 5))])
	_check("Text size", problems.is_empty(), "18/14 rules, live 125%, Deck defaults" if problems.is_empty() else "; ".join(problems))


func _scene_font_sizes_below(minimum: int) -> Array[String]:
	var found: Array[String] = []
	var regex := RegEx.create_from_string("theme_override_font_sizes/\\w+ = (\\d+)")
	var dirs: Array[String] = ["res://scenes"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		if dir.contains("/debug") or dir.contains("developer_menu"):
			continue
		for sub in DirAccess.get_directories_at(dir):
			dirs.append(dir.path_join(sub))
		for file in DirAccess.get_files_at(dir):
			if not file.ends_with(".tscn"):
				continue
			var path := dir.path_join(file)
			for result in regex.search_all(FileAccess.get_file_as_string(path)):
				if int(result.get_string(1)) < minimum:
					found.append("%s (%s)" % [path.get_file(), result.get_string(1)])
	return found
