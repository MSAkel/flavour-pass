extends RunStateOwner

## Run perks (Fresh Board Each Day, design: the "Agreed plan" tab of the project doc "Fresh Board Each
## Day"). After an event Day (EventManager.EVENT_ROUNDS) the reward screen offers OFFER_SIZE perks and
## the player keeps 1 (a chef who takes every Station pick, Chef de Cuisine, keeps both).
##
## The pool: the global perks below, plus the old Station level 3 and level 6 picks, each still tied
## to its Station type: it works on every Station of that type while its setup is met
## (StationManager.get_active_perks). Names are placeholders; numbers untuned.

signal perks_changed
signal offer_changed

const OFFER_SIZE := 2

## Starring a card has a 1 in 3 chance to add 2 stars instead of 1.
const DOUBLE_BATCH := "double_batch"
const DOUBLE_BATCH_CHANCE := 1.0 / 3.0
## Starring a card turns it premium at once, but half the time destroys it and takes one copy out of
## the deck for good.
const ALL_OR_NOTHING := "all_or_nothing"
const ALL_OR_NOTHING_DESTROY_CHANCE := 0.5

const GLOBAL_IDS: Array[String] = [DOUBLE_BATCH, ALL_OR_NOTHING]
const GLOBAL_NAMES := {
	DOUBLE_BATCH: "Double Batch",
	ALL_OR_NOTHING: "All or Nothing",
}
const GLOBAL_TEXTS := {
	DOUBLE_BATCH: "Starring a card has a 1 in 3 chance to add 2 stars instead of 1.",
	ALL_OR_NOTHING: "Starring an Ingredient or Kitchenware turns it premium at once, but half the time it is destroyed instead and leaves your deck for good.",
}
## Station perk ids: "<station type id>:choice:<index>" or "<station type id>:capstone:<index>".
const CHOICE_TAG := "choice"
const CAPSTONE_TAG := "capstone"

var owned_ids: Array[String] = []
var offer_ids: Array[String] = []
var _offers_rolled := 0
var _rolls := 0


func reset_for_new_run() -> void:
	owned_ids.clear()
	offer_ids.clear()
	_offers_rolled = 0
	_rolls = 0
	perks_changed.emit()
	offer_changed.emit()


## True when the reward screen after this Day offers perks: an event Day that is not the run's last.
func offers_after_day(day: int) -> bool:
	return day in EventManager.EVENT_ROUNDS and day < ScoreProgression.RUN_LENGTH_ROUNDS


func has(perk_id: String) -> bool:
	return perk_id in owned_ids


#region Pool

func pool_ids() -> Array[String]:
	var ids: Array[String] = GLOBAL_IDS.duplicate()
	for station_type: StationType in StationManager.get_station_types():
		for i in station_type.choice_options.size():
			ids.append("%s:%s:%d" % [station_type.id, CHOICE_TAG, i])
		for i in station_type.capstone_options.size():
			ids.append("%s:%s:%d" % [station_type.id, CAPSTONE_TAG, i])
	return ids


## The StationPerk behind a Station perk id, or null (a global perk, an unknown id).
static func station_perk(perk_id: String) -> StationPerk:
	var parts := perk_id.split(":")
	if parts.size() != 3:
		return null
	var station_type := StationManager.get_station_type_by_id(parts[0])
	if station_type == null:
		return null
	var options := station_type.choice_options if parts[1] == CHOICE_TAG else station_type.capstone_options
	var index := int(parts[2])
	if index < 0 or index >= options.size():
		return null
	return options[index]


## The Station type a Station perk works on ("" for a global perk).
static func station_type_of(perk_id: String) -> String:
	var parts := perk_id.split(":")
	return parts[0] if parts.size() == 3 else ""


## Owned Station perks that work on Stations of type_id.
func station_perks_for_type(type_id: String) -> Array[StationPerk]:
	var perks: Array[StationPerk] = []
	if type_id.is_empty():
		return perks
	for perk_id: String in owned_ids:
		if station_type_of(perk_id) == type_id:
			var perk := station_perk(perk_id)
			if perk != null:
				perks.append(perk)
	return perks


## Player-facing name: the global name, or the Station perk's name (its text before ":") and type.
static func title(perk_id: String) -> String:
	if GLOBAL_NAMES.has(perk_id):
		return String(GLOBAL_NAMES[perk_id])
	var perk := station_perk(perk_id)
	var station_type := StationManager.get_station_type_by_id(station_type_of(perk_id))
	var type_name := station_type.display_name if station_type != null else ""
	if perk == null:
		return perk_id
	if not perk.description.contains(":"):
		return "%s perk" % type_name
	return "%s (%s)" % [perk.description.get_slice(":", 0).strip_edges(), type_name]


## Player-facing rules text ({tokens} intact).
static func description(perk_id: String) -> String:
	if GLOBAL_TEXTS.has(perk_id):
		return String(GLOBAL_TEXTS[perk_id])
	var perk := station_perk(perk_id)
	if perk == null:
		return ""
	var station_type := StationManager.get_station_type_by_id(station_type_of(perk_id))
	var text := perk.description
	if text.contains(":"):
		text = text.substr(text.find(":") + 1).strip_edges()
	var type_name := station_type.display_name if station_type != null else "Station"
	var plural := type_name + "s" if type_name.ends_with("Station") else type_name + " Stations"
	return "On %s: %s" % [plural, text]

#endregion

#region Offer

## Rolls the reward screen's offer: OFFER_SIZE perks not owned yet.
func roll_offer() -> void:
	_offers_rolled += 1
	var rng := RunRng.create_rng("perk_offer:%d" % _offers_rolled)
	var pool: Array[String] = []
	for perk_id: String in pool_ids():
		if not has(perk_id):
			pool.append(perk_id)
	RunRng.shuffle_with(rng, pool)
	offer_ids = pool.slice(0, OFFER_SIZE)
	offer_changed.emit()


## Keeps offer_ids[index] (every offered perk for a chef who takes every Station pick). -1 skips.
func pick(index: int) -> void:
	if GameManager.chef.takes_every_station_pick():
		for perk_id: String in offer_ids:
			_take(perk_id)
	elif index >= 0 and index < offer_ids.size():
		_take(offer_ids[index])
	offer_ids.clear()
	offer_changed.emit()
	perks_changed.emit()
	for seg in StationManager.get_station_count():
		EventBus.station_state_changed.emit(seg)


func _take(perk_id: String) -> void:
	if not has(perk_id):
		owned_ids.append(perk_id)

#endregion

#region Star perks

## Stars a starring adds with Double Batch (1, or 2 on a 1 in 3 roll).
func stars_for_starring(stars: int) -> int:
	if stars != 1 or not has(DOUBLE_BATCH):
		return stars
	return 2 if _roll() < DOUBLE_BATCH_CHANCE else 1


## All or Nothing: true when it takes over this starring.
func all_or_nothing_applies(card: TileCard) -> bool:
	return has(ALL_OR_NOTHING) and card != null and not (card is MealCard) and not card.is_premium()


## All or Nothing's roll: true when the card is destroyed instead.
func all_or_nothing_destroys() -> bool:
	return _roll() < ALL_OR_NOTHING_DESTROY_CHANCE


func _roll() -> float:
	_rolls += 1
	return RunRng.create_rng("perk_roll:%d" % _rolls).randf()

#endregion

#region Run save

func run_state_key() -> String:
	return "perks"


func capture_run_state() -> Dictionary:
	return {
		"owned": owned_ids.duplicate(),
		"offer": offer_ids.duplicate(),
		"offers_rolled": _offers_rolled,
		"rolls": _rolls,
	}


func apply_run_state(state: Dictionary) -> void:
	owned_ids.assign(state.get("owned", []))
	offer_ids.assign(state.get("offer", []))
	_offers_rolled = int(state.get("offers_rolled", 0))
	_rolls = int(state.get("rolls", 0))
	perks_changed.emit()
	offer_changed.emit()

#endregion
