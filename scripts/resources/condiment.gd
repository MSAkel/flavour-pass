class_name Condiment
extends Resource

## One merchant condiment. Belt slots and shop stock hold these, not hand cards.

enum EffectType {
	GOLD_DROP,
	CONDIMENT_PACK,
	GARNISH,
	ECHO,
	WARD,
	NEXT_TRIGGER_ENERGY,
	MINT_SIP,
	NEXT_TRIGGER_MULT,
	## Bin It (resources/bin_it): destroys a board card. Not a condiment in the catalog.
	BIN_IT,
	## Star Anise: the seated Ingredient or Kitchenware is upgraded.
	UPGRADE,
	DUPLICATE_ORDER,
	SWAP_SPOTS,
	## Tip: effect_value Gold for each different Meal on the board.
	GOLD_PER_UNIQUE_MEAL,
	## Move Card: a seated card moves to an empty spot it can go on.
	MOVE_CARD,
}

enum TargetKind {
	NONE,
	TILE,
	TWO_TILE,
}

@export var id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var icon: Texture2D
@export var liquid_color: Color = Color(0.55, 0.82, 0.95, 1.0)
@export var base_price: int = 4
@export var effect_type: EffectType = EffectType.GOLD_DROP
@export var effect_value: float = 0.0
@export var target_kind: TargetKind = TargetKind.NONE


func get_shop_price() -> int:
	return maxi(1, base_price)


## Gold paid when sold from its Sell button. Half the base price, like technique.
func get_sell_value() -> int:
	return maxi(1, floori(base_price / 2.0))


func needs_tile_target() -> bool:
	return target_kind == TargetKind.TILE or target_kind == TargetKind.TWO_TILE


func needs_two_tile_target() -> bool:
	return target_kind == TargetKind.TWO_TILE


## Gold a GOLD_PER_UNIQUE_MEAL condiment (Tip) would pay if used on the board as it stands.
func get_unique_meal_gold() -> int:
	return int(effect_value) * EconomyManager.count_unique_board_meals()


## Name and description for hover tooltips, with glossary tokens resolved. Tip also shows what it
## would pay right now.
func get_tooltip_text() -> String:
	var text := "%s\n%s" % [display_name, CardKeywordGlossary.to_plain(description)]
	if effect_type == EffectType.GOLD_PER_UNIQUE_MEAL:
		text += "\n(current: %s)" % MerchantShopStyling.format_price(get_unique_meal_gold())
	return text


func get_fuse_summary() -> String:
	return CardKeywordGlossary.to_plain(_get_fuse_summary_source())


func _get_fuse_summary_source() -> String:
	match effect_type:
		EffectType.GARNISH:
			return "{garnish} (condiment)"
		EffectType.ECHO:
			return "Echo · next {trigger}"
		EffectType.WARD:
			return "Ward · next {destroy}"
		EffectType.NEXT_TRIGGER_ENERGY:
			return "+%d {flavour} · next {trigger}" % int(effect_value)
		EffectType.NEXT_TRIGGER_MULT:
			return "+%d {mult} · next {trigger}" % int(round(effect_value))
		EffectType.MINT_SIP:
			return "Mint Sip"
		EffectType.BIN_IT:
			return "{destroy} seated card"
		EffectType.UPGRADE:
			return "Seated card is upgraded"
		EffectType.DUPLICATE_ORDER:
			return "Copy seated card into your deck"
		EffectType.SWAP_SPOTS:
			return "Swap two seated cards"
		EffectType.MOVE_CARD:
			return "Move a seated card to an empty spot"
		_:
			return display_name
