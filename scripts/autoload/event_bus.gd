extends Node

## Emitted when game ends
signal game_ended  
## The run screen (main.tscn) left the tree: Main Menu, New Run or quit. Autoloads outlive it, so any that
## awaits something in the middle of a run drops that here (RoundFlow, GameManager, CondimentManager).
signal run_scene_closed
## Emitted when a turn ends
signal turn_ended  
## Emitted when a turn starts
signal turn_started  
## Emitted when the turn changes
signal turn_changed
## Emitted when the round changes
signal round_changed(new_round: int)
## RoundFlow asks the center-screen day announcement to play.
signal day_intro_requested(day: int)
## The announcement merged into the HUD. The HUD shows the new day from here.
signal day_intro_landed(day: int)
signal day_intro_finished
## RoundFlow asks the same overlay to announce a phase ("Service", "Night"). No fly to the HUD.
signal phase_intro_requested(title: String)
signal phase_intro_finished
## Prep (before Turn 1) began: the prep hand is drawn and can be played. Restores emit it too.
signal prep_started
## Prep's card plays are used up (or Service is starting): the prep hand was discarded.
signal prep_hand_put_away
## Prep ended. Service (Turn 1) starts after its overlay.
signal prep_ended
## Prep moved on a stage (RoundFlow.PrepStage): the Meal offer closed, or the Meals are done.
signal prep_stage_changed
## The Night screen opened (after the Day's last cook), and closed.
signal night_started
signal night_ended
## The Night was confirmed: the board was cleared. The board-clear animation flies the cards that left
## (detached, still alive; it frees them) and flashes the kept ones, then reports back.
signal board_clear_requested(cards: Array[CardIconUI], kept: Array[CardIconUI])
signal board_clear_finished
## A placed card was upgraded (CondimentBoardEffects.upgrade_placed_at).
signal card_upgraded(tile: BoardCell, card: TileCard)
## Emitted once a fresh or restored run has replaced last run's autoload state.
## HUD readouts snap to the new values instead of counting from the old ones.
signal run_state_loaded
## The Text size setting changed (GameSettings.text_scale). Text sized in code refits.
signal text_scale_changed(scale: float)

## Event signals
signal event_schedule_changed
signal event_changed
signal event_banner_shown(event_name: String, dock_immediately: bool)
signal event_banner_hidden
## Emitted once the reveal banner has settled into its docked position.
signal event_reveal_finished
signal all_events_completed

## A hand card was dragged past its threshold and asks to be picked up.
signal card_drag_requested(card: CardUI)
## CardPlacementHandler picked a hand card up, by drag or by controller confirm.
signal card_drag_started(card: CardUI)
## Follows every card_drag_started exactly once. outcome is a CardPlacementHandler.DragOutcome.
signal card_drag_ended(card: CardUI, outcome: int)

## Resource signals
signal gold_changed(new_amount: int)  # Emitted when gold amount changes
## Gold paid out of the wallet, at the merchant or on a reroll.
signal gold_spent(amount: int)
## Emitted when the shared run reroll budget changes.
signal rerolls_changed(remaining: int)

signal total_round_score_changed()
## Hour Flavour, combined Mult, and Gold changed during turn resolution.
## segment_index is the station whose card produced the change.
signal hour_results_changed(segment_index: int, flavour: int, mult: float, gold: int)
## Hour totals were cleared at the start of turn resolution.
signal hour_results_reset()
## Every trigger fired. The rating panel merges Flavour x Mult into the Turn total.
signal hour_score_presentation_requested(flavour: int, mult: float, score: int)
## The rating panel finished showing the merged Turn total.
signal hour_score_presentation_finished()
## The Turn total drains into the Day target bar once it commits.
signal round_score_commit_animation_requested(transfer_amount: int, round_score_before: int)
## The target bar finished filling after a Turn commits.
signal round_score_count_finished()

signal required_score_changed()

signal merchant_closed

## A Meal fired. served is false when its requirements were missing and it showed Failed.
## Not emitted for a Meal idle in a locked slot, since that never fires.
signal meal_fired(meal: MealCard, served: bool)

## Emitted when a card is played
signal card_played(card_ui: CardUI)
## Hand added a card to the row (dealt, redrawn or generated). Tutorial state hints listen.
signal hand_card_added(card_ui: CardUI)
## A card joined the deck (DeckManager.gain_card): a pick, a buy, a pack or a condiment copy.
signal tile_card_selected(tile_card: TileCard)
## Emitted when a tile card successfully triggers its effect
signal tile_card_activated(tile_card: TileCard)
## Emitted when a tile card gains a Garnish stack
signal tile_card_garnished(tile_card: TileCard)
## Emitted when a tile card loses all Garnish stacks at Hour end
signal tile_card_garnish_cleared(tile_card: TileCard)  
## Emitted when a tile effect creates a card that should animate into the hand
signal generated_hand_card(card: Card)  

signal toggle_tooltip(visible: bool, text: String, element_rect: Rect2)
## Shows the tooltip centered above element_rect. Hide it with toggle_tooltip.
signal show_tooltip_above(text: String, element_rect: Rect2)
## Shows the tooltip right of element_rect, top-aligned (left when there is no room), so it
## clears whatever sits below the element. Hide it with toggle_tooltip.
signal show_tooltip_beside(text: String, element_rect: Rect2)
## Opens the StationMenu beside element_rect. cards are the row's regular-spot cards.
## Hide it with toggle_tooltip.
signal show_station_menu(segment_index: int, cards: Array[TileCard], element_rect: Rect2)
## Prep: a Station badge was clicked (or the pad's Y on its row). Opens the StationPicker beside
## element_rect, or closes it when it is already open there. cards are the row's regular-spot cards.
signal station_picker_requested(segment_index: int, cards: Array[TileCard], element_rect: Rect2)
## One hover panel per glossary keyword. Source is the CardUI that requested it.
signal toggle_keyword_tooltips(visible: bool, entries: Array, element_rect: Rect2, source: Object)
## A Meal is hovered (meal null: hover ended). tile is its spot when it sits on the board, else null.
## MealRulePanel shows its family and course rules.
signal meal_rules_hovered(meal: MealCard, tile: BoardCell, source: Object)
## RunLedger.next_station_gifts changed: a gift was left or landed (Station chips refresh).
signal next_station_gifts_changed
## Re-evaluate the control beneath a stationary cursor after a covering UI closes.
signal tooltip_hover_refresh_requested

## Station type, level, setup or level 3 and 6 pick changed. Badges redraw from StationManager.
signal station_state_changed(segment_index: int)
## Every typed row's setup was judged again on its cards (StationManager.evaluate_station_types),
## met or not. Badges redraw the cards their setup still lacks.
signal station_setups_evaluated
## A base station became a type for the rest of the run.
signal station_type_changed(segment_index: int, type_id: String)
signal station_leveled_up(segment_index: int, level: int)
## Level 3 opened the station's difficulty-locked second Meal slot (StationManager.add_free_level).
signal meal_slot_unlocked(segment_index: int)
## A Station type reached level 3 or 6 for the first time and waits on a perk pick
## (StationManager.get_pending_choice_perk_ids, resolve_choice).
signal station_choice_requested(type_id: String, level: int)
## The Overtime event perk gave a Day that fell short one more Turn (PerkManager.use_second_chance).
signal second_chance_used

## Technique column contents or order changed.
signal technique_roster_changed
## A technique member was seated in this slot.
signal technique_added(slot: int)
## A technique member moved from one slot to another. An occupied target means the two swapped.
signal technique_moved(from_slot: int, to_slot: int)
## The technique member in this slot applied its effect.
signal technique_effect_triggered(slot: int)
signal technique_drag_started(slot: int)
signal technique_drag_ended

## Condiment belt contents changed.
signal condiment_belt_changed
## A belt condiment was picked up to drink.
signal condiment_drag_started(slot_index: int)
## Follows every condiment_drag_started, whether it was used or put back.
signal condiment_drag_ended
## Tile-target drink was selected or cancelled. Slot is -1 when idle.
signal condiment_targeting_changed(slot_index: int)
## Fuses on placed cards or turn-scope badges changed.
signal condiment_fuses_changed
## A belt slot started its drink animation.
signal condiment_consume_started(slot_index: int, condiment: Condiment)
## Belt drink animation finished. CondimentManager waits on this before applying.
signal condiment_consume_animation_finished
## Drink was requested but cannot be used (for example no upcoming event).
signal condiment_use_failed(condiment: Condiment)
