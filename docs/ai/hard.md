# Offline Hard candidate and development probes

This is a development strategy for the [offline contract](strategy-contract.md).
The game, coach and old difficulty selections keep their existing behavior.

```gdscript
const Hard := preload("res://scripts/ai/hard/strategy.gd")
var request := AiStrategy.candidate("hard", Hard.VERSION, Hard, 123, 456, 32, 4)
request.with_public_counts(counts) # Optional, from previous hands at this table.
var choice := AiDecision.decide_offline(game, game.current_player_index, request)
```

The caller must reject an empty choice and apply a real move with
`game.apply_action(choice.action_type, choice.amount, choice.decision_label)`.
A raise amount is a total. A call that spends the last chip remains a call.
`analysis.shove` records an aggressive all-in separately from `analysis.all_in_call`.

## Reproduction

Use Godot 4.7.2 with an isolated home from the repository root.

```sh
export HOME="$(mktemp -d)"
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . -s tests/hard/checks.gd
"$GODOT" --headless --path . -s tests/hard/pressure.gd
"$GODOT" --headless --path . -s tests/hard/experiments.gd
python3 tools/verify.py --godot "$GODOT"
```

Look for `PASS hard:` and `PASS hard experiments` with no script errors.
Append `-- --trace-only` to the experiments command for a single JSON trace.
Deal 87, Balanced vs Balanced, 2,000 chips each, 10/20 blinds and 32 worlds
at depth 4 produce a raise to 46, call, flop check, shove and fold in c4.
Seat zero wins 46 chips net. With passive lines disabled, that same deal
instead reaches showdown after two flop checks, turn check, bet 44, call and
two river checks. Seat zero wins 90 chips net. Each decision records
its own seeds and accepted work. Postflop rows report chip EV, standard error,
paired delta and error versus the best passive action, risk, adjusted score,
refinement and reraise counts. Timings are host-dependent.

## Model and limits

- Preflop combines StartingHandTable classes and initial frequencies with
  postflop position, unresolved seats, effective depth, contestable price,
  raise count, shove pressure and PersonalityProfiles style. Checks cover
  10, 20, 50, 100, 200 and 1,000 BB, including short raises that do not reopen action.
- Each opponent gets a distribution over unblocked combinations. Likelihoods
  use the board prefix at each action and retain a bluff tail. MonteCarlo
  jointly samples live and all-in seats without replacement. Folded cards
  remain unknown. The likelihood features are heuristic.
- Each root action sees the same holdings, runout and response draws. Each
  simulated actor sees its own sampled cards and the current board. The depth
  limit counts strategic replies after the root, capped at 12. At the horizon,
  outstanding bets are called and later streets checked. PokerRound applies
  every action and settles refunds, split pots and side pots. Showdown ranks
  from HandEvaluator are reused across alternatives within a single world.
  A folded hero can stop immediately. Net value uses the stack at decision time.
- Search starts with 30%, 65%, 100% and 150% of the pot after calling plus
  all-in. Legal minimums and effective caps collapse duplicate sizes. Midpoints
  around the leading aggressive size are replayed on the earlier worlds before
  a new checkpoint. Cumulative batches start at four, double and end at the
  requested count or 4,000. A deadline can discard a partial batch. P0 supplies
  a check/fold fallback if nothing was accepted. Preflop uses a direct rule.
- An aggressive score discounts paired uncertainty and incremental exposure
  per sample. Only the best aggressive action competes with the best passive
  one. A single independent style-weighted draw mixes close choices. Reported
  errors measure sampling variation conditional on the model. They omit model
  error and the effect of selecting the best size on the same sample.
- Against one all-in opponent on the river, 990 or more samples enable exact
  weighted enumeration of the remaining 45 choose 2 combinations. A shuffled
  prefix uses weighted estimates until complete. Exactness concerns settlement
  under the chosen range. It does not validate that range.
- With no counts the strategy is fixed. For each opponent, VPIP, fold to raise,
  call, reraise and continuation bet use 20 prior opportunities. Deviations
  are capped at 0.25, pressure at 0.14 and aggression at 0.12. No hidden labels
  or cross-job state are retained. The evaluator counts opportunities once
  after a hand and discards them on leaving or restarting the table.

## Development measurements

Local Godot 4.7.2, P0 `d413e65`, rules `c8ab037`. These small experiments are
diagnostics. No strength ordering, player skill equivalent or release decision
follows from them.

### Separate switches

`tests/hard/experiments.gd` compares the full policy, fixed grid and fixed grid
with one round of fold/call responses. It selects moves on 32 common worlds
in each of 12 heads-up 200 BB flop spots, then measures the selected actions
on 64 fresh common worlds per spot using the multistep model. All variants
use the same fixed work limit with no wall-clock cutoff. The model also
evaluates its own predictions here, so these are internal estimates.

| Policy | Chips per holdout world | Mean decision ms | Reraises faced / 768 | Gross losses in those worlds |
| --- | ---: | ---: | ---: | ---: |
| Dynamic | 58.93 | 49.5 | 19 | 4,625 |
| Fixed | 58.65 | 45.3 | 19 | 5,291 |
| Fixed, single round | 35.83 | 35.1 | 32 | 25,695 |

Refinement changed two choices. Multistep replies changed three with the same
grid. The sizing difference is too small to establish a gain. The river probe
uses six selected deals including both calls and folds. Enumeration and 990
random draws agreed on all six decisions, with absolute call EV differences
of 3.64 to 38.21 chips. Enumeration took 474–514 ms locally. The checks also
recompute the weighted result by traversing classes and using closed-form
equal-stack payouts.

The style-switch probe plays 36 consecutive hands in each seat against an
opponent who folds above 1 BB for 12 hands and then calls up to 40 BB. Only
observed call and preflop fold opportunities feed this fixture. Fixed play
earned 620 then 769 chips across the two rotations. Adaptation earned 680 then
1,005. Its pressure adjustment crossed below zero four and five hands after
the switch. These two rotations do not establish a reliable benefit.

### Same-pool comparisons

In a temporary checkout overlay only `tests/strength` and `tools/strength.py`
from `61eaf83` and `scripts/ai/medium` from `f3a58e6`. After import run the
following for each control in `medium legacy_hard legacy_hell` with a fresh output directory.

```sh
python3 tools/strength.py --hero hard --control "$control" --pool legacy_simple \
  --samples 32 --depth 4 --groups 5 --seats 2,4,6 --stacks 10,50,100,200 \
  --seed 9301 --workers 1 --out "$out"
```

The same 60 deals are reused across comparisons, with every seat rotated and
stacks reset, yielding 240 hands per policy. Candidates share the 32/4 budget.
Legacy controls retain their original fixed work. Blinds are 5/10. Focal seats
use Balanced. Raw totals weight larger tables more heavily. The paired estimates
below give equal weight to each of 12 seat/depth cells, resampling whole deal
groups within each cell 20,000 times with seed 521. Each cell has only five
independent groups. The intervals are descriptive.

| Control | Raw BB/100 | Equal-cell BB/100 | Hard minus control | Paired 95% interval |
| --- | ---: | ---: | ---: | ---: |
| New Hard | -9.29 | 8.76 | — | — |
| New Medium | -17.46 | 8.90 | -0.14 | [-85.19, 121.26] |
| Legacy Hard | 66.38 | 49.19 | -40.43 | [-126.03, 51.18] |
| Legacy Hell | 160.63 | 204.08 | -195.32 | [-590.83, 227.22] |

| Policy | Busts / 240 | Settled pot median / p95 BB | Shoves / 120 deep hands | Preflop shoves | Called | Net BB in called hands | Gross loss BB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| New Hard | 6 | 5.3 / 25.5 | 4 | 0 | 1 | -100 | 100 |
| New Medium | 7 | 6.5 / 27.6 | 19 | 0 | 2 | -300 | 300 |
| Legacy Hard | 8 | 7.5 / 30.5 | 16 | 0 | 1 | -100 | 100 |
| Legacy Hell | 19 | 8.3 / 201.5 | 47 | 34 | 17 | -388.5 | 1,400 |

Deep means at least 100 BB at the start. Called means a later opponent paid
chips after the shove. Losses are whole-hand results, including earlier bets.
In `g0000050`, rotation 2, the new Hard held pocket aces at 100 BB, committed
121 chips preflop, 438 on the flop and 396 on the turn. Its called river shove
risked the remaining 45 chips. Investigate the earlier large bets as well as
the final shove. More opponents, unseen deals and device deadlines remain
necessary before considering a change to the player-facing mapping.

### Independent development batch

The updated evaluator at `ffeeccf` adds `tools/strength_report.py`. Run it in
a fresh temporary overlay with the same Medium version and each policy's
recommended budget.

```sh
python3 tools/strength.py --hero hard --control medium --pool legacy_simple \
  --pool pressure --budget medium=200,1 --budget hard=32,4 --groups 5 \
  --seats 2,4,6 --stacks 100 --seed 2761 --workers 1 --out "$out"
python3 tools/strength.py --out "$out" --replay g0000000
```

Across 30 fresh development groups (120 hands per arm), Hard minus Medium
was -435.50 BB/100 with a 95% interval of [-1,147.19, 158.89]. The multiway
subset was adverse at -561.75 [-1,416.04, -57.29]. Hard reraised in
0 of 81 opportunities and had no fallback in 179 decisions. The largest
difference was `g0000025`, rotation 3. Hard opened J♥ J♦ to 23 and folded
after four successive raises. Medium limped, continued and won 500 BB in
that rotation. A single outcome cannot establish whether calling was correct.

Rerunning the same 30 groups with `dynamic_sizes = false` in a temporary
copy left all 120 final stack vectors unchanged. Additionally setting
`multistep = false` changed 10 of them and produced a multiway difference of
-559.83 [-1,416.29, -72.92] BB/100. These comparisons do not explain the
adverse subset. Recheck the preflop response to repeated aggression and the
frequency of giving up large pots on a broader development pool. Keep the
existing difficulty mapping pending independent validation.

## Repeated raises and response tests

The default preflop policy retains the original c1 participation threshold.
The trace now separates distinct aggressors, cold callers since the latest
raise and an all-in increase below the minimum full raise. It reports the
fraction of effective chips already invested and the share of the remaining
effective stack required to call.

The pressure probe reconstructs a six-player 100 BB sequence ending in five
raises. For each public state, two independently seeded draws of 128 fresh
worlds use the visible ranges. All seats call outstanding bets and check
through subsequent streets. With JJ, calling the last raise returned +79.13
and +37.72 BB over folding. With QQ at a four-player 200 BB table after two
raises and a cold call, calling returned +11.23 and +9.85 BB, and raising to
33 BB returned +31.68 and +27.55 BB. The model omits future aggression and
overstates the value of raises that would normally induce folds.

Two experimental preflop changes were screened against c1. Each batch
covered 60 groups with 240 seat rotations per arm at 2, 4 and 6 seats,
50 and 100 BB, 10/20 blinds, legacy Simple and a high-pressure script.
The historical opponent mix here is for diagnosis only. The strategy used
32 worlds and depth 4. Each cell had only five independent groups.

| Development experiment | Seed 46744 | Seed 59132 |
| --- | ---: | ---: |
| Lower the entry threshold after multiple raises | −177.96 | −107.94 |
| Search expensive responses with a paired standard error guard | +61.74 | −111.39 |

Numbers are equal-cell BB/100 differences from c1. Opening more hands under
pressure lost heavily in six-player pots. A 251 BB swing on a single pair of
sixes accounted for much of the first search gain. The next batch lost on
each of its five changed outcomes. Neither change was retained.

The experiments script also compares disabling the risk discount with
the dynamic policy, and tests fixed and switching opponents in separate
sessions. The following measurements use the c1 response model.
In a 12-position test using 64 new shared worlds per position,
dynamic sizing, fixed sizing, single-round responses and undiscounted
dynamic sizing earned 58.93, 58.65, 35.83 and 45.23 chips per world.
The exact river oracle and a separate 990-world sample agreed on the
direction of all six calls. With two 36-hand sessions, reads changed
first-24/last-48 totals from 620/1520 to 680/1420 chips against the fixed
script and from 620/769 to 680/1005 against the switching script. The
pressure signal changed sign after four and five hands in the two seats.
These small probes do not establish a cross-session advantage.

## Persistent passive replies in c4

Standard responses model the next action from the price, board and simulated
holding. A player who repeatedly calls may continue even when that model
would expect a fold. For each sampled world, c4 mixes in a second possibility
for each opponent. That seat checks or calls throughout the strategic reply
horizon. The chance comes from earlier completed-hand counts and the seat's
public checks and calls this hand. Any observed raise rules out this purely
passive line for that seat this hand. The factors are heuristic. No opponent
policy name, true hidden card or unexposed board enters the decision.

All root moves share the same model choice. The seat's initial uniform draw
selects the model. Within the ordinary branch its remaining interval is
rescaled to a uniform draw for the first reply. Later replies use their
usual separate draws. The same preflop, amount grid, effective caps, reply
limit and risk discount apply. The experiments script disables the mixture
in isolation for the ordinary-only comparison.

In a development screen against c1, the opponent pools were fixed callers
and legacy Simple. The remaining conditions were the same as the preceding
60-group preflop experiments. Each arm played 240 hands per batch.

| Seed | Caller | Legacy Simple | Equal-cell change (descriptive 95% interval), BB/100 |
| --- | ---: | ---: | ---: |
| 385763 | +601.07 | +6.94 | +304.01 (+13.32 to +651.12) |
| 692105 | +599.03 | +54.58 | +326.81 (+12.62 to +656.58) |

The fixed caller accounts for most of the gain. These two small development
batches cannot establish an improvement against ordinary aggressive players,
an adjacent tier advantage or the effect of upgrading an entire table.

On the same 12 selected positions, disabling the passive line did not change
any of the selected root actions. The 36-hand session probes did change.
The fixed opponent produced first-24/last-48 chip totals of 660/1320 with
reads disabled and 680/1400 with reads enabled. For the switching opponent
the corresponding totals were 660/1195 and 680/1097. The pressure signal
turned negative after five and nine hands with reads enabled. This remains
mixed evidence on cross-hand adaptation.
