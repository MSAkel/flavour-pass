extends RefCounted

## One merchant visit with the same shelves, prices and reroll costs as the Merchant panel.
## Split out of playtest_runner.gd (was PlaytestRunner.MerchantVisit). The runner hands one to
## policy.shop() each Merchant step.

var cards: Array[TileCard] = []
var technique: Array[TechniqueCard] = []
var condiments: Array[Condiment] = []
## MerchantPacks.Kind per shelf slot, -1 once bought.
var packs: Array[int] = []
var reroll_cost := Merchant.BASE_REROLL_COST
## Rerolls this visit that cost nothing (Restaurateur), as on the Merchant panel.
var free_rerolls := 0
## Bin Its bought this visit (each raises the next price, as on the Merchant panel).
var bin_its_bought := 0
var _runner: Node
var _reroll_count := 0


func _init(runner: Node) -> void:
	_runner = runner
	free_rerolls = GameManager.chef.free_merchant_rerolls()
	_roll_stock()
	for kind in MerchantPacks.draw_kinds(_reroll_count):
		packs.append(kind)


## Rerolls change cards and condiments only. Packs stay for the whole visit.
func _roll_stock() -> void:
	# One shelf of weighted slots, split the way the policies read it.
	cards.clear()
	technique.clear()
	for item in Merchant.draw_shelf_stock(_reroll_count, [] as Array[String], TechniqueManager.owned_ids()):
		if item is TechniqueCard:
			technique.append(item as TechniqueCard)
		elif item is TileCard:
			cards.append(item as TileCard)
	condiments = Merchant.draw_condiment_stock(_reroll_count)


func price_of(item: Resource) -> int:
	return item.get_shop_price()


## Gold a shelf pack costs. 0 for a slot already bought.
func pack_price(index: int) -> int:
	if packs[index] < 0:
		return 0
	return MerchantPacks.price(packs[index] as MerchantPacks.Kind)


## Whether the pack can be bought now (not sold, a free seat for a Technique pack).
func can_open_pack(index: int) -> bool:
	if packs[index] < 0:
		return false
	var kind := packs[index] as MerchantPacks.Kind
	return (
		MerchantPacks.get_purchase_block_reason(kind).is_empty()
		and EconomyManager.can_afford(pack_price(index))
	)


## A look at what a pack of this kind tends to hold, from a draw that is not the real one.
## The bot judges packs with this, so it never knows the contents before it pays.
func preview_pack(index: int) -> Array[Card]:
	return MerchantPacks.draw_contents(
		packs[index] as MerchantPacks.Kind,
		0,
		index,
		MerchantPacks.PREVIEW_STREAM_TAG
	)


## Pays for the pack and returns its real cards, as the shop opens them. Empty when it can't be bought.
func open_pack(index: int) -> Array[Card]:
	if not can_open_pack(index):
		return []
	var kind := packs[index] as MerchantPacks.Kind
	var contents := MerchantPacks.draw_contents(kind, 0, index)
	if contents.is_empty():
		return []
	var price := pack_price(index)
	EconomyManager.remove(price)
	packs[index] = -1
	_runner.note_buy("pack:", MerchantPacks.id_of(kind), price)
	return contents


## Keeps one card of an opened pack. The pack's gold was paid in open_pack.
func keep_from_pack(card: Card, technique_slot: int) -> void:
	if card is TileCard:
		_runner.note_buy("", card.id, 0)
		DeckManager.gain_card(card as TileCard, DeckManager.Source.PACK)
	elif card is TechniqueCard:
		var seated := TechniqueManager.add_technique(card as TechniqueCard)
		if technique_slot >= 0 and seated >= 0 and technique_slot != seated:
			TechniqueManager.move_technique(seated, technique_slot)
		_runner.note_buy("technique:", card.id, 0)


func buy_card(index: int) -> bool:
	var card := cards[index]
	if card == null or not EconomyManager.can_afford(price_of(card)):
		return false
	var price := price_of(card)
	EconomyManager.remove(price)
	cards[index] = null
	_runner.note_buy("", card.id, price)
	DeckManager.gain_card(card, DeckManager.Source.MERCHANT)
	return true


## Removal service: pays and takes a deck card out of the run, as on the Merchant panel.
func remove_deck_card(card: TileCard) -> bool:
	var price := DeckManager.removal_price()
	if not DeckManager.buy_removal(card):
		return false
	_runner.note_removal(card.id, price)
	return true


## Seats the new technique member in the first free slot, as the shop does, then moves it.
func buy_technique(index: int, slot: int) -> bool:
	var member := technique[index]
	if member == null or not member.get_purchase_block_reason().is_empty():
		return false
	var price := price_of(member)
	if not EconomyManager.can_afford(price):
		return false
	EconomyManager.remove(price)
	technique[index] = null
	var seated := TechniqueManager.add_technique(member)
	if slot >= 0 and slot != seated:
		TechniqueManager.move_technique(seated, slot)
	_runner.note_buy("technique:", member.id, price)
	return true


func buy_condiment(index: int) -> bool:
	var condiment := condiments[index]
	if condiment == null or not CondimentManager.can_add():
		return false
	var price := price_of(condiment)
	if not EconomyManager.can_afford(price):
		return false
	EconomyManager.remove(price)
	condiments[index] = null
	CondimentManager.add_condiment(condiment)
	_runner.note_buy("condiment:", condiment.id, price)
	return true


func bin_it_price() -> int:
	return CondimentManager.bin_it_price(bin_its_bought)


## Bin It is always on the shelf and never sells out.
func buy_bin_it() -> bool:
	var price := bin_it_price()
	if not EconomyManager.can_afford(price):
		return false
	EconomyManager.remove(price)
	bin_its_bought += 1
	CondimentManager.add_bin_it(1)
	_runner.note_buy("bin_it:", "bin_it", price)
	return true


## Gold the next reroll costs. 0 while a free reroll is left.
func next_reroll_cost() -> int:
	return 0 if free_rerolls > 0 or PerkManager.merchant_rerolls > 0 else reroll_cost


func reroll() -> bool:
	if free_rerolls > 0:
		free_rerolls -= 1
	elif not PerkManager.use_merchant_reroll():
		if not EconomyManager.can_afford(reroll_cost):
			return false
		EconomyManager.remove(reroll_cost)
		reroll_cost += Difficulty.get_merchant_reroll_cost_step(GameManager.selected_difficulty)
	_reroll_count += 1
	_roll_stock()
	_runner.note_merchant_reroll()
	return true
