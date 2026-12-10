class_name ChefSignatureCard
extends RefCounted

## A chef's signature card reward (resources/chef_rewards.json). Read-only.

## Empty until the card is written: the slot shows locked.
var card_id: String = ""
## Chef level that unlocks it.
var level: int = 0


static func from_dict(data: Dictionary) -> ChefSignatureCard:
	var card := ChefSignatureCard.new()
	card.card_id = String(data.get("card_id", ""))
	card.level = int(data.get("level", 0))
	return card
