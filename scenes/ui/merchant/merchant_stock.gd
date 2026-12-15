class_name MerchantStock
extends RefCounted

## The Merchant's shelf and condiment stock rolls, split out of merchant.gd. Merchant keeps
## static entry points with the same names (Merchant.draw_shelf_stock and so on).


## Cards on the shelf: the base count plus the chef's extra slots (no chef has any right now).
static func shelf_card_count() -> int:
	return Merchant.MERCHANT_SHELF_CARD_COUNT + GameManager.chef.extra_merchant_tile_slots()


## A shelf never shows more than this many cards of one type (user, Nov 24: if two of the 3 share a
## type, the third can't be that type).
const MAX_SHELF_CARDS_PER_KIND := 2


## The shelf type a card counts as for MAX_SHELF_CARDS_PER_KIND.
static func shelf_kind_of(card: Card) -> MerchantPacks.Kind:
	if card is TechniqueCard:
		return MerchantPacks.Kind.TECHNIQUES
	var tile := card as TileCard
	if tile != null and tile.type == TileCard.TileCardType.MEAL:
		return MerchantPacks.Kind.MEALS
	if tile != null and tile.type == TileCard.TileCardType.KITCHENWARE:
		return MerchantPacks.Kind.KITCHENWARE
	return MerchantPacks.Kind.INGREDIENTS


## Stock rolls are static so the headless playtest bot shops the same shelves.
## Each slot rolls a kind by MerchantPacks.SHELF_KIND_WEIGHTS, then takes the next card of that kind, so a
## shelf never shows one card twice. A kind with nothing left (every Technique owned, or a chef's
## filter emptying a category) is skipped, and so is a kind already shown MAX_SHELF_CARDS_PER_KIND
## times. exclude_tile_ids and exclude_technique_ids are left off the roll so locked and owned items
## never appear twice. locked are the cards already held on the shelf: they count toward the cap.
## count < 0 uses shelf_card_count() less the locked cards.
static func draw_shelf_stock(
	stock_reroll_count: int,
	exclude_tile_ids: Array[String] = [],
	exclude_technique_ids: Array[String] = [],
	count: int = -1,
	locked: Array[Card] = []
) -> Array[Card]:
	var slots := maxi(0, shelf_card_count() - locked.size()) if count < 0 else count
	var stream_name: String = RunRng.build_merchant_stream_name(
		GameManager.current_round,
		stock_reroll_count
	)
	var by_kind: Dictionary = {}
	for kind: MerchantPacks.Kind in [
		MerchantPacks.Kind.INGREDIENTS,
		MerchantPacks.Kind.KITCHENWARE,
		MerchantPacks.Kind.MEALS,
		MerchantPacks.Kind.TECHNIQUES,
	]:
		var kind_rng := RunRng.create_rng("%s:k%d" % [stream_name, kind])
		var candidates: Array[Card] = []
		if kind == MerchantPacks.Kind.MEALS and not MerchantPacks.MEALS_SOLD:
			pass
		elif kind == MerchantPacks.Kind.TECHNIQUES:
			for technique in TechniqueCatalog.draw(slots, kind_rng, exclude_technique_ids):
				candidates.append(technique)
		else:
			var pool := MerchantPacks.tile_pool(kind)
			# draw_filtered falls back to the whole card pool when given an empty one.
			if not pool.is_empty():
				for tile_card in CardLoot.draw_filtered(
					slots + exclude_tile_ids.size(), pool, null, null, true, kind_rng
				):
					if tile_card.id not in exclude_tile_ids:
						candidates.append(tile_card)
		by_kind[kind] = candidates

	var rng := RunRng.create_rng(stream_name)
	var stock: Array[Card] = []
	var kind_counts: Dictionary = {}
	for card: Card in locked:
		var locked_kind := shelf_kind_of(card)
		kind_counts[locked_kind] = int(kind_counts.get(locked_kind, 0)) + 1
	for _slot in slots:
		var open_kinds: Array[MerchantPacks.Kind] = []
		for kind: MerchantPacks.Kind in by_kind:
			if (by_kind[kind] as Array).is_empty():
				continue
			if int(kind_counts.get(kind, 0)) >= MAX_SHELF_CARDS_PER_KIND:
				continue
			open_kinds.append(kind)
		var picked := MerchantPacks.pick_weighted_kind(open_kinds, rng, MerchantPacks.SHELF_KIND_WEIGHTS)
		if picked < 0:
			break
		kind_counts[picked] = int(kind_counts.get(picked, 0)) + 1
		stock.append((by_kind[picked] as Array).pop_front())
	return stock


static func draw_condiment_stock(
	stock_reroll_count: int,
	exclude_ids: Array[String] = []
) -> Array[Condiment]:
	var stream_name := "merchant_condiments:r%d:e%d" % [GameManager.current_round, stock_reroll_count]
	var drawn := CondimentCatalog.draw_unique(
		CondimentManager.SHOP_STOCK + exclude_ids.size(),
		RunRng.create_rng(stream_name)
	)
	var stock: Array[Condiment] = []
	for condiment in drawn:
		if stock.size() < CondimentManager.SHOP_STOCK and condiment.id not in exclude_ids:
			stock.append(condiment)
	return stock
