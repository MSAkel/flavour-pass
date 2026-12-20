extends ChefPerk

## Pastry Chef: Ingredients of wildcard_tag (Sweet) can fill any "Any <kind>" slot of a Meal's
## recipe. Named cards are never replaced, and Kitchenware slots are not Ingredient slots.
@export var wildcard_tag: StringName = TileCard.TAG_SWEET


func recipe_wildcard_tag() -> StringName:
	return wildcard_tag
