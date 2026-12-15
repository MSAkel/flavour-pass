extends ChefPerk

## Fishmonger, Catch of the Day: every Ingredient with target_tag is Garnished when it is placed on
## the board (Fresh Board Each Day: the board is new each Day, so the Garnish comes with each play).
## Like every Garnish it waits for that card's next trigger and clears at Day end.
@export var target_tag: StringName = TileCard.TAG_SEAFOOD


func on_card_placed(_state: Dictionary, _tile: BoardCell, card: TileCard) -> void:
	if card.type == TileCard.TileCardType.INGREDIENT and card.has_ingredient_tag(target_tag):
		card.add_garnish()
