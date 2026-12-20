class_name EventPerks
extends RefCounted

## The event-Day perk pool (user, Dec 15 2026): after each event Day but the last, the perk pick before
## the Night offers PerkManager.OFFER_SIZE of these and the player keeps one (PerkManager, PerkPanel). Some act
## once when taken (Gold, rerolls, locks, upgrades, Station levels, removing a kind), the rest for the
## rest of the run (PerkManager's queries). Three ask the player for a choice after Take
## (needs_choice). Names are placeholders; every number is untuned.

const MEAL_REROLLS := "meal_rerolls"
const MERCHANT_REROLLS := "merchant_rerolls"
const BIG_HAND := "big_hand"
const HELD_HAND := "held_hand"
const MEAL_CHOICE := "meal_choice"
const GOLD := "gold"
const PACK_DISCOUNT := "pack_discount"
const UPGRADE_TWO := "upgrade_two"
const UPGRADE_GAMBLE := "upgrade_gamble"
const STATION_LEVELS := "station_levels"
const SMALL_HAND := "small_hand"
const CULL_KIND := "cull_kind"
const SECOND_CHANCE := "second_chance"
const FRONT_SLOTS := "front_slots"
const BACK_SLOTS := "back_slots"
const LOCKS := "locks"

## The offer pool, in catalog order.
const IDS: Array[String] = [
	MEAL_REROLLS, MERCHANT_REROLLS, BIG_HAND, HELD_HAND, MEAL_CHOICE, GOLD, PACK_DISCOUNT,
	UPGRADE_TWO, UPGRADE_GAMBLE, STATION_LEVELS, SMALL_HAND, CULL_KIND, SECOND_CHANCE,
	FRONT_SLOTS, BACK_SLOTS, LOCKS,
]

const MEAL_REROLL_GAIN := 3
const MERCHANT_REROLL_GAIN := 5
## BIG_HAND: draw this many more each Turn, lose this many Discards a Day. SMALL_HAND the other way.
const HAND_SIZE_STEP := 1
## HELD_HAND: cards left in the hand stay for the next Turn, up to this many in the hand.
const HELD_HAND_LIMIT := 6
const EXTRA_MEAL_CHOICES := 1
const GOLD_GAIN := 20
const PACK_PRICE_CUT := 1
const UPGRADE_PICKS := 2
const GAMBLE_UPGRADES := 4
const GAMBLE_DESTROYS := 2
const STATION_LEVEL_GAIN := 3
const LOCK_GAIN := 2
## FRONT_SLOTS / BACK_SLOTS: the Stations (board rows, top first) that gain a regular spot.
const FRONT_ROWS: Array[int] = [0, 1]
const BACK_ROWS: Array[int] = [2, 3]

const _TITLES := {
	MEAL_REROLLS: "Second Look",
	MERCHANT_REROLLS: "Haggler",
	BIG_HAND: "Full Hands",
	HELD_HAND: "Mise en Place",
	MEAL_CHOICE: "Wider Menu",
	GOLD: "Tip Jar",
	PACK_DISCOUNT: "Bulk Buyer",
	UPGRADE_TWO: "Sharpen Up",
	UPGRADE_GAMBLE: "Trial by Fire",
	STATION_LEVELS: "Promotion",
	SMALL_HAND: "Second Thoughts",
	CULL_KIND: "Menu Cut",
	SECOND_CHANCE: "Overtime",
	FRONT_SLOTS: "Front Counter",
	BACK_SLOTS: "Back Counter",
	LOCKS: "Walk-in Freezer",
}


static func is_event_perk(perk_id: String) -> bool:
	return perk_id in IDS


static func title(perk_id: String) -> String:
	return str(_TITLES.get(perk_id, perk_id))


## Player-facing rules text.
static func description(perk_id: String) -> String:
	var turn := GameTerms.HOUR
	match perk_id:
		MEAL_REROLLS:
			return "Gain %d free %s offer rerolls." % [MEAL_REROLL_GAIN, GameTerms.MEAL]
		MERCHANT_REROLLS:
			return "Gain %d free Merchant rerolls." % MERCHANT_REROLL_GAIN
		BIG_HAND:
			return "Draw %d more card each %s, but have %d fewer Discard each Day." % [HAND_SIZE_STEP, turn, HAND_SIZE_STEP]
		HELD_HAND:
			return "Cards you don't play stay in your hand for the next %s. You can hold at most %d cards." % [turn, HELD_HAND_LIMIT]
		MEAL_CHOICE:
			return "Prep offers %d more %s to choose from." % [EXTRA_MEAL_CHOICES, GameTerms.MEAL]
		GOLD:
			return "Gain %d %s." % [GOLD_GAIN, GameTerms.GOLD]
		PACK_DISCOUNT:
			return "Packs cost %d %s less." % [PACK_PRICE_CUT, GameTerms.GOLD]
		UPGRADE_TWO:
			return "Upgrade %d cards in your deck of your choice." % UPGRADE_PICKS
		UPGRADE_GAMBLE:
			return "Upgrade %d random cards in your deck, then destroy %d other random cards." % [GAMBLE_UPGRADES, GAMBLE_DESTROYS]
		STATION_LEVELS:
			return "A Station type of your choice gains %d levels." % STATION_LEVEL_GAIN
		SMALL_HAND:
			return "Have %d more Discard each Day, but draw %d fewer card each %s." % [HAND_SIZE_STEP, HAND_SIZE_STEP, turn]
		CULL_KIND:
			return "Destroy every Ingredient of one kind of your choice in your deck."
		SECOND_CHANCE:
			return "Once: if a Day ends short of its goal, play one more %s." % turn
		FRONT_SLOTS:
			return "The first two Stations gain a regular spot."
		BACK_SLOTS:
			return "The last two Stations gain a regular spot."
		LOCKS:
			return "Lock up to %d more cards every Night." % LOCK_GAIN
	return ""


## True for the perks that ask the player for a choice once taken (PerkManager.pending_choice).
static func needs_choice(perk_id: String) -> bool:
	return perk_id in [UPGRADE_TWO, STATION_LEVELS, CULL_KIND]


## Player-facing name of an Ingredient kind tag ("vegetable" -> "Vegetable").
static func kind_name(kind: StringName) -> String:
	return String(kind).capitalize()
