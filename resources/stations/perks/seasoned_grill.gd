extends StationPerk

## Seasoned Grill (for now): every Beef card is named Wagyu Beef while this perk is owned
## (card_name), and the Beef on every Station gets output_scale (x2 Flavour) while the Grilling
## Station's setup is met. target_card_ids names the Beef.
const BEEF_ID := "beef"
const WAGYU_NAME := "Wagyu Beef"


func output_scale_elsewhere(seg: int, _card_seg: int, tile: BoardCell, card: TileCard) -> float:
	return output_scale_on_station(seg, tile, card)


func card_name(card_id: String) -> String:
	return WAGYU_NAME if card_id == BEEF_ID else ""
