extends Node

## Presentation and playtest flags. Production UI reads skip_presentation to skip awaits, so this
## lives outside scripts/debug/ (which the export presets exclude). CollectionStats and the profile
## code rely on headless, seeded and skip_presentation runs never counting.

## Headless playtests skip UI awaits, card-pick panels, and round-flow screens.
var skip_presentation: bool = false
## Headless playtest bot plays the real day: card picks, day end, and RoundFlow steps.
## Without it, headless runs stop at the goal and the caller owns the round loop.
var playtest_real_day_flow: bool = false
## Playtest power mode plays every Hour even after the goal. The real game ends the day at the goal.
var playtest_play_full_day: bool = false
## Playtest bot lookahead. A what-if Hour resolves, then finish_turn_processing commits nothing.
var playtest_simulating_hour: bool = false
