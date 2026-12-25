# Offline medium candidate b3

Use the [offline contract](strategy-contract.md) at d413e65. The game keeps all four legacy strategies. This candidate has no menu mapping. Keep the seat at medium difficulty for the matching diagnostic profile. An empty profile uses the existing medium base style. Named presets and seeded per-seat draws use the same work limit. The caller owns assignment and keeps it fixed for the match.

```gdscript
const Policy := preload("res://scripts/ai/medium/strategy.gd")

func choose(game: PokerRound, sample_seed: int, action_seed: int) -> Dictionary:
    var request := AiStrategy.candidate("medium", Policy.VERSION, Policy,
        sample_seed, action_seed, Policy.SAMPLES, 1)
    return AiDecision.decide_offline(game, game.current_player_index, request)
```

Apply the choice through `PokerRound.apply_action()` and reject an empty or illegal result.

- Before the flop, the 169-class table supplies position, live count, effective stack and previous raises. One draw determines participation and aggression. Open to 2.5 BB (2 BB through 15 BB effective), then target 3× a raise or 2.4× after multiple raises within legal limits. Repeated raises and larger commitments reduce speculative calls. AA and KK always continue.
- Later streets infer clockwise opponent ranges from the last ten public actions of this hand. Each 20-world Monte Carlo batch feeds every legal ActionEV option, with identical targets deduplicated by ActionEV. EV includes eligible pot layers and incremental cost. The model allows one fold/call response and then checks down. It can overvalue overbets when actual opponents re-raise.
- Complete batches, including a smaller final batch, contribute by world count. Each checkpoint reuses the same action RNG starting state for category and size selection within 0.20 BB of the estimated best. The comparison uses 200 samples for every style. The calibration script can request up to 400. Depth zero after the flop gives check/fold. Deadlines are cooperative. A range update or a batch can run past the deadline, and P0 discards late results.

## Timed decisions

The b1 preflop, likelihoods, decision rule and 20-world random stream stay fixed.
A decision constructs the cumulative distribution once after applying every
observation and then treats class weights as read-only. For a fixed board, two
holdings with the same ranks have the same made-hand value unless a flush is
possible. Only one suit can reach five. When it does, the cache key records
which of the two ranks has that suit. Every cache miss calls the original
HandEvaluator-based feature. Draw potential is still evaluated per holding.
Only board prefixes from the current isolated snapshot share the cache.

With a deadline, save an initial ActionEV result for the first four worlds.
Rewind the response RNG and score all twenty, including that prefix, once for
the running average. Reset the action draw at every checkpoint. Leave 5 ms plus
125% of the preceding batch time before starting another full batch. The
first expansion uses the cost projected from the four-world evaluation. When
only a prefix fits, b3 samples the usual batch, then scores a multiple of four
from its start. Every option sees all the same worlds. The last checkpoint
can therefore have fewer than 200 samples. The candidate scores and action
RNG follow the original ActionEV path. The equity diagnostic reuses the
HandEvaluator results ActionEV prepared for those same worlds, counting wins
and split shares separately to match MonteCarlo's operation order.

The per-phase probe uses 15 deliberately busy 2/4/6-player positions, including
a capped big blind. Without the made-hand cache, the two six-player river
positions spent 301.6 and 301.9 ms just building ranges and completed no
checkpoint. With the cache in b2, that phase took 83.7 and 80.1 ms. Both completed
100 samples in 258.1 and 263.1 ms overall. All 15 runs returned 100–200
samples within 285 ms on this host. The probe is diagnostic and cannot
establish the required tail quantiles.

Two diagnostic b2 vs b1 batches of 120 hands per arm at 300 ms changed only
four outcomes. b2 lost 3.03 and 7.38 BB/100 relative to b1. In three hands,
b1 had no usable result and checked while b2 bet the river. On 12 fresh
hidden deals per spot those bets earned −4.54, +0.48 and −10.60 BB relative
to checking. The remaining flop size change broke even on the same probe.
The b1 response model may overestimate fold equity in multiway pots. No
action thresholds, preferred sizes or extra errors were introduced to
recreate deadline-induced checks. The b3 fixed-work comparison across
24 decisions (two deals at each street and 2, 4 and 6 seats) reproduced
the b1 choice, estimates and both RNG states with 200 samples.

## Reproduction

Run after a headless editor import using Godot 4.7.2 with an isolated home. No player data is needed.

```sh
export HOME="$(mktemp -d)"
godot --headless --path . --import
godot --headless --path . -s tests/medium/strategy_test.gd
godot --headless --path . -s tests/medium/timing.gd
godot --headless --path . -s tests/medium/calibrate.gd
for style in balanced default; do
  for pair in 'medium hard' 'b medium' 'b hard'; do
    godot --headless --path . -s tests/medium/paired.gd -- "${pair% *}" "${pair#* }" "$style" 48
  done
done
godot --headless --path . -s tests/medium/paired.gd -- b simple default 48
godot --headless --path . -s tests/ai_foundation_test.gd
godot --headless --path . -s tests/test_runner.gd
```

On 256 fixed action seeds, 87s folded 67 times first to act six-handed, 10 times on the button after three folds and 7 times heads-up on the button. KQo folded 67 times facing one raise and 170 times facing two. Heads-up KQo raised 240 times as TightAggressive and 129 as CallingStation. Seed 910 reached showdown with the candidate acting on all four streets against a passive seat.

## Historical b1 calibration

Godot 4.7.2, Apple M5 Max, concurrent local work. Two deals (81031 and 81129), two and four seats, flop through river, four sampling seeds per position. SD is the mean within-position sample standard deviation of the highest estimated EV. Gap is the average difference between the reference best and the selected action, using three independent 400-world reference draws per position with the ten-action model. Each trial replays 16 action seeds. These measure model stability, with no guarantee of real winnings.

| Worlds | History | Margin (BB) | SD (BB) | Gap (BB) | Mean / p95 ms |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 120 | 10 | 0.20 | 0.5261 | 0.1507 | 280 / 583 |
| **200** | **10** | **0.20** | **0.4332** | **0.1056** | **372 / 623** |
| 320 | 10 | 0.20 | 0.4013 | 0.0366 | 522 / 845 |
| 200 | 4 | 0.20 | 0.4081 | 0.0901 | 361 / 614 |
| 200 | 20 | 0.20 | 0.4447 | 0.1159 | 381 / 708 |

The 200-world default captures most of the observed SD reduction. 320 had the smallest reference gap but cost another 150 ms on average. Four observations scored slightly better on these small tables but can omit seats in a single six-player round. Ten retains that coverage and twenty added cost with little support in these short histories. At 200/10 the gaps for margins 0, 0.20 and 0.39 were 0.0920, 0.1056 and 0.1091 BB. They selected a lower estimated EV in 0, 243 and 299 of 768 draws. The middle margin keeps preset variation while limiting estimated cost. These are provisional engineering choices.

## Historical b1 same-deal comparisons

Each row uses the same 48 deals (351000–351047), both seat assignments, 1,000 chips and 10/20 blinds reset per hand. `b` is the candidate. Other names are legacy. Default hard draws a named preset per seat from a separate seeded stream. Simple always keeps its original empty profile. Intervals resample 48 whole seat pairs with replacement 20,000 times (Python Random seed 81707, percentile ranks 500 and 19,500). The samples are too small to rank the strategies.

| Left vs right | Style | Left BB/100 | Exploratory 95% interval |
| --- | --- | ---: | ---: |
| medium vs hard | Balanced | −135.57 | −348.49 to 50.05 |
| medium vs hard | Default | −142.76 | −427.24 to 141.51 |
| b vs simple | Default | +34.74 | −42.71 to 102.86 |
| b vs medium | Default | +200.47 | −140.78 to 551.51 |
| b vs hard | Default | +120.94 | −105.78 to 369.53 |
| b vs medium | Balanced | +293.02 | −9.43 to 612.92 |
| b vs hard | Balanced | +170.21 | −77.97 to 439.48 |

Legacy baselines in the first two rows. Opens count first-action raises from 48 opportunities each. Calls, folds and raises span all streets. Shoves are the subset of raises exhausting the stack, including raises to the maximum. Time is the mean per postflop decision.

| Style / level | Actions | Opens | Calls | Folds | Raises | Median raise to (BB) | Shoves | ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Balanced medium | 155 | 34 | 30 | 37 | 84 | 3.5 | 17 | 143 |
| Balanced hard | 157 | 34 | 31 | 40 | 82 | 3.5 | 13 | 311 |
| Default medium | 154 | 30 | 38 | 38 | 75 | 3.5 | 18 | 141 |
| Default hard | 155 | 36 | 30 | 35 | 84 | 3.5 | 15 | 305 |

The separate development harness at 61eaf83 was overlaid in a disposable checkout only. Against legacy simple seats, each arm ran five rotated groups per cell (2/4/6 seats × 10/50/100/200 BB), 240 hands per arm. Balanced hero, 200 samples, depth 1, one worker. The raw means and equal-cell paired differences use different weights. Intervals resample whole groups within cells. All 960 hands conserved chips with zero fallbacks. Both comparisons remain inconclusive.

| Seed | Control | Raw b / control BB/100 | Equal-cell difference (95% interval) |
| --- | --- | ---: | ---: |
| 11 | legacy medium | −15.25 / −72.58 | +53.61 (−25.62 to 140.13) |
| 2981 | legacy simple | +35.42 / 0.00 | +12.29 (−116.79 to 142.00) |

No held-out strength evaluation or player-facing integration is included.
