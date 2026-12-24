# Flavour Pass

Godot 4.8 (Forward Plus) roguelike deckbuilder. GitHub: MSAkel/Hexbound.

## Running Godot from the command line

`godot` below means the Godot 4.8 executable. If it isn't on PATH, use its full path
(e.g. `"C:\path\to\Godot_v4.8-stable_win64_console.exe"` — use the `_console` build so
output prints to the terminal).

- Re-import assets (after adding/changing assets): `godot --headless --path . --import`
- Boot the game headless for ~10s to catch load/script errors: `godot --headless --path . --quit-after 600`

## Playtest bot

`scripts/debug/playtest_runner.gd` plays seeded runs through the real day flow and writes a JSON report.

```
godot --headless --path . res://scenes/debug/playtest_runner.tscn -- [flags]
```

- `--runs=N` seeds per chef (default 8); `--chef=<id>` one chef (ids in `resources/chefs/*.tres`)
- `--seed=<text>` one seed; `--repeat=N` replays it to check determinism
- `--difficulty=N` difficulty level as shown in game, 1 to 7 (default 1)
- `--power` no day goals, reports raw score per day
- `--extra-hours` real day flow, but when an Hour is about to meet the goal with Hours to spare, the
  bot also plays those Hours out as a what-if (picks, plays, condiments) and rolls everything back.
  Each day gets `extra_hour_scores`, `full_day_score` and `early_gold`, so you can see what finishing
  early gives up with the deck and gold of a real run. Skipped on Blackout days (it rerolls
  part of the board every Hour).
- `--after-goal=stop|continue|continue:<N>` what the bot does once a Day's goal is met with Hours to
  spare: `stop` (default) ends the Day for the early-finish gold, `continue` plays every Hour of every
  Day, `continue:N` plays on through Day N. Each Day records `continued`, and `leftover_hours` counts
  the Hours played after the goal. Use it to compare ending early with playing on over whole runs.
- `--fuzz` random legal actions (plays, End Hour, skipped picks, the removal service); fails on
  invariants and script errors
- `--bot=<name>` who plays: `human` (default, the careful bot) or a player still learning the game:
  `novice` (skill 0.25), `casual` (0.55) or `slip` (0.85), from `novice_policy.gd`. Same what-if eyes as
  `human`, but it misjudges values (noise), does not use merging, replacing, rerolls, the condiment belt
  or technique moves until a random discovery day, and slips now and then (grabs a card, plays one without
  comparing the hand on one of its 3 best-looking spots and never by selling it, walks out of the
  merchant, picks a station perk blind). Skill grows by `--learning` per Day. `--skill=0..1` and `--learning=<per Day>` override the profile. Seeded, so a seed replays the
  same. `details.bot_profile` has the discovery days and the slips taken. All numbers are untuned.
- `--ledger` also log every Flavour, +Mult, xMult and Gold event of each real Hour in
  `details.hour_ledger` (`HourLedger`, `scripts/helpers/hour_ledger.gd`): the card that paid it and its
  scales `[garnish, upgraded, chef, station, queued]`. Replaying the events rebuilds the Hour score exactly.
  Off by default, since it makes reports much larger. It does not change gameplay.
- `--events=<name,name,name>` replaces the Day 3, 6 and 9 events, by `EventManager.Type` name
  (`--events=reverse_service,shift_shuffle,full_service`). A test hook: legality per Day isn't checked.
  Each Day records `event` and `event_text` (the event's text with today's picks).
- `--technique=<id,id,...>` seats those Techniques (ids in `resources/techniques/`) from the left at the
  start of every run, up to 5. A test hook: the bot may still sell or replace them.
- `--no-condiments`, `--no-overplay`, `--check-sim`, `--verbose`
- `--out=<path>` report path (default `user://playtest_report.json`)

**Fresh board decisions** (every Day, see Fresh Board Each Day below). The `human` bot makes each one
with its what-if eyes (`human_policy.gd`, "Fresh board" region; weights in `human_policy_valuation.gd`,
all untuned): the Prep Meal offer (the offered Meal whose best Meal plan on today's board is worth most),
Station types (setup progress, Meals on the row and Meals still to place the type is home to, type
level, rows already of that type, perks owned for it; or no type, home to every Meal but worth
`TYPE_NIGHT_LEVEL_WEIGHT` less while Nights are left; asked before the Meals are placed and again after
the Prep plays, where a row changes only to a type home to every Meal on it, or to no type), Meal placement
(one at a time, on the free home Meal slot where its plan is worth most; leftovers again after the
second type pass), Night locks (what each card added, raised for
a met setup; never Meals), free levels (the type whose extra level adds most to tonight's board, each to a different type) and the
Station level 3 and 6 picks (`choose_station_perk`, mid-Turn so no what-if: the option matching most
cards on the type's rows, deck cards at half). The novice-family bots use the simple versions (`_simple_*` in `playtest_policy.gd`:
first offer, first free slots, upgraded cards first for locks) until their discovery Day for `meals`,
`station_types`, `locks` and `levels`. `--fuzz` picks each at random.
The board resets each Day, so a placed card (or a Meal plan) counts for today plus `BOARD_CARRY_SHARE`
(0.1) of each later Day, the chance it is locked; Techniques and condiments keep the run horizon. Hand
plays only try Stations that still cook today, and one spot (the one beside most cards) on a Station
with more than 2 empty spots.
Per Day: `meals_owned`, `meals_placed`, `prep_types` (each row's type), `setups_met` (rows at the
Night), `locks`, `upgraded` (upgraded cards held), `free_levels` (types given
one), `perks` (held at the Night), `serves_typed` / `serves_untyped` (Meals served on Stations with and
without a type). Per run: `meal_picks` (`day:id`), `station_picks`
(`day:type:level:offered|offered>taken`, the level 3 and 6 picks), `perk_picks` (event-Day picks
`day:offered|offered>taken`, and their choices `day:perk_id=choice`; bots: `choose_perk`,
`choose_event_perk_option`, `choose_event_upgrades`, the human bot by a fixed `EVENT_PERK_PREFERENCE`) and `hands` (Hour and Discard hands drawn).
Each run's `details.meal_fires` maps a Meal id to `[times served, times Failed]` from real Hours
(what-if Hours are not counted), so you can see which Meals the bot completes, not just picks.
Deck fields: `details.starting_deck` (card ids) and `kitchen` (Station kits it was built from),
`passes` (Hours ended with plays left), `skips` (card picks skipped) and `removals` (removal service,
`round:id@price`), `paid_rerolls` (`round@price`). The bot values a pick by playing it on the next
Day (picks go on top of the draw pile),
discounts Merchant cards by how often a shuffled-in card is drawn, skips weak picks once the deck is
18+ cards and removes its weakest cards above that size. All of those numbers are untuned.
`details.station_summary` lists every Station type the run formed (`best_level`, `first_day`, `days`
it stood at a Day's end, most `rows` at once) and `details.meals_served` the Meals served at least once
(id -> serves). Each run's log line prints both (`stations=pastry L5 (day 2, 2 rows) meals=2`), and
`compare_playtest_reports.py` shows Stations per run, different Meals served per run and each Station's
share of runs, average best level and first Day.
One Station cooks per Hour, so the bots value a play by resolving a what-if Hour for the Station the card
sits on (`PlaytestSim.evaluate(change, segment)`, via `Board.playtest_cooking_override`) and count it once for
every time that Station still cooks (today if it hasn't yet, then once a Day); today's shortfall weighs
`URGENCY_WEIGHT` (4) times. They also value a new Meal's Day-end Gold and build **Meal plans**: a Meal on a Station
(placed in Prep; placing one uses no play) plus the cards its recipe still lacks. A plan is worth what that
Station scores with the recipe complete (a what-if Hour) x the chance the missing cards are drawn and played
before it cooks, from the draw pile today and the whole deck on later Days, x the times it then cooks.
A Meal or Ingredient is credited with how much likelier it makes a plan, so the bots set up Stations that
cook later in the Day. Discard: on a weak hand, or to search when a new hand (a few ordinary cards plus the
better odds for the plans) beats the hand's best plays (`details.search_discards`); the novice-family bots
only after their discovery Day. Every plan counts on the same draws, so a new Meal is credited less for each
Meal on the board still short of its recipe, and the novice-family bots credit plans only in proportion to
their skill.
`details.play_log` lists every play as `day:hour:card@station row` (`+` = merge) and each Day records the
Techniques seated at its end (`technique`). All of these numbers are untuned.
`details.replace_detail` lists every replacement (day, Hour, old and new card with kinds, whether the old one was upgraded) and
`details.offers` every card offer as `round:id|id|id>chosen`.

`scripts/debug/analyze_score_ledger.py report.json` reads these: score by source card, how much of the
score xMult adds, the same boards re-scored with Garnish, upgraded, chef or Station scales taken out, the top
Hours, what the bot replaces and when, and take rate per card when offered. The first four need `--ledger`.

A run takes ~50s per seed per chef. Compare reports with `scripts/debug/compare_playtest_reports.py`
and list picks with `scripts/debug/analyze_pick_report.py`.

After gameplay or balance changes, run at least `--runs=2` and a `--fuzz` pass before calling it done.

## Push checks (CI)

`.github/workflows/checks.yml` runs on every push to `main` and every pull request:
import, boot, a content check (`scenes/debug/content_check.tscn`: fails when the Technique or condiment catalog or a card category loads empty, which raises no error, or when a Station kit or chef `kit_swaps` names a card id that doesn't exist, which deck building skips silently, or when a Station type has no home families, or Bin It fails to load, or when a script changes scene without `ScenePaths.go_to`, or when the Text size rules break (see Text size)), a deck flow check on the real run screen (`scenes/debug/deck_flow_check.tscn`: draw, Prep (cards dealt before the Meal offer overlay, the picked Meal joining the prep hand, the hand staying after Prep's plays with only Meals playable, Station types, any Meal on a Station with no type, Meals only on their home Station once it has one and sent back by a type change, Start Service with no types set, the Station picker by real clicks, two Meals sent back at once), plays leaving the deck, a merge upgrading a card, a replaced card going to the discard pile, Bin It, End Hour, Discard, the Night (locks, no Meal locks, free levels), the board reset (cleared cards back in the deck, locked ones and Meals stay), taking a Meal off in Prep, the level 3 perk pick, event perks (offer, Gold, a choice, hand size, the extra spots), the Day reshuffle, the removal service, save and Continue while a Meal is in the prep hand, mid-Night and at the Merchant), 1 bot playtest per chef (one process per chef, in parallel) and 8 fuzz runs per chef (8 chefs). It fails on any
`SCRIPT ERROR` / `Parse Error` / `ERROR:` line, since Godot often exits 0 when scripts fail to
compile. Run the same checks locally (Git Bash on Windows) with:

```
GODOT="/path/to/godot_console" .github/scripts/godot_checks.sh
```

Logs and playtest reports are uploaded as the `godot-check-logs` artifact on each run.
Bigger runs: Actions → Godot checks → Run workflow, and set the seed counts.

## Content catalog

`scenes/debug/export_catalog.tscn` writes every card, Technique, condiment, station and chef to
JSON using the game's own loaders. `scripts/debug/catalog/build_catalog_page.py` (needs Pillow)
turns that JSON into a single self-contained HTML page with search, filters and the game's icons:

```
godot --headless --path . res://scenes/debug/export_catalog.tscn -- --out=catalog.json
python scripts/debug/catalog/build_catalog_page.py catalog.json catalog.html --commit=<sha>
python scripts/debug/catalog/build_map_pages.py catalog.json <out_dir> --commit=<sha>
python scripts/debug/catalog/build_meal_collection.py catalog.json meal_collection.html --commit=<sha>
```

`build_map_pages.py` writes the Meal, Station, Dependency and Technique maps. The first three share
`map_template.html` (meals, stations, or both). The Technique Map's hand mapping of each Technique
to the mechanics it relies on and affects is the `MAP` table in `technique_map_template.html`;
a new Technique shows as unmapped until it gets an entry there.
`build_meal_collection.py catalog.json meal_collection.html` builds the Meal Collection page:
draft real-world history per Meal from `resources/meal_lore.json` (keyed by meal id, and the game's
Collection screen reads the same file through `MealLore`) plus effect, category and recipe from the export. A new Meal shows as
"still to write" until it gets a lore entry; the builder lists those. Stations export a `setup` list
(kinds, named cards, "different" rules) that the maps read; keep it in step with `StationType`.

## Design notes

- Difficulty Level 1 is intentionally easy. Don't treat a 100% win rate there as a balance problem;
  judge balance at higher levels.
- Difficulty levels stack, each adding one rule (`scripts/resources/difficulty.gd`). Level 1 is the
  practice and learning level: the lowest Day targets (`ScoreProgression.AUTHORED_ROUND_SCORES`), every
  second Meal slot open and Merchant rerolls at a flat 5 Gold. There are 7 levels (the old −5 starting
  Gold level and, Dec 18 2026, the old Level 8 "each Station level needs 1 more Meal" were removed):
  2 Day targets grow +2% per Day after Day 1, 3 one fewer hand discard a Day (3 instead of 4), 4 two
  random Stations lock their second Meal slot until Station level 3, 5 Day targets grow another +3%
  per Day after Day 1, 6 Merchant reroll cost climbs +1 per reroll, 7 all four Stations lock it.
  Levels 4 and 7 only act while Station levelling is on (`StationManager.LEVELING_ENABLED`).
  Day 1's target is the same at every level: no one should lose Day 1. Ramp values are untuned.
  `Difficulty.Level` is 0-based (`LEVEL_1` = 0); saves store that index.
  Levels unlock per chef (`ChefProgression.is_difficulty_unlocked`): Level 1 is open, and a won run on
  a level opens the next one for that chef only (from `highest_difficulty_won` in `CollectionStats`).
  The chef selection screen only shows unlocked levels: its arrows stop (disabled) at Level 1 and
  at the highest unlocked level, without wrapping. Bots ignore the gate. A locked chef (see Chef
  unlocks) has only Level 1.
- Baseline (Oct 2026, Level 1, 2 runs/chef): all chefs win; Sommelier's late-game
  score/goal ratio (3–4x on days 6–9) is much higher than the other chefs (1.1–2x) — worth watching.

## Fresh Board Each Day

Design: the "Agreed plan" tab of the Claude Doc "Fresh Board Each Day". All numbers untuned.

- A run is 9 Days (`ScoreProgression.RUN_LENGTH_ROUNDS`), events on Days 3, 6 and 9. Level 1
  targets: 200, 350, 1150, 2375, 4500, 7800, 14000, 22000, 32000. The Day label shows only the Day (`GameTerms.day_label`).
- A Day: **Prep** (`RoundFlow.Step.PREP`, `PrepPanel`), 4 Service Turns, the event-Day perk pick
  (`Step.PERK_PICK`, `PerkPanel`, see Event perks; before the Night, so the board is still as the Day
  left it), the **Night** (`Step.NIGHT`, `NightPanel`), the Day Complete screen and the Merchant. Phase
  overlays (`DayIntro`) name the Day, then Prep, then Service; a met goal shows Service Complete (before
  the perk pick on event Days), then Night.
- The board resets every Night: every card goes back to the draw pile except the locked ones and the
  Meals, which stay on their slots from Day to Day (`NightManager`, board-clear animation in
  `scenes/ui/board_clear/`). Locks are picked again each
  Night: `START_LOCK_LIMIT` (2), +`EARLY_LOCKS_PER_NIGHT` (2) each Night through Day `EARLY_LOCK_LAST_DAY`
  (4), then +`LOCKS_PER_NIGHT` (1) through Day `LAST_LOCK_GAIN_DAY` (8): 2, 4, 6, 8, 9, 10, 11, 12 (user,
  Dec 21 2026).
  A locked card stays out of the deck until a Night leaves it unlocked. Meals can't be locked (`NightManager.can_lock`). A left click on a
  board card at the Night (`Board.click_phase_cell`, the pad's A) locks or unlocks it at once
  (`NightManager.toggle_lock`; "No locks left tonight" when none are left); never a Meal. There is no Night upgrade. The Night
  gives `StationManager.FREE_LEVELS_PER_NIGHT` (2) free levels, at most
  `FREE_LEVELS_PER_STATION_PER_NIGHT` (1) per Station type (`NightManager.can_take_free_level`,
  `leveled_types_tonight`, saved; user, Dec 18 2026). "+1 Level" under a typed Station's badge, hidden
  once it took one; unused ones are lost. They are the only Night source of Station levels. The Night
  tip "Station level" (`TutorialHints.Context.NIGHT`, anchor `night_stations`) explains it.
- Meals are owned, not in the deck (`MealManager`): start with none, no limit on how many, and they
  can't be sold. Prep runs in stages (`RoundFlow.PrepStage`, saved). As Prep opens it draws
  `DeckManager.PREP_DRAW` (3) cards and deals every owned Meal not on the board into the same hand
  (`DeckManager.begin_prep`, `deal_meals`; a Meal in the hand is in no pile and placing it uses no play).
  **OFFER**: once that deal has landed (`Hand.is_dealing`), the Meal offer overlay opens over the hand
  (`MealOfferOverlay`, `scenes/ui/prep_panel/`, looks like the old card pick: `OFFER_SIZE` (3) Meal
  cards, at most `MAX_PER_COURSE` (2) of one course, keep 1 or Skip; `meal_offer:<n>` stream; 2 free rerolls a run, then 3 Gold rising by 1). Nothing
  can be played while it is open. Offers come from the chef's visible Meals minus owned ones; Day 1's
  first offer lists the chef's signature Meals first. The picked Meal flies from its offer card into the
  hand (`Hand.deal_next_from`). With nothing to offer Prep opens straight on CARDS. **CARDS**: Meals are
  played onto the 8 Meal slots (a Meal it lands on goes back to the hand, not a destroy) and up to
  `PREP_PLAYS` (3) other cards, no cook. Using those plays puts nothing away: the hand stays until
  Start Service and Meals still place. Its deck cards can still be picked up, but only swap
  (`CardPlacementHandler.is_prep_swap_only`): dropped on a card placed this Prep (not a Meal, not
  locked) they take its spot and it goes back to the hand, giving its play back; dropped anywhere
  else they fail ("No Prep plays left") and return to the hand. Anywhere
  in Prep (after the offer), a placed card that isn't locked (a Meal or a card placed this Prep)
  moves by drag and drop (`CardPlacementHandler.begin_board_drag`) or by clicks: a press picks it and
  lights where it can go; a click on one of those spots moves it, swapping with the card there
  (`Board.move_in_prep`, the pad's A too; no play used). Meals stay on Meal slots and other cards off
  them; locked cards never move and nothing swaps onto them. A click on its own spot or off the board
  drops the pick. A right click takes back what Prep played there (`Board.return_prep_card_to_hand`):
  a card upgraded by a merge this Prep (`TileCard.merged_in_prep`, saved, cleared at Start Service)
  is unmerged, staying on the board regular (locked or not) while the copy goes back to the hand;
  otherwise an unlocked card leaves for the hand. A deck card gets its Prep play back
  (`DeckManager.take_back_to_hand`), a Meal rejoins the hand, still owned. Locked cards never leave.
  The pad has no return yet. Start Service (the End Turn button and the Prep panel) ends Prep: the
  hand's deck cards go to the discard pile and unplaced Meals leave it, still owned. Start Service
  needs no Station type (user, Dec 22 2026). Station types are set in Prep (the
  Station picker, see Stations; `StationManager.set_station_type`). A typed Station takes only
  the Meals its type is home to, one with no type takes any (see Stations), so a type change sends the Meals no longer at home back to
  the prep hand, flying from their slots (`Board.deal_back_from`, called before `MealManager.unplace`, which already deals the Meal). Placed Meals stay on the board through the Night. The bots place
  Meals with `MealManager.place`, call `RoundFlow.notify_meal_offer_done` and take the Meals out of the
  prep hand (`DeckManager.drop_meals_from_hand`) before playing it.
- Upgrades (there are no stars): a copy merged onto its board copy is used up for good and **upgrades**
  the board card at once (`CondimentBoardEffects.upgrade_placed_at`, the one way to upgrade;
  Star Anise, Flambé, Haute Cuisine and Slow Prep use it too; `CardIconUI.play_upgrade_effect`).
  The upgrade belongs to that one card (`TileCard.upgraded`), not its id: it stays upgraded in the deck and
  the discard pile, and another copy (a Merchant buy, Duplicate Order) starts regular. Upgraded cards and
  Meals take no merges. Upgraded Ingredients output
  x1.5 (`UPGRADED_INGREDIENT_SCALE`); upgraded Kitchenware get +1 retrigger, target or Garnish
  (`upgrade_bonus()`; the card's text switches to its `upgraded_description` once upgraded, and the
  regular text never mentions the upgrade); a Meal gets x1.5 Mult while every recipe
  Ingredient filling it on its Station is upgraded (`MealCard.UPGRADED_MULT_SCALE`).
  `EventBus.card_upgraded`.
- Replacing a placed card with a different one is off (`TileCard.REPLACE_ENABLED` false, user, Dec 17
  2026): a card played onto a placed one must be the same card, a merge that upgrades it
  ("Only the same card can go here" otherwise). A hand Meal can still swap out a placed Meal in Prep,
  and the Prep swap of a card placed this Prep stays. With the flag on, the old card goes to the
  discard pile (`CondimentBoardEffects.return_placed_to_deck`), upgraded kept; not a destroy.
- Perks (`PerkManager`): owned perks come from the Station level 3 and 6 picks (see Stations), id
  `<type id>:choice|capstone:<index>`, working on every Station of that type while its setup is met.
  Event perks share `owned_ids` (see Event perks).
- **Event perks** (user, Dec 15 2026; `EventPerks`, `scripts/helpers/rules/event_perks.gd`): after each
  event Day but the last, the perk pick before the Night offers `PerkManager.OFFER_SIZE` (2) not owned yet
  (`perk_offer:<n>` stream), keep 1, every chef (Chef de Cuisine keeps both only at Station level picks). The pool is only these 16 (names are
  placeholders, numbers untuned): 3 free Meal rerolls; 5 free Merchant rerolls (banked in
  `PerkManager.merchant_rerolls`, used after a visit's own free ones); draw +1 a Turn, 1 fewer Discard
  (`extra_hour_draw`, `extra_discards`); unplayed cards stay in the hand, at most 6 after the draw
  (`keeps_hand`, `DeckManager.end_hour(keep_cards)`, `hour_draw`; Prep and the Day's end still put the
  hand away); +1 Meal offer choice (`MealManager.offer_size`); +20 Gold; packs 1 Gold cheaper
  (`MerchantPacks.price`); upgrade 2 deck cards of your choice (deck viewer upgrade mode,
  `DeckViewer.open_upgrade`); upgrade 4 random deck cards, then destroy 2 other random ones; a chosen
  Station type gains 3 levels (level picks it reaches wait before the Night); 1 more Discard, draw 1
  fewer; destroy every deck Ingredient of a chosen kind (not below `MIN_DECK_SIZE`); once a run, a Day
  that falls short gets one more Turn (the last Turn plays again, `GameManager._check_run_loss`,
  `EventBus.second_chance_used`); the first two / last two Stations gain a regular spot (a cell left of
  the row, so Meal slots keep their coords: `Board.sync_extra_slots`, on `PerkManager.board_slots_changed`);
  +2 Night locks (`NightManager.bonus_locks`). The three deck-card perks (the two upgrades, the kind cull) also reach every
  non-Meal board card (`PerkManager.reach_cards`): the pick comes before the Night, so the cards the
  Night sends back are still on the board (user, Dec 20 2026). Choices wait in `PerkManager.pending_choices` (saved) and the
  PerkPanel turns into the choice (`ChoiceGrid`, `perk_choice_button.tscn`) after Take.
- Techniques have 5 seats. The Merchant sells no regular Meals and has no stock locks
  (`Merchant.STOCK_LOCKS_ENABLED`, `MerchantPacks.MEALS_SOLD` false, so no Recipe Box).
- Saves (version 12) restore mid-Prep, mid-Night, the perk pick and a waiting level pick. `MealManager`, `NightManager`
  and `PerkManager` are run-scoped (`RunStateOwner`).

## Deck and draw

Player-facing text calls an Hour a **Turn** (`GameTerms.HOUR` is "Turn"; card, Technique, Station,
event and UI text say Turn). Code, save keys and these notes still say Hour.

`DeckManager` (`scripts/autoload/deck_manager.gd`) owns the run's deck: draw pile, hand and discard pile. Design: the project doc `claude/deck-and-draw-design.md`. All numbers untuned.

- Every Hour draws `HOUR_DRAW` (5). An Hour ends after `PLAYS_PER_HOUR` (3) plays or the End Hour
  button. Cards left in the hand are discarded. The Discard button (`discard_button.gd`, under End Hour)
  calls `DeckManager.discard_hand`: the whole hand goes to the discard pile and as many cards are drawn,
  using no play, `HAND_DISCARDS_PER_DAY` (4) times a Day. The bots send `{"discard": true}`. When the draw pile runs out mid-draw the discard pile
  is shuffled in. Each new Day (`RoundFlow._finish_transition` → `DeckManager.start_day`) shuffles
  every pile back into the draw pile.
- One Station cooks per Hour, top to bottom (`Board.get_cooking_segment`, Hour N cooks
  Station N; a Day has 4 Hours and the board 4 Stations). While an Hour resolves,
  `Board.cooking_segment` makes every other Station's cards inactive: they don't fire, can't be
  retriggered and don't score, and their Meals aren't served. Ending the Day early leaves the later
  Stations uncooked. Reverse Service (an event) cooks bottom to top.
- Techniques sit in a row at the top center (`TechniqueRail`), in seat order, not tied to Stations.
  Station-bound Techniques act on the cooking Station: `TechniqueContext.station` is the Station cooking
  this Hour, and `ctx.slot` is only the seat (credit, rolls, its own pulse). Their payout text floats
  at the cooking Station's badge. Day-start and Day-end hooks see the Station cooking at that moment.
- Turn phases (`TechniqueManager`, design: the "Global Techniques Rework" doc): (1) before the cards
  (`on_station_started`), Garnish givers only; (2) during the cards, retriggers right after the card
  they repeat, per-card payouts (`on_card_activated`, `on_meal_served`) and growth ticks; (3) after the
  cards (`on_station_finished`), strictly left to right and one seat at a time, every +Mult and xMult
  Technique and every "this Turn" counter. xMult folds into the running Mult at once, so seat order
  matters. Station perks, chefs and Meals finish during the cards. `on_turn_ended` runs after that,
  before Garnish is spent (Glazing, whose stacks ignore the Garnish cap, `add_garnish(true)`). A retrigger is a trigger in every way, Meals included; first-serve
  effects (Daily Special, Second Helping, Sourdough Starter) ignore a retriggered serve, plain-serve
  effects count it. Copycat Recipe runs its own copy of the next seat's
  Technique (own counters, every hook); in the last seat it copies nothing. Complimentary Dish serves a Meal on a Station that
  isn't cooking: `TechniqueContext.serve_from_any_station` queues a guest trigger
  (`BoardTurnResolver.queue_guest_trigger`, `Board.guest_cells`) that lets that one card fire.
- Technique hooks beyond the phases: `on_card_played` (every play, logged in `RunLedger.turn_plays`
  with the Meals whose recipe it completed), `on_meal_failed`, `on_turn_ended`, `output_scale_for`
  (House Special, joins `StationManager.output_scale_for`), `garnish_scale_per_stack` (Gilded),
  `extra_retrigger_targets` (Double Time: Chef's Knife, Skillet and Deep Fryer target one more
  following Ingredient) `leftmost_mult_factor` (Head of Line, applied in `TechniqueContext.add_mult`), `upgrades_meal`
  (Signature Dish: a random Meal on the board counts as upgraded for the Day, read by
  `MealCard.is_upgraded_at`) and `keeps_garnish_overnight` (Preserving: Garnish still waiting at Day end
  is not cleared, so locked cards and Meals carry it into the next Day).
  `RunLedger` keeps serves per Meal this run and today and the most-served Meal (`top_meal_id`).
  Run-long Flavour on a placed card is `perk_growth[TileCard.RUN_FLAVOUR_KEY]` (Well-Seasoned Pan),
  added through `StationManager.flat_flavour_bonus_for`.
- Meals have no base Flavour. Base Mult is +1 per named Ingredient in the recipe (`base_production_amount`),
  "any" slots give nothing; Crème Brûlée (+7 Mult) and Grilled Steak (+45 Flavour) are the exceptions.
  The content check enforces it. The chicken Meals are Meat. Player text never says "Protein": it says
  "Meat or Seafood". Families, courses and their rules: see Meals below.
- Score HUD (top right): `RatingPanel` shows Flavour x Mult while an Hour resolves, merges it into
  the Hour total, then counts that down while `DayTargetBar` fills. A Turn adding 20%+ of the target
  brightens the star and the bar; 30%+ also throws star particles. Thresholds untuned. The bar's frame
  and flag are stand-in art (`target_rating_panel.png`, `target_flag_placeholder.png`).
- One copy per card: a played card leaves the deck and lives on the board (`BoardCell.place_tile_card`
  copies it; the deck has no played pile). It comes back as a fresh deck card, upgraded kept
  (`DeckManager.return_from_board`), when the Night clears it (draw pile), a replacement takes its spot
  (discard pile) or Bad Review removes it (draw pile). A destroyed board card (Bin It, Nose to Tail) is
  gone for good. A second copy (bought) can merge onto it (upgraded) or go on an empty spot.
  `DeckManager.all_cards`, the deck count, the deck viewer and `MIN_DECK_SIZE` count only the piles.
- A Station never holds two copies of one card (`TileCard.is_repeat_on_station`, message "This Station
  already has this card."); merging onto the card's own copy is still allowed.
- Every card joining the deck goes through `DeckManager.gain_card(card, source)`, which copies the
  card and picks the pile: card picks (off for now) go on top of the draw pile, Merchant buys, packs and Duplicate Order are shuffled in. A Meal goes to `MealManager.gain` (owned Meals) instead. It then emits `EventBus.tile_card_selected` (save and tutorial listeners).
- There is no end-of-Day card pick: the Day summary leads straight to the Merchant
  (`RoundFlow.CARD_PICK_ENABLED` false; the CARD_PICK step and its reroll code are kept, unused). New
  cards come only from the Merchant and packs.
- Day-end Gold (`EconomyManager.apply_round_speed_rewards`): `ROUND_COMPLETION_GOLD` (3), plus
  `GOLD_PER_UNUSED_TURN` (3) per Hour left. The Day Complete screen shows each part. Untuned. The Gold
  for different Meals on the board (`GOLD_PER_UNIQUE_MEAL_SET` (1) per `UNIQUE_MEALS_PER_GOLD` (2)) is
  off (`UNIQUE_MEAL_GOLD_ENABLED` false, user, Dec 22 2026); its row stays hidden.
- Techniques cost 4/6/8 by rarity (`TechniqueCard.BASE_PRICE_BY_RARITY`); a Technique's `price_override`
  above 0 replaces that (Leftovers, a Common at 2).
- Discard (move to the discard pile) and destroy (remove completely) are different words: Bin It
  (see Stations) destroys a board card, the Merchant removal service
  (3 Gold, +1 per use in a visit) destroys a deck card. The service is paid up front
  (`DeckManager.pay_for_removal`); skipping the pick keeps the Gold spent. The deck can't go below
  `MIN_DECK_SIZE` (10).
- Cards already in a visible hand slide to their new slots when a card joins (`Hand._begin_layout_slide`,
  `CardUI.layout_offset`, `LAYOUT_SLIDE_DURATION` 0.2 s, untuned; not in headless runs).
- Hand cards rest in a fan (`Hand._apply_fan`, `FAN_RADIUS`, untuned): an arc with the middle card highest,
  each card tilted. A hovered card stands upright; flights fade the tilt with `CardUI.fan_weight`.
- Hand cards can't be sold. `Hand` (scenes/components/hand.gd) only shows DeckManager's hand. It deals
  drawn cards from the deck pile and flings discarded ones into the chef portrait (`DEAL_*` and
  `DISCARD_*` constants). `DeckHud` (`scenes/ui/deck/deck_hud.tscn`, the draw pile bottom-right) opens
  `DeckViewer` (`deck_viewer.tscn`: the draw pile, or the whole deck for the removal service). End Hour
  and Discard sit under the chef portrait in `card_sell_panel.tscn`.
- Merchant shelf: `Merchant.MERCHANT_SHELF_CARD_COUNT` (3) cards, each slot rolling its kind by
  `MerchantPacks.SHELF_KIND_WEIGHTS`, Meals left out (no regular Meals); there is no guaranteed
  Technique slot. Ingredients and Kitchenware cost 1 Gold (`TileCard.SHOP_PRICE`); packs 3/3/4/4
  (`MerchantPacks.PRICES`), pack kinds by `KIND_WEIGHTS` (no Recipe Box).
- Saves (version 12) store every pile in order, upgraded cards as `{"id", "upgraded"}`. `RunSaveManager` rejects any other version, so older runs
  can't be continued. Run-scoped autoloads extend `RunStateOwner` (`run_state_key`, `capture_run_state`,
  `apply_run_state`) and are listed once, in restore order, in `RunSaveManager.run_state_owners()`.

## Chefs

Each chef is a `ChefDefinition` in `resources/chefs/<id>.tres`, listed in `ChefRegistry.CHEF_PATHS`:
name, selection portrait (`icon`), in-game portrait (shown above the gold panel), ability text,
a starting deck (`deck_stations`, `kit_swaps`) and a `perk`. The perk is a script in `resources/chefs/perks/` extending `ChefPerk`;
its tunable numbers are `@export` fields set in the chef's `.tres`. Game systems call the bound chef
through `GameManager.chef` (`ChefRuntime`), which forwards to the perk's hooks: starting gold, card
pool filter (`CardCatalog.get_draw_pool()`), output scale, after-trigger, Meal +Mult, Meal served,
Hour/Day start, a played card placed (`on_card_placed`: Fishmonger Garnishes each Seafood), station
level thresholds (Pitmaster, Chef de Cuisine; FLAGGED, no effect since serve leveling was removed,
chef rework pending), keeping every offered perk
(`takes_every_station_pick`, Chef de Cuisine), merchant slots and free rerolls.
Add a hook to `ChefPerk` + `ChefRuntime` when a new chef needs one.

Starting decks hold one copy of every Ingredient and Kitchenware the chef can see
(`CardCatalog.get_draw_pool`) and no Meals (Meals are owned, see Fresh Board). The home Station's kit
Meals (`SPECIALITY_MEAL_COUNT`, kit order, swaps applied) lead Day 1's Meal offer; chefs whose home
Station is rolled (Restaurateur, Chef de Cuisine) get a random offer. The kits' Ingredient, Kitchenware
and random entries are no longer dealt. Station kits (`resources/station_kits/*.tres`, `StationKit`): one ordered
list of 9 card ids or random entries (`random:kitchenware`, `random:ingredient`, `random:<ingredient tag>`)
per Station type, used as a mini (first 5), small (first 6) or full (all 9) kit. `deck_stations` lists
`"<choice>:<size>"` entries, home Station first: a Station id, ids split by `|` to roll one, or `any`.
`kit_swaps` (`"<station id>:<slot>=<card id>"`) replace kit slots with a chef's signature cards.
`ChefRegistry.build_starting_deck` builds it in the `starting_deck:<chef id>` RNG stream, so a seed
deals the same deck. An empty `deck_stations` deals the full set with no Meals.

### Chef unlocks

Design: the project doc "Flavour Pass: Chef Unlocks Design". Only the Sous Chef is open on a new
profile. Every other chef unlocks on a won run (any chef, any difficulty) that meets its rule in
`ChefProgression.chef_unlocks()` (`ChefUnlockRule`): Sommelier, Forager, Fishmonger, Pitmaster and Pastry Chef need a Bar,
Cold, Fish, Grilling or Pastry Station on the board at the win; Restaurateur 100+ Gold held at the win
(`EconomyManager.amount`, after the last Day's completion Gold); Chef de Cuisine a win with each of
the other 7. One win can unlock several. The same table gives the chef selection screen's condition
text (`get_unlock_condition_text`) and the run-end check (`check_chef_unlocks`).

- Stored in the `unlocks` section of `collection_stats.json`: `chefs` (unlocked ids) and `won_chefs`
  (ids won with), written in the run-end merge on a win. Wins from before chef unlocks don't count
  (the `chefs` stats section is not read). Stored unlocks never lock again. Unlock all opens every
  chef (`ChefProgression.is_chef_unlocked`).
- The chef selection screen still steps through all 8 chefs. A locked one shows LOCKED, its
  condition and a black silhouette (`LayoutDetails.locked_silhouette_color`), no chef level, Level 1
  only, and Play disabled (`_start_new_run` refuses it too). Bots and `--chef=` ignore the lock.
- **Seeded runs count for nothing** but run history: `CollectionStats.finish_run` and
  `finish_abandoned_run` (reading `run_rng.is_seeded_run` from the save) skip the whole merge, so no
  stats, chef XP, difficulty or chef unlocks. This applies to every future unlock too.

### Content unlocks

`ContentUnlocks` (`scripts/helpers/content_unlocks.gd`) lists content that starts locked; chefs keep
their own rules above. `RUN_END_UNLOCKS` opens on any run that ends in a win or a loss (not an
abandoned one): for now only the Tasting Spoon Technique, a test placeholder. A locked Technique is
never drawn (`TechniqueCatalog.draw`) and the Collection doesn't list it (`get_unlocked`). Unlock all,
the bots, fuzz and CI ignore the locks. Stored in the `unlocks` section of `collection_stats.json`:
`content` (unlocked `UnlockedItem` keys, `kind:id`) and `pending` (chefs and content unlocked but not
shown yet), written in `CollectionStats.finish_run`, so seeded runs unlock nothing. The main menu and
the chef selection screen (New Run from the game-over screen) show `pending` first, over the
background alone (`UnlockReveal.show_pending`, `scenes/ui/unlock_reveal/`: one item per Continue; keys
and pad buttons don't reach the screen behind), then clear it and fade the screen in.

## Collection screen

`scenes/ui/collection/collection.tscn`: a menu of six collections, each a page with a tile list
(`collection_tile.tscn`) on the left and a parchment detail panel (`detail/collection_detail.tscn`,
built from the small section scenes in `detail/`) on the right. Looks live in those scenes.
Meal history comes from `resources/meal_lore.json` (`MealLore`). The right stick scrolls the detail
panel through its `PadMenu` scroll target hook (`get_pad_scroll_target`).

`CollectionStats` (autoload) keeps lifetime stats in the profile's `collection_stats.json`, separate from the
run save: Picked (Merchant buys, pack picks, card picks), Wins with (in the final deck / roster / belt
/ board at a win), Times served, Station Times set, Chef runs, wins, best Day and top level won.
A run's counts gather in memory, ride in the run save (`collection_stats` key) and merge into the
file once when the run ends (`RunHistoryManager.archive_finished_run`, or
`finish_abandoned_run` from the save). Headless runs, seeded runs and `PlaytestContext.skip_presentation` (bot, fuzz, CI) never
count or write. Story unlocks at 30 lifetime serves, Fun facts at 50 (`STORY_UNLOCK_SERVES`,
`FACTS_UNLOCK_SERVES`). Unlocks are stored, so they never lock again. A Meal with
`hidden_until_discovered` shows as "???" until it has been in the deck (none are hidden now).

Chef XP and levels (`ChefProgression`, `scripts/helpers/chef_progression.gd`; design: the project doc
"Flavour Pass: Meta Progression Design"): XP is per chef, kept as `xp` in the chef's stats entry and
added in the same run-end merge: 10 per Day cleared plus 50 on a win, x (1 + 0.1 per difficulty level
above 1). Abandoned runs pay the Days cleared. Six levels at 0/100/300/600/1500/3000 total XP (5 and 6
set by the user, the rest untuned). Rewards per chef live in `resources/chef_rewards.json` (signature
cards, bio parts, outfit, each with its chef level) and bio text in `resources/chef_bios.json`; both are
empty until content is written. The chef selection screen shows the chef level and EXP bar
(`layout_details`). The Collection chef page adds, below "Your stats", Signature cards, Bio and
Alternate outfit (`detail_signature_cards`, `detail_bio_section`, `detail_outfit_section`), always:
rewards not written yet show locked at their design level (`ChefProgression.SIGNATURE_CARD_LEVELS`,
`BIO_PART_LEVELS`, `OUTFIT_LEVEL`). Reaching a signature Meal's level marks it discovered. Debug builds show placeholder rewards on the
Pitmaster with `-- --chef-rewards-placeholder` (`resources/debug/chef_rewards_placeholder.json`);
the content check validates both sets. Signature cards do not enter the card pool yet.

## Player profiles

`ProfileManager` (`scripts/autoload/profile_manager.gd`, first in `[autoload]`; design: the project doc
"Flavour Pass: Player Profiles Design") owns three numbered profile slots. Each is a folder,
`<root>/profiles/<slot>/`, holding `run_save.json`, `collection_stats.json`, `lifetime_stats.save`
(`MetaProgressionManager`), `run_history.json`, `tutorial_progress.save` and `profile.cfg` (summary for
the profile screen, last chef shown, `unlock_all`). `<root>/profiles.cfg` holds the active slot;
`user://game_settings.save` stays shared. Every save owner asks `ProfileManager.path(file)` and has a
`reload()` that `switch_to` / `delete_slot` call; never hard-code a `user://` save path. A slot's folder is
created on its first write (`AtomicSaveFile` makes missing folders), so an empty slot is valid and
reads as defaults. Saves from before profiles are not migrated.

- `config/use_custom_user_dir` is on: `user://` is `%APPDATA%\FlavourPass` (playtest reports land
  there too). Editor runs (Play in the editor, CI, the bot) use root `user://dev/`
  (`OS.has_feature("editor")`), so an exported build on the same PC opens on fresh profiles.
- Main menu: the Profile button (bottom left) opens `scenes/ui/profiles/profile_panel.tscn`, three
  `profile_slot_card.tscn` cards: Select, Delete and, on the active card, Unlock all. Delete and Unlock
  all each ask twice (`profile_confirm_panel.tscn`). Switching happens on the main menu only. The
  developer menu's Reset progression deletes the active slot; Open save folder opens the root.
- **Unlock all** sets one flag per profile; it never fakes stats or XP. Every lock must check
  `ProfileManager.is_unlock_all()`: chef rewards go through `ChefProgression.reward_level_for_xp`
  (the XP bar keeps the real level), Meal Story, Fun facts and "???" through
  `CollectionStats.get_meal_stats`, difficulty levels through `ChefProgression.highest_unlocked_difficulty`, chefs through
  `ChefProgression.is_chef_unlocked`. A new lock (difficulty gates, card unlocks) must check it too and
  get a line in the content check's `_check_unlock_all`. Unlock all also turns off Steam achievements
  for that profile, once achievements exist. Tests force it with `ProfileManager.unlock_all_override`.
- Headless runs never write `profile.cfg` or `profiles.cfg`. Play time counts while the game is open and
  is written only for a slot that already has a folder.

## Controller

`InputManager` (`scripts/autoload/input_manager.gd`) registers the pad bindings (`BINDINGS`: A
`pad_confirm`, B `pad_back`, X `pad_sell`, Y `pad_alt`, View `pad_view`, LB/RB `pad_page_prev/next`,
D-pad and left stick, right stick scrolls, Start pauses), tracks pad vs mouse and names buttons for
Xbox, PlayStation and Nintendo pads (`BUTTON_NAMES`). Menus join `InputManager.MENU_GROUP` through `PadMenu.register` (optional focus,
active, scroll and board view hooks) and take the pad while open. `GamepadGameplayController` (`scripts/gamepad_gameplay_controller.gd`) plays a
run: LB/RB switch area (hand, board, condiments, Technique row), A acts, B backs out, X sells (press
twice; in the hand it ends the Turn, press twice), Y shows Station info on the board (in Prep it opens the Station picker, at the Night it gives a free level) and discards the
hand in the hand area (one press), View opens the deck viewer from any area (View or B closes it).
`ControllerHintBar` lists the buttons for the current area, top center just under the Technique row.
`PadPrompt.attach` pins a button badge beside a control (End Turn X, Discard Y, the deck pile View).
Themed buttons take their focus look from `main_theme.tres` (the project theme); custom items
(cards, board cells, slots, shop items, Station picks, Collection tiles) draw their own.

## Text size

The layout is 1920x1080 (`canvas_items`, aspect `expand`), so a Steam Deck's 1280x800 shows it at 2/3
and gives a 1920x1200 layout area. Rules for new UI (`UiText`, `scripts/helpers/ui/ui_text.gd`):

- **18** for anything a player reads during play, **14** as the hard minimum (minor labels, chips,
  badges), at 100%. That draws 12 px and 9.3 px on a Deck. Debug and developer screens are exempt.
- Sizes live in the project theme `themes/main_theme.tres`: default and Label 18, Button 18, type
  variations `BodyLabel` (18), `SmallLabel` (14), `HeaderLabel` (24), `SmallRichTextLabel` (14).
  Use a variation or the default instead of a `theme_override_font_sizes` under 18; a scene override
  under 14 fails the content check ("Text size"). Larger heading overrides in scenes are fine.
- Sizes set in code: `UiText.set_font_size(control, name, base)` (base = size at 100%), or
  `UiText.size(base)` / `UiText.sizef(base)` for text that fits itself or BBCode `[font_size]`; those
  refit on `EventBus.text_scale_changed`. Card floats and score readouts scale too (`floating_text.gd`;
  the user's call, untuned: drop the `UiText.sizef` there to stop it).
- **Text size setting** (Settings, under Frame rate): `GameSettings.text_scale`, 100% or 125%
  (`TEXT_SCALES`), saved in `game_settings.save` as `text_scale`. It scales text only, never the
  layout (no Stretch Scale). `UiText.apply_scale` rescales the project theme, every scene font size
  override (kept as the node's base when it enters the tree) and `set_font_size` sizes at once; no
  restart. First launch, or a save without the key, picks 125% on a screen 1280x800 or smaller,
  else 100% (`default_text_scale_for`, untuned proposal).
- Boxes grow with their text: containers and autowrap, no fixed heights around text. Card faces can't
  grow: their sizes scale with Text size and shrink to fit with a floor of 14 (`card_face.gd`). A
  placed card's tile panel shows its full rules text at body size; a hand card's hover shows only
  its keyword tooltips.
- Check by pixels, not `font_size`: `scenes/debug/screen_tour.tscn` opens every player screen in a
  1280x800 window and saves a PNG plus a JSON of every visible text control per screen; run it with
  `user://` redirected (`APPDATA=<scratch>` on Windows):
  `godot --path . --resolution 1280x800 res://scenes/debug/screen_tour.tscn -- --out=<dir> --text-scale=1.25`
  (`--only=<names>` for a few screens). `python scripts/debug/measure_screen_text.py <dir>` crops the
  text and lists the smallest drawn heights. Gimbot draws its body height at about 3/4 of the
  on-screen font size (18 at 100% on a Deck: 12 px font, 9 px ink).

## Steam

`SteamService` (`scripts/autoload/steam_service.gd`, right after `ProfileManager`) starts the
GodotSteam GDExtension (`addons/godotsteam/`) at launch with `steamInitEx(app_id, true)`. App ID:
`DEV_APP_ID` (480, Valve's Spacewar test app) in debug and editor builds, but only while
`DEV_STEAM_ENABLED` is true (off for now, so Steam doesn't show you as playing Spacewar), `RELEASE_APP_ID` in
release builds, which is 0 (don't start Steam) until the Steam Direct app exists. It does nothing
in headless runs (CI, bot, fuzz) or when the `Steam` singleton is missing, and with no Steam client
it prints one line and stays off; `is_active()` says whether it started. It reaches `Steam` through
`Engine.get_singleton`, so builds without the extension still compile.
`show_text_keyboard(field)` opens Steam's floating keyboard beside a field (Big Picture and the
Deck only); the seed field calls it on focus while a pad is in use. Achievements, Steam Cloud saves
and rich presence wait for a real app ID.

## Conventions

- Autoloads live in `scripts/autoload/` (registered in `project.godot`). `GameManager` keeps round
  and Turn flow, score counters, the selected chef and difficulty, the `ChefRuntime` binding (`chef`),
  `compute_hour_turn_contribution`, TileCard activation tracking (`turn_stamp`) and the debug round
  jumps. Split out of it, all loaded before it: `CardCatalog` (every TileCard by id,
  `get_tile_card_by_id`, `tile_cards_pool`, `get_draw_pool`), `GameClock` (`game_speed`,
  `game_speed_changed`, `set_game_speed`, `create_pauseable_timer`) and `PlaytestContext`
  (`skip_presentation`, `playtest_real_day_flow`, `playtest_play_full_day`,
  `playtest_simulating_hour`; shipped UI reads `skip_presentation`, so it is not under
  `scripts/debug/`). The run peaks behind lifetime stats (`peak_*`, `record_peak_gold_held`,
  `record_turn_segment_peaks`) live on `RunLedger` and are saved there (save version 9).
- Data classes live in `scripts/data/` (`class_name X extends RefCounted`, typed fields, `from_dict`,
  and `to_dict` only when saved): `NextStationGift`, `PendingPack`, `RunSnapshot`, `ChefUnlockRule`,
  `ChefWinInfo`, `ChefSignatureCard`, `ChefBioPart`, `ChefOutfit`. Rule: a record with fixed named
  fields that crosses function or file boundaries is a typed class, converted to and from a
  Dictionary only at the save or file boundary. A plain `Dictionary` stays for free-form data and
  serialized output (save sections at the boundary, JSON read from disk, playtest report JSON, run
  history entries). Never put shipped code's classes in `scripts/debug/` (the export presets exclude it).
- Card definitions: `resources/cards/**` (`.tres` + optional `.gd` behaviour); Meals sit by course in
  `resources/cards/meals/<course>/<meal_id>/` and their icons in `assets/icons/food/meals/<course>/`
  (`appetizers`, `mains`, `sides`, `desserts`, `beverages`); the card loader walks folders recursively. Techniques in `resources/techniques/`,
  condiments in `resources/condiments/`, stations in `resources/stations/`.
- **OPEN ISSUE, card borders (user, Dec 23 2026: revisit later, consider fixing it outside Godot, in the
  source art).** Tilted cards showed stair steps on their border lines: the art ran to the edge of its image
  and is drawn at about a third of its size. For now the four `assets/card/card_<type>.png` were padded by
  script (8 px clear margin per side) and import with mipmaps, and `Background` in `card_face.tscn` uses the
  Linear Mipmap filter and is 2.7 px larger than the card per side. To consider: re-export the cards from the
  source files with the margin built in, nearer the size they are drawn at. Remind the user when card art
  or card visuals come up.
- Animated controls: set the centre pivot in the scene (`pivot_offset_ratio`), never `pivot_offset = size * 0.5`
  in code. A control inside a container animates `offset_transform_*` (`offset_transform_enabled` set in
  its scene), since a container re-sort resets its own position, scale and rotation.
- Change scene only with `ScenePaths.go_to(path)`, never `SceneTree.change_scene_to_*` (the content check fails
  on it): it frees the old scene as it leaves the tree, so nothing there awaiting a frame, timer or animation
  resumes without a viewport. Autoloads outlive the run screen: one that awaits something mid-run must drop it on
  `EventBus.run_scene_closed` (`RoundFlow`, `GameManager`, `CondimentManager` do), or it carries on into the next run.
- GDScript warnings are treated as errors in this project — keep types explicit
  (e.g. avoid constants inferred from Variant).
- Don't commit `.godot/`, `.cursor_video_frames/`, `tools/` or `docs/` (see `.gitignore`).

## Meals

Design: the "Plan B with Grain" tab of the project doc "Meal Families Rework"; player wording lives in the
Meals rework player text doc and wins on wording. All numbers untuned unless the doc says the user set them.

- 8 Ingredient kinds, 4 cards each: Vegetable, Fruit, Meat, Seafood, Dairy, Sweet, Seasoning and Grain
  (Flour, Bread, Rice, Pasta). Kind rules live in `IngredientKindRules`: Seasoning gives adjacent
  Ingredients +5 Flavour, Grain gains +5 Flavour for each Meal on its Station. "Adjacent" in kind
  rules crosses Stations: a neighbour counts whichever Station cooks, unless it is disabled or blocked
  (`BoardQuery.SeatFilter.PRESENT`, `IngredientKindRules.neighbours_of_kind`).
- Every Meal has a `course` (`MealCard.Course`: Appetizer, Main, Side, Dessert, Beverage) and a `family`
  (`MealCard.Family`: Meat, Seafood, Vegetable, Fruit, Sweet, Dairy, Grain). Course values are saved as
  ints in the `.tres`: append only (1, 2, 3, 4 and 7 are retired old categories).
- A typed Station takes only Meals of its home families; a Station with no type takes any Meal (see
  Stations). Families have no
  rules of their own any more. Course rules (`MealCard`, "Course rules and Station perks"
  region; text in `MealRules`) work on any Station. A Main's recipe Ingredients gain +10 Flavour, once per Main: Meals
  claim recipe cards in slot order (`MealCard.claimed_recipe_cards`). Beverages get x1.10 at serve.
  Side bonus: the other Meal on a Side's Station gains +2 Mult (+4 if it is a Main).
- Mult given to a Meal is Garnished with that Meal; Mult given to a Station is not. Next Station Meals
  (Guacamole, Tapenade, ...) leave gifts in `RunLedger.next_station_gifts`, landed by
  `MealRules.apply_next_station_gifts` when that Station starts cooking. "Next Station" follows board
  position; "Turn N" follows cook order (`MealRules.cook_turn_for_segment`). Waiting +Mult shows on the
  Station badge (`NextStationChip`) and on the idle `RatingPanel`.
- `RunLedger.serves_today` (course, family, segment, Turn) backs the "earlier today" Meal effects.
- Hover UI: the recipe tooltip shows only "Recipe" and the recipe with "Any X" slots (family and
  course are on the card and in `MealRulePanel`);
  `MealRulePanel` (bottom right, `EventBus.meal_rules_hovered`) shows the course rule. Board Ingredients a Main counts carry no badge.
- Meal abilities that help Meals served later (Dec 2026 meals pass): a Meal's `serve_boosts(tile)` are
  stored on its `RunLedger.serves_today` entry (`MealCard.serve_boost(target, flavour, mult, garnish)`,
  targets `main`, `meat_main`, `pasta`, `next_meal`, `next_main`, `next_seafood`). A matching Meal reads them
  in `received_mult` / `received_flavour`; `next_*` ones are used up when it serves. The Appetizer course
  rule is one of them (Mains later today +1 Mult, nothing for itself). Guacamole is a Side now (`side_flavour_for`),
  Soda gives Flavour to later Mains and Sides (`reach_flavour_for`), Pancakes count Nights on the board
  (`on_night_passed`).
- Station perks target Meals by `target_meal_courses`, `target_meal_families` or
  `target_next_station_meals` (`StationPerk.matches_meal`).
- The playtest bots don't know the course or Next Station rules yet (what-if Turns still see them).

## Stations

Design: the project doc "Flavour Pass: Stations PR 1 Spec", then the "Agreed plan" tab of "Fresh
Board Each Day" (types set in Prep, home families, type levels). All numbers untuned.

- Setups (`StationType`: `required_counts`, `distinct_tags`, `required_card_ids`), 3 cards
  each: Grilling 1 Meat, 1 Seasoning, 1 Kitchenware; Fish 2 Seafood, 1 Seasoning; Cold 2 Vegetables, 1 Fruit; Roasting 1 Meat, 1 Vegetable,
  1 Grain; Pastry 1 Sweet, 1 Dairy, 1 Grain; Bar 2 Fruit, 1 Sweet; Sauce 1 Seasoning, 1 Dairy,
  1 Kitchenware; Fry Deep Fryer and 2 different Ingredient kinds. Kitchenware is needed only where listed.
- Types are set by the player in Prep (the Station picker below; a right click on the badge resets the row to no type), never formed or switched
  by cards. A type's rules work only while the row's regular spots meet its setup (`setup_met`; the badge
  dims and shows the icons of the cards the setup still lacks along its top edge
  (`StationType.get_missing_icons`, refreshed on `EventBus.station_setups_evaluated`); becoming met
  it flashes brighter, then settles on the type's color; the Station menu says so too). A type is on one row at most (`is_type_taken`). Board spots keep
  their default look whatever the type (no type tint; `StationBoardOverlay`).
- **Station picker** (`StationPicker`, `scenes/ui/station_picker/`; user, Dec 22 2026): in Prep the badge
  lightens slightly under the mouse and a click on it (the pad's Y on the row) hides the tooltip and opens the
  list: "No station", then every type with its setup, count and level (`StationMenuEntry` in a
  `StationPickerRow`); one on another row is dimmed and can't be picked. Picking a line sets the type and closes
  it. It closes with no change on a click outside, Esc or B, a right click, a card being picked up,
  the same badge again, or the end of Prep; another badge moves it. Badges show no tooltip while it is
  open, and tutorial tips wait (`TutorialOverlay._is_board_idle`). It sits after `PauseMenu` in
  `main_ui.tscn`, so Esc reaches it first.
- A type change plays `type_change` on the badge (`TypeChangePlayer`, `station_badge_animations.tres`, 0.2 s,
  untuned; preview it in `station_badge.tscn`): the color it settles on wipes in left to right
  (`station_badge_wipe.gdshader`, one `progress` for every colored part), the name types in, the icon and
  the missing setup icons pop. Returning Meals emits station signals before `station_type_changed`, so the badge
  waits (`StationManager.is_changing_type`). None on load, a new run or with `skip_presentation`.
- Home families (`StationType.home_families`, `is_home_to`): on a typed Station a Meal goes only
  where the type is home to its family; a Station with no type takes any Meal (user, Dec 22 2026;
  `StationManager.is_meal_home`, checked by `TileCard.can_place_on_tile` and `MealManager.can_place`).
  Any number of rows can have no type. Such a row has no setup, perks or level bonus and takes no free
  Night level, and a difficulty-locked second Meal slot stays shut on it. Setting a type sends back the
  Meals not at home there; clearing one keeps the Meals, except one on a second slot that shuts again
  (`StationManager._return_away_meals`). Grilling
  Meat; Fish Seafood; Roasting Meat and Vegetable; Cold Vegetable and Fruit; Bar Fruit and Sweet;
  Pastry Sweet and Dairy; Sauce Dairy and Seafood; Fry Meat, Seafood and Vegetable. Grain Meals are at
  home on every Station. Stations have no family rules (the old `FamilyRule` passives are gone).
- Levels belong to the type (`StationManager._type_progress`, saved as `type_progress`): `START_LEVEL`
  plus its free levels (`add_free_level`, `free_levels`), and nothing else (user, Dec 18 2026: serving
  Meals no longer levels a Station). Free levels come from the Night (2, at most 1 per type a Night,
  see Fresh Board Each Day) and the Promotion event perk (+3, not capped). No level cap. Each level
  above 1 gives the type's matching cards `StationType.LEVEL_FLAVOUR_PER_LEVEL` (+15) Flavour (the
  authored `level_perks` give the targets and text; Roasting uses the same ladder) and adds
  `LEVEL_MULT_STEP` (+1) Mult to the Station when it cooks. A row crossing level 3 with a
  difficulty-locked Meal slot plays the unlock (`EventBus.meal_slot_unlocked`, from `add_free_level`).
  Pitmaster's and Chef de Cuisine's threshold hooks (`level_thresholds`) are FLAGGED: they no longer
  do anything until the chef rework. The first time a type reaches level 3 (`CHOICE_LEVEL`) and level 6
  (`CAPSTONE_LEVEL`), the player keeps one of its `choice_options` /
  `capstone_options` (Chef de Cuisine keeps both): `StationManager` queues the pick (saved as
  `pending_picks`, the levels done as `picks` in `type_progress`), `EventBus.station_choice_requested`
  opens `StationPerkPick` (`scenes/ui/station_perk_pick/`), the Turn waits on it
  (`BoardTurnResolver._wait_for_station_choices`) and `resolve_choice` keeps the perk in `PerkManager`.
  Owned perks join `get_active_perks` for their type.
- Level 3 and 6 picks (`StationPerk`): `title` is the name shown (pick screen, Station menu,
  Collection), `description` only the rules text, never a name or an "On <type>:" prefix
  (`PerkManager.title` / `description`; `full_text()` for one-line lists). `enabled = false` marks a
  "WIP" placeholder: it can be picked but does nothing (`get_active_perks` skips it; the human bot
  picks it last). Station perk text and numbers: the Station perks doc. A perk can rename a card
  everywhere while owned (`StationPerk.card_name`, read by `Card.name`: Seasoned Grill's Wagyu Beef)
  and act once the cooking Station's cards are done (`on_station_finished`, before the Techniques'
  after-the-cards phase: the Sauce x1.75 Mult).
- Station menu (badge hover on a typed row; one with no type shows a "No station" text tooltip): level perk and perks taken in House Specials, a status line
  for an unmet setup, and "Extra Flavour and Mult": `StationManager.get_bonus_breakdown` lists each
  source (the level's +Mult, the level perk, each perk, other Stations, the Station
  above) with its Flavour (before multipliers), +Mult and output scales right now.
- **Bin It is HIDDEN** (`CondimentManager.BIN_IT_UI_HIDDEN`, Dec 2026): no belt slot, no Merchant item. The code, count and saves stay until it is decided whether to bring the feature back or remove it. Set the flag false to show it.
- Bin It (`CondimentManager`, `resources/bin_it/bin_it.tres`): a separate item, not a condiment. It
  destroys a board card, has no carry limit, each run starts with 2 (`BIN_IT_START_COUNT`), and sits in
  the belt's fourth slot (`BIN_IT_SLOT`, with a count). The Merchant always sells it after the
  condiments: 2 Gold, +1 for each one bought in the same visit. It never counts as a condiment use.
  Throw Out was removed. The bots buy one when they have none and gold to spare, and bin their weakest
  card when the board is full.

## Events

`EventManager` (`scripts/autoload/event_manager.gd`): one event on each of Days 3, 6 and 9, all
different, picked at run start. In Endless
Mode one every 3 Days after Day 12 (15, 18, ...) from the Day 9 pool, never the same twice in a row. Design: the project doc `claude/event-rework-design.md`.
Numbers untuned unless the doc says the user set them.

- Blackout (6, 9): each Turn, 2 cards on the Station that cooks that Turn are disabled.
- Fading Station (3, 6, 9): one Station, named at Day start, has its Ingredient output halved all Day.
- Shift Shuffle (6, 9): the Techniques shuffle seats at the start of every Turn
  (`TechniqueManager.permute_slots`, seeded) and go back at Day end; they can't be moved that Day.
- Short Prep (3, 6, 9): only 2 cards can be played each Turn (`DeckManager.plays_per_hour`).
- Wages Due (3, 6): lose 4 Gold at the start of every Turn (`EconomyManager.lose`, not spending).
- Full Service (9): a Turn under 20% of the Day's target scores nothing
  (`GameManager.compute_hour_turn_contribution`).
- Reverse Service (3): Stations cook bottom up (`Board.get_cooking_segment_for_hour`).
- Out of Stock (3, 6, 9): 2 Ingredient kinds the deck holds, never both from one Station's setup,
  aren't drawn that Day (`DeckManager._draw_one` skips them).
- 86'd (6, 9): the 2 most-served Meals on the board (this run's serves) can't be served.
- Bad Review (3, 6): unless the goal is met by the end of Turn 3, every locked card (last Night's locks,
  tinted all Day) leaves the board at Day end, back into the draw pile, so the Night can't lock it again.

86'd goes through `EventManager.is_card_blocked(cell)`, read by
`Board.is_tile_card_active` and `MealCard.is_serving`. Day-start picks that read the board run
in `EventManager.on_day_started` (from `RoundFlow._finish_transition`); Day-end effects in
`on_day_ended` (from `GameManager._complete_current_round`). Removed: Rush Hour (Nov 2026), Sealed Plates and No Repeats (Dec 2026). A save
that scheduled it, or an event no longer legal on its Day, gets the first legal unused event instead.

