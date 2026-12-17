extends StationPerk

## Seasoned Grill (handoff Dec 17 2026, "for now"): while owned, every Beef card is called Wagyu Beef
## and its Flavour output is doubled, on any Station. target_card_ids names Beef so the bots' pick
## counts it; the doubling goes through owned_output_scale, not the per-Station scale.
const BEEF_ID := "beef"
const WAGYU_NAME := "Wagyu Beef"
@export var flavour_scale: float = 2.0


func output_scale_on_station(_seg: int, _tile: BoardCell, _card: TileCard) -> float:
	return 1.0


func owned_output_scale(card: TileCard) -> float:
	if card == null or card.id != BEEF_ID or card.product != TileCard.Product.FLAVOUR:
		return 1.0
	return flavour_scale


func owned_card_name(card: TileCard) -> String:
	return WAGYU_NAME if card != null and card.id == BEEF_ID else ""
