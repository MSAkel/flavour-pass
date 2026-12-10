class_name PendingPack
extends RefCounted

## A Merchant pack that was bought and opened but not yet picked from. Saved with the shop visit, so
## quitting mid-pick reopens the same pack. Empty (inactive) when no pack is open.

## MerchantPacks id of the pack kind. Empty when no pack is open.
var kind_id: String = ""
## Shelf slot the pack was bought from.
var slot: int = -1
## The pack's cards as Merchant card save entries (Merchant._card_to_save / _card_from_save).
var cards: Array[Dictionary] = []


static func create(p_kind_id: String, p_slot: int, p_cards: Array[Dictionary]) -> PendingPack:
	var pack := PendingPack.new()
	pack.kind_id = p_kind_id
	pack.slot = p_slot
	pack.cards = p_cards
	return pack


static func from_dict(data: Dictionary) -> PendingPack:
	var pack := PendingPack.new()
	if data.is_empty():
		return pack
	pack.kind_id = str(data.get("kind", ""))
	pack.slot = int(data.get("slot", -1))
	for entry: Variant in data.get("cards", []) as Array:
		if entry is Dictionary:
			pack.cards.append(entry as Dictionary)
	return pack


func is_active() -> bool:
	return not kind_id.is_empty()


## An inactive pack saves as an empty Dictionary.
func to_dict() -> Dictionary:
	if not is_active():
		return {}
	return {"kind": kind_id, "slot": slot, "cards": cards.duplicate(true)}
