extends TechniqueCard

## Each time a card triggers, 1 in ONE_IN chance it is upgraded. Every trigger rolls, retriggers and
## Technique-caused triggers included (a retrigger is a trigger). Only the cooking Station's cards fire.
## Untuned.
const ONE_IN := 30


func on_card_activated(ctx: TechniqueContext, tile: BoardCell, card: TileCard) -> void:
	if not ctx.is_on_station(tile) or not card.can_upgrade():
		return
	if ctx.rng("flambe").randi_range(1, ONE_IN) != 1:
		return
	CondimentBoardEffects.upgrade_placed_at(tile)
	ctx.pulse(tile)
