class_name TutorialHints
extends RefCounted

## Every tutorial hint: copy, where it points, and when it may appear.
## Ids are saved in the player's tutorial progress, so never rename a shipped id.
##
## Body text uses glossary tokens ({flavour}, {mult}, ...) and **double asterisks** for highlights.

const _CondimentManagerScript := preload("res://scripts/autoload/condiment_manager.gd")
const _StationManagerScript := preload("res://scripts/autoload/station_manager.gd")
## Example type for the basics. Its requirements are read from it so the copy stays true.

## Which screen must be up before the hint can show. Hints wait in the queue until it is.
enum Context {
	## A Service Turn: board idle (hand up, no panel open, nothing resolving or being dragged), Prep over.
	HOUR,
	CARD_PICK,
	MERCHANT,
	## The Station level 3 and 6 perk pick (StationPerkPick).
	PERK_PICK,
	## Whichever of HOUR, CARD_PICK or MERCHANT is up. For hints about a card that can turn up anywhere.
	ANY_CARD_SCREEN,
	## Prep's Meal offer is open.
	MEAL_OFFER,
	## Prep, after the Meal offer: the hand is up and cards can be placed.
	PREP,
	## The event-Day perk pick (PerkPanel).
	EVENT_PERK_PICK,
	## The Night (NightPanel): locks and free Station levels. The board stays in view.
	NIGHT,
}

const CATEGORY_BASICS := "Basics"
const CATEGORY_CARDS := "Cards"
const CATEGORY_MERCHANT := "Merchant"
const CATEGORY_KITCHEN := "Stations"
const CATEGORY_EVENTS := "Events"
## Archive order.
const CATEGORIES: Array[String] = [
	CATEGORY_BASICS,
	CATEGORY_CARDS,
	CATEGORY_MERCHANT,
	CATEGORY_KITCHEN,
	CATEGORY_EVENTS,
]

const PRIORITY_CHAIN := 100
const PRIORITY_URGENT := 90
const PRIORITY_PANEL := 80
const PRIORITY_NORMAL := 50

const HIGHLIGHT_COLOR := Color("#ffd166")
## Lighter than the card glossary green so keywords read on the dark callout.
const KEYWORD_COLOR := Color("#6fdc9c")

## Multi-step sequences. Requesting the chain id queues its first unseen step.
const CHAINS := {
	&"basics": [
		&"basics_welcome",
		&"basics_hand",
		&"basics_place",
		&"basics_stations",
	],
	&"merchant": [
		&"merchant_intro",
		&"merchant_condiments",
		&"merchant_lock",
		&"merchant_reroll",
		&"merchant_leave",
	],
}

## Body holds a %d for the free rerolls per Day, filled in by TutorialManager.get_body. The card
## pick tips (this one and "New card") were removed with the end-of-Day card pick, so no tip has
## this id now.
const REROLL_HINT := &"card_pick_reroll"

## Basics tips outside the chain. They wait until Turns have resolved (TutorialManager), so the
## first Prep and Turn aren't buried in text. "Skip tutorial" marks them seen too.
const BASICS_LATER: Array[StringName] = [&"basics_score", &"basics_hour_end"]

static var _defs: Dictionary = {}
static var _order: Array[StringName] = []
static var _highlight_regex: RegEx = null


static func _static_init() -> void:
	# Basics: first run. Prep and Turn 1 first, the rest once Turns have resolved.
	# The Prep and Night panels explain themselves, so no tip repeats them.
	_add(&"basics_welcome", CATEGORY_BASICS, "Welcome to the kitchen!",
		"Each Day has **Prep**, **Service** and the **Night**. First, pick a **%s** to cook. It's yours for the whole run." % GameTerms.MEAL,
		Context.MEAL_OFFER, [&"meal_offer_cards"], PRIORITY_CHAIN)
	_add(&"basics_hand", CATEGORY_BASICS, "Your hand",
		"**%ss** make {flavour}. **%s** boosts them." % [GameTerms.INGREDIENT, GameTerms.KITCHENWARE],
		Context.PREP, [&"hand", &"deck_pile"], PRIORITY_CHAIN)
	_add(&"basics_place", CATEGORY_BASICS, "Place cards",
		"Drag cards onto the board. Your **%s** goes on a **%s**, and costs no play." % [
			GameTerms.MEAL, GameTerms.MEAL_SLOT.to_lower(),
		],
		Context.PREP, [&"board_spot", &"meal_slot", &"hand"], PRIORITY_CHAIN, &"card_played")
	_add(&"basics_stations", CATEGORY_BASICS, "Stations",
		"Each row is a **Station**: **6 spots** for %ss and %s, **2** for %ss. One Station cooks each Turn, top to bottom." % [
			GameTerms.INGREDIENT, GameTerms.KITCHENWARE.to_lower(), GameTerms.MEAL,
		],
		Context.HOUR, [&"board_station"], PRIORITY_CHAIN)
	_add(&"basics_score", CATEGORY_BASICS, "Turn %s" % GameTerms.RATING,
		"Cards add {flavour} and {mult}. **{flavour} × {mult}** is the Turn's **%s**. Reach the Day's goal to clear the Day." % GameTerms.RATING,
		Context.HOUR, [&"day_score"], PRIORITY_NORMAL)
	_add(&"basics_hour_end", CATEGORY_BASICS, "Ending the Turn",
		"You get **%d plays** a Turn, or end it early. Cards left in your hand are discarded." % DeckManager.PLAYS_PER_HOUR,
		Context.HOUR, [&"hand"], PRIORITY_NORMAL)

	# Cards.
	_add(&"overplay", CATEGORY_CARDS, "Upgrades",
		"Play a copy of a card onto it on the board to **upgrade** it for the run. The copy is used up. A different card on a taken %s sends the old one to the **discard pile**." % [
			GameTerms.SPOT.to_lower(),
		],
		Context.HOUR, [&"hand"], PRIORITY_NORMAL)

	# Merchant.
	_add(&"merchant_intro", CATEGORY_MERCHANT, "The Merchant",
		"Spend **%s** on cards and **%s** between Days. Bought cards shuffle into your deck." % [GameTerms.GOLD, GameTerms.TECHNIQUES],
		Context.MERCHANT, [&"merchant_cards"], PRIORITY_PANEL)
	_add(&"merchant_condiments", CATEGORY_MERCHANT, GameTerms.CONDIMENTS,
		"**%s** are one-use boosts. Carry up to **%d**." % [
			GameTerms.CONDIMENTS, _CondimentManagerScript.BELT_SIZE,
		],
		Context.MERCHANT, [&"merchant_condiments"], PRIORITY_PANEL)
	_add(&"merchant_lock", CATEGORY_MERCHANT, "Locking",
		"**Lock** an item to keep it for your next visit.",
		Context.MERCHANT, [&"merchant_cards"], PRIORITY_PANEL)
	_add(&"merchant_reroll", CATEGORY_MERCHANT, "Restock",
		"**Reroll** the shelf for %s." % GameTerms.GOLD,
		Context.MERCHANT, [&"merchant_reroll"], PRIORITY_PANEL)
	_add(&"merchant_leave", CATEGORY_MERCHANT, "Next Day",
		"Leave to start the next Day.",
		Context.MERCHANT, [&"merchant_leave"], PRIORITY_PANEL)
	_add(&"technique", CATEGORY_MERCHANT, GameTerms.TECHNIQUES,
		"**%s** sit beside a Station. Drag a %s to swap Stations. Click one to **sell** it." % [
			GameTerms.TECHNIQUES, GameTerms.TECHNIQUE,
		],
		Context.HOUR, [&"technique_slot"], PRIORITY_NORMAL)
	_add(&"condiments", CATEGORY_MERCHANT, "Using %s" % GameTerms.CONDIMENTS,
		"**Drag** a Condiment out to use it. Some need a target. Click one to **sell** it.",
		Context.HOUR, [&"condiment_belt"], PRIORITY_NORMAL)
	_add(&"bin_it", CATEGORY_MERCHANT, "Bin It",
		"**Drag** a **Bin It** onto a card on the board to {destroy} it. You start with **%d**. The Merchant always sells more." % _CondimentManagerScript.BIN_IT_START_COUNT,
		Context.HOUR, [&"condiment_belt"], PRIORITY_NORMAL)

	# Stations.
	_add(&"station_type", CATEGORY_KITCHEN, "Station type",
		"A Station's type decides which **Meals** it takes: only Meals at home there can go on its Meal slots. Once its setup is met, its level perk works. Hover its badge to see the setup.",
		Context.HOUR, [&"typed_station"], PRIORITY_NORMAL)
	# Shown at the Night, where the free levels are given (user, Dec 18 2026). The id is the old
	# Service tip's, so a profile that saw that one skips this until its tips are reset.
	_add(&"station_level", CATEGORY_KITCHEN, "Station level",
		"Every night, you gain %d levels to spend on your stations, %d level per station" % [
			_StationManagerScript.FREE_LEVELS_PER_NIGHT, _StationManagerScript.FREE_LEVELS_PER_STATION_PER_NIGHT,
		],
		Context.NIGHT, [&"night_stations"], PRIORITY_NORMAL)
	_add(&"station_perk", CATEGORY_KITCHEN, "Perks",
		"A Station type reached level %d or %d: pick a **perk**. It lasts the whole run and works on every Station of that type while its setup is met." % [_StationManagerScript.CHOICE_LEVEL, _StationManagerScript.CAPSTONE_LEVEL],
		Context.PERK_PICK, [], PRIORITY_PANEL)
	_add(&"event_perk", CATEGORY_EVENTS, "Event rewards",
		"You got through an **event** Day: keep one of these perks. Some pay out at once, the rest last the whole run.",
		Context.EVENT_PERK_PICK, [], PRIORITY_PANEL)

	# Events.
	_add(&"event_preview", CATEGORY_EVENTS, "Events",
		"Some Days bring an **event** that changes the rules. Hover here to preview the next one.",
		Context.HOUR, [&"event_icon"], PRIORITY_NORMAL)
	_add(&"event_active", CATEGORY_EVENTS, "Event active",
		"Today's **event** lasts until the Day ends. Hover to check it.",
		Context.HOUR, [&"event_icon"], PRIORITY_URGENT)


static func _add(
	id: StringName,
	category: String,
	title: String,
	body: String,
	context: Context,
	anchors: Array[StringName],
	priority: int,
	action_signal: StringName = &""
) -> void:
	_defs[id] = {
		"id": id,
		"category": category,
		"title": title,
		"body": body,
		"context": context,
		"anchors": anchors,
		"priority": priority,
		## Empty: click to continue. Otherwise the EventBus signal that completes the step.
		"action_signal": action_signal,
	}
	_order.append(id)


static func has(id: StringName) -> bool:
	return _defs.has(id)


static func get_def(id: StringName) -> Dictionary:
	return _defs.get(id, {})


static func all_ids() -> Array[StringName]:
	return _order


static func chain_of(id: StringName) -> StringName:
	for chain_id: StringName in CHAINS:
		if id in CHAINS[chain_id]:
			return chain_id
	return &""


static func chain_steps(chain_id: StringName) -> Array:
	return CHAINS.get(chain_id, [])


## Keyword tokens and **highlights** become RichTextLabel markup.
static func to_bbcode(text: String) -> String:
	if _highlight_regex == null:
		_highlight_regex = RegEx.create_from_string("\\*\\*(.+?)\\*\\*")
	var bbcode := CardKeywordGlossary.to_bbcode(text, KEYWORD_COLOR)
	return _highlight_regex.sub(bbcode, "[color=#%s]$1[/color]" % HIGHLIGHT_COLOR.to_html(false), true)


## Plain text for places without BBCode.
static func to_plain(text: String) -> String:
	return CardKeywordGlossary.to_plain(text).replace("**", "")
