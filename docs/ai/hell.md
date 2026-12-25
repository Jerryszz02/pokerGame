# Offline Hell candidate d3 and solver-v1

Use Godot 4.7.2, one local CPU worker and the [offline contract](strategy-contract.md).
The player-facing policies, coach, saves and difficulty selection are unchanged.

```gdscript
const Hell = preload("res://scripts/ai/hell/strategy.gd")
var req := AiStrategy.candidate("hell", Hell.VERSION, Hell, 821, 991, 27, 4)
var result := AiDecision.decide_offline(game, game.current_player_index, req)
```

For fixed work, leave the last time argument at -1. For device experiments append
a time limit in milliseconds. Inspect `analysis.mode`, `analysis.frequencies`,
`diagnostics.samples`, `depth`, `elapsed_us`, `fallback_strategy` and
`stop_reason` before accepting a result. Apply a nonempty choice through
`game.apply_action(result.action_type, result.amount, result.decision_label)`.
The ablation script `tests/solver/no_solve.gd` preserves the opening table
and substitutes the paired continuation model for heads-up solving.

## Reproduce

```sh
export HOME="$(mktemp -d)"
godot --headless --path . --import
godot --headless --path . -s tests/solver_test.gd
godot --headless --path . -s tests/hell_test.gd
godot --headless --path . -s tests/solver/build_preflop.gd
godot --headless --path . -s tests/ai_foundation_test.gd
godot --headless --path . -s tests/test_runner.gd
```

Expected markers are `PASS solver D0/D1`, `PASS hell D2/D3`, the table
digest below, `AI foundation tests passed.` and `All poker tests passed.`.
Check exit codes and reject engine errors. The rebuild defaults to a byte
comparison. Add `-- --write` only to intentionally replace the artifact and
review the pinned digest in `preflop.gd`.

## Shared interface

Preload `scripts/ai/solver/action_tree.gd` as `ActionTree`. The API uses
ordinary Godot arrays, dictionaries and card dictionaries.

- `actions(game, fractions = [0.5, 1.0], include_all_in = true)` yields
  `{action_type, amount}` in order of fold when facing a price, check/call,
  distinct increasing raises, then all-in. A target is the current highest
  wager plus the rounded fraction of the pot after calling, clamped to legal
  totals. A full-stack raise uses the all-in slot. Only raises carry an
  amount. All-in calls use call.
- `info_key(game, seat)` includes sorted own cards, board in deal order,
  public positions, betting state, street and public action history.
  `reach([1.0, 0.8], 1, 0.5)` returns [1.0, 0.4]. Chance is separate.
- `world(snapshot, holes_by_seat, runout)` ignores the source deck and
  all source hole cards. Supply every active or all-in seat's two synthetic
  cards and the remaining board in deal order. Conflicts return null.
  `child(world, action)` forks a **synthetic** world and calls
  `PokerRound.apply_action()`. Keep cards immutable. The engine alone
  deals streets, calls `HandEvaluator.evaluate()` and resolves pots.
- `payoffs(root, terminal)` returns final stacks less each root stack and
  total contribution. Preserve the root. With 20 each already in and 980
  behind, winning a checked river pays +20 / −20. Betting 20 and getting
  called pays +40 / −40 to winner / loser. An uncalled bet returns to its
  owner. Folded players' sunk losses remain in the vector.
- `subgame.gd` builds a two-seat tree from a snapshot, ordered seat IDs,
  two arrays of `{cards, weight}`, equally weighted runouts and options
  (`sizes`, `raises` per street, `shove`, `depth`, `max_nodes`, optional
  `estimate`). Joint chance weights are products over compatible tuples.
  The first solver seat gets its net chips. Negating this for the second
  shifts its utility by a constant when other seats have folded. Exclude
  live third parties. Partial trees are discarded.
- `cfr.gd` accepts terminal `{value}`, chance `{weights, children}`, and
  decision `{seat, key, actions, children}` nodes. Seats are 0 and 1.
  Call `new(root, variant)`, then `step()` and `policy()` for average
  frequencies or `policy(false)` for current frequencies. Trees require
  perfect recall, positive total chance mass, identical depth and actions
  within each information set. The same strategy applies across all hidden
  deals in that set. `best_response(profile, seat)` aggregates counterfactual
  values before choosing a single action per set. `gap(profile)` sums the
  two possible gains over current play. `step_against(seat, fixed)` updates
  one seat against a frozen profile from the same public menu.

## Checks on small games

CFR uses simultaneous regret updates. CFR+ alternates players, clips
cumulative regrets after aggregation and weights the average by iteration.
DCFR discounts positive regrets by t^1.5 / (t^1.5 + 1), negative by 1/2 and
accumulated strategy by (t / (t + 1))² after each iteration. Average
frequencies include own reach. Regret uses chance and opponent reach.

Godot 4.7.2 on Apple M5 Max, headless. Kuhn poker has six equiprobable
deals and 12 observable sets. Uniform play pays the first seat 1/8. All
three average values after 5,000 rounds were within 0.005 of −1/18.
The separate recursive evaluator enumerates 64 pure plans per player and
checks both best responses. The values below are sums of gains in ante units.

| Method | 100 | 1,000 | 5,000 | Current at 5,000 | Elapsed ms¹ | Gap near 250 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| CFR | .051349 | .014538 | .006605 | .333333 | 385 | .008127 |
| CFR+ | .002389 | .000175 | .000055 | .038972 | 701 | .000062 |
| DCFR | .035505 | .010101 | .002029 | .171245 | 393 | .004412 |

¹ Elapsed milliseconds for 5,000 iterations, including periodic probes.
The allocator delta for two initialized solver instances was 159,368 bytes
for each variant. This measures Godot allocations, excluding the input tree.
CFR+ had the smallest average gap at both budgets and is used below.

The four-combo river fixture has three legal pairings of relative weight
2, 1, 1. With a 40-chip pot, half-pot sizing and one bet, independent plan
enumeration agreed with the solver. At 500 rounds the average-strategy gaps were
**0.007706 pots** for CFR, **0.0002231** for CFR+ and **0.001033** for DCFR.
Other checks cover the minimum raise, capped all-in
calls, split pots, unmatched refunds and card removal. On the turn,
checking down AA against KK on 2♣ 4♦ 7♣ 9♥ wins on 42 of 44 rivers.
The exact tree gives 20 × 40 / 44 chips and keeps future cards hidden.

The sizing experiment allowed two raises and a shove. Both trials used
160 iterations and were evaluated on the same 0.5, 0.75, 1, 1.25, 1.5 pot
menu plus shove. Missing bets get zero mass. After an unseen opposing bet,
both profiles inherit the same reference continuation. Each seat's EV is
measured separately against the common richer opponent.

| Sizes | Gap in chips | Seat 0 EV | Seat 1 EV | Trial cost |
| --- | ---: | ---: | ---: | ---: |
| Fixed 0.5, 1, 1.5 | 1.1747 | 2.7340 | −2.6847 | 223 ms |
| Refined 1, 0.5, 0.75 | 0.8593 | 2.7515 | −2.7513 | 1,002 ms |

Refinement adds the better of 1 ± 0.5 and then 1 ± 0.25 by common-tree
gap. The comparison excludes shared reference construction. Selection
and evaluation use the same fixture. This is a cost experiment only.

## Where the candidate spends its budget

- **Preflop.** The d2 table has 15,698 bytes. Its SHA-256 is
  `33e078de73af24fb7c0f5555e0618a41382299bf42e2e3e552e134c6c49971ad`.
  Seed 180591 gives 256 independent boards per starting class across all
  169 classes. On each board, deal five random pairs without replacement.
  For each possible opponent count, rotate the first opponent through the
  five cyclic orders and compare through `HandEvaluator.evaluate()`. Each
  board is still one sample. The first opponent gets uniform, opening or
  repeat-raiser weights of 1, 0.1 + s² or 0.01 + s⁵ using the starting
  table's ordering s. Store the weighted share, including splits, in basis
  points. The tilt is a heuristic. Estimates have sampling noise.
- **Wager pricing.** Use the live button-relative position, including all
  six positions at a full table, actual price and remaining stack. Cap each
  contribution at the hero's reachable total, including dead money. Keep
  speculative extra calls separate from that capped pot. Pending players
  count as 0.25 expected calls, or 0.45 if they previously acted. Blend
  depth premiums at 10, 50, 100 and 200 BB. With no further betting,
  compare equity with pot odds directly. Interpolate between adjacent
  opponent counts. A legal open or reraise uses 65% or 55% of the pot
  after a call. Multiway all-ins use the production side-pot simulation.
  A regression checks the cold decision with Q9o facing 64.5 BB after
  four raises. The old lookup treated all wagers above 8 BB alike.
- **Range CFR+.** Each batch draws two first-seat and three second-seat
  reference hands from a deck excluding only the board. Public aggression
  tilts combination weights. One or two shared sampled runouts branch
  through the production engine. Solve the entire sampled cross product
  for 24 iterations. Freeze the opponent's average, then run 12 one-sided
  updates for the actual hand against that profile, removing blockers.
  Average complete batch frequencies by compatible probe count. Before the first solve,
  checkpoint paired rollouts over the same
  compatible probe worlds, legal root actions and action draw. Count each
  world only once. A deadline before the first solved average keeps this
  provisional result and records `hell_rollout` with reason `pending_solve`.
  The actual hand cannot steer opponent training. The small disjoint samples approximate
  a much larger range and can miss rare hands. River allows a half-pot
  bet, reraise and jam, up to four plies. Earlier streets use half-pot
  sizing, one raise per street and up to three plies. Cutoffs average
  check/call, selective and pressure continuations to real settlement.
- **River overbets.** For an effective shove larger than the pot after a
  call, collect the terminal payoff of folding to the shove, calling it
  and checking down or calling the current bet. Reuse the sampled probe
  tree and the opponent's frozen response. Pool complete batches before
  applying a stress test. The effective count is (sum of weights)² divided
  by the sum of squared weights. For n independent observations, a call
  rate of 1 − 0.05^(1/n) would have a 5% chance of producing no calls.
  Use this rate to mix in additional calls. It is a sensitivity parameter,
  not a confidence bound on an opponent's behavior. If the stressed
  incremental value falls below zero, move all-in mass to the passive
  action. Preserve the mapping of every other action draw. This check
  leaves preflop, multiway play, other streets and shallower bets alone.
- **Paired rollout.** Multiway play samples each live opponent with a
  bounded rejection sampler tilted by observed aggression. Compare
  legal passive and half/full-pot actions in the same world, rotating
  through three fixed policies, with at most one pressure bet. Search
  depth is at most six. Thereafter check/call to settlement. Choose by
  softmax of mean chips with temperature max(1 chip, 8% of pot). The
  side-pot fixture checks net +110, +20, −10, −120 with a folded blind.
  No multiplayer equilibrium bound follows from the two-player tests.
- **Limits.** Up to 64 complete worlds per decision. A solve batch needs
  room for 9 or 18 worlds including probes. Stop when fewer than 9 remain.
  Each solve reserves at most 1,024 tree nodes and uses an 8 MiB sizing
  estimate adjusted for visible-key length. This is a node-based allocation
  guard. Actual process memory can vary. The P0 deadline is cooperative. Overruns
  or incomplete batches retain the last accepted average. With insufficient
  search depth or samples for a solve, or a fully blocked first runout,
  `hell_rollout` is explicit. Missing or invalid table bytes, zero budget
  or no usable result trigger `check_fold`. No accepted replacement Hard
  policy is available in this branch. No lower tier is silently loaded.
  Candidate style tuning is disabled. RNG streams stay per decision.

## Development comparisons

The preflop-only control overlays the d2 preflop script and its JSON table
on `f5f1dc8`. The d2 experiment at `2907e2a` changed heads-up sampling,
turn depth and multiway replies. All three changes were removed together.
Each no-solve control changes only `use_solver()` to return false for
the version being tested. Reuse the same frozen runner and independent
local project copies. Run seeds 45251 and 45252 separately.

```sh
python3 tools/strength.py --hero hell --budget hell=27,4 --control caller \
  --bb 20 --seats 2,4,6 --stacks 50,200 --pool pressure --pool caller \
  --pool legacy_simple --groups 5 --seed 45251 --out "$HOME/dev-45251"
```

Compute the cross-version difference from the first arm with identical
deals and verify that the independent caller control replays exactly.
These stress and smoke runs do not measure the required default table
or the full individual matrix. Keep d1 available as the baseline until
both development batches and the subsequent screening support replacement.

| Development difference, BB/100 | 45251 | 45252 |
| --- | ---: | ---: |
| Preflop change minus d1 | +219.30 | +265.04 |
| d2 minus d1 | +168.54 | +106.45 |
| d2 minus preflop change | −50.76 | −158.58 |
| d2 minus d2 without solving | +13.37 | −186.80 |

The preflop-only changes reduced folds after committing over one BB from
32 to 19 hands in the first batch and from 29 to 19 in the second.
Both 95% intervals for the preflop change span zero. Removing the pressure
pool changes the respective means to +327.37 and −383.00. Each batch
contains only five independent deals per cell. The development lead is
uncertain and does not establish an adjacent-tier advantage.

In the preflop-only traces, d3 changed two decisions in the first batch
and eight in the second, each from a river overbet shove to a check.
At each changed decision, 96 new opponent holdings drawn uniformly from
the remaining deck gave average gains of 54.78, 24.44 and 44.33 BB **per
affected hand** against the three continuation policies. Nine shoves
already trailed checkdown in the pooled payoff estimate. The additional
call stress flipped the sign of one. These are selected positions from
the same development runs. They cannot predict population performance.

## Historical d1 development comparisons

Development only, no blind selection. Use a temporary archive of this branch
plus the benchmark files from `ffeeccf` and only `scripts/ai/hard/` from
`7baffec`. Run the import there. The other branches are unnecessary for the
standalone tests above.

```sh
python3 tools/strength.py --hero hell --control hard --pool legacy_simple \
  --samples 27 --depth 4 --budget hard=32,4 --groups 6 --seats 2,4,6 \
  --stacks 50 --seed 31 --workers 1 --out "$HOME/dev"
python3 tools/strength.py --out "$HOME/dev" --replay g0000002
```

For ablation only, in a second temporary copy, copy `tests/solver/no_solve.gd`
to `scripts/ai/hell_no_solve/strategy.gd`, add `hell_no_solve` to that
copy's benchmark CLI candidate tuple, use it as control and omit the Hard
budget override. Both arms face the same legacy Simple opponents. Reset
after every hand, rotate every seat, and use 5/10 blinds with 50 BB stacks.
Six independent groups per table size give 72 hands per arm. Reusing deals
across comparisons provides a replay check and adds no independent samples.

| Table size | Preflop table | Flop S / R | Turn S / R | River S / R |
| --- | ---: | ---: | ---: | ---: |
| 2 | 12 | 4 / 0 | 3 / 0 | 3 / 0 |
| 4 | 25 | 5 / 4 | 3 / 0 | 3 / 0 |
| 6 | 44 | 7 / 12 | 1 / 6 | 1 / 4 |

S counts sampled two-player solves, including larger tables reduced to two
contenders. R counts paired rollouts. All 137 choices are included. Median /
p95 latency in the Hard comparison was 0.43 / 0.99 ms for the table,
474 / 1,155 ms for solving and 103 / 137 ms for rollouts with two benchmark
processes sharing the machine. No fallback occurred
in that run. A separate seed-11 pilot had one rollout fallback in 26
decisions. In fixed two-player fixtures, 62.5% of flop leaves and 71.4% of
turn leaves used cutoff estimates, versus 0% on the river. A 60 ms river
probe retained a complete three-world provisional estimate in 60.64 ms.

With the same seeds and a 100 ms cap, the initial implementation had 36
check/fold fallbacks in 157 decisions. After adding the provisional
checkpoint, 40 of 132 decisions hit the time limit. There were 81 table
reads, 27 standard rollouts, 19 provisional rollouts, 5 decisions with at least one
completed solve batch and zero check/fold fallbacks. The p95 was 101.05 ms.
Different actions change the number of subsequent decisions. Device timing
is load-dependent and the small cap often prevents any solve from completing.

The following differences are Hell minus control, BB/100. Parentheses show
95% intervals from 20,000 paired bootstrap resamples of complete rotation
groups within cells. Overall weighting gives each table size one third.

| Population | Hard c1 | Same candidate with solving disabled |
| --- | ---: | ---: |
| All | +83.33 (−36.76, +190.74) | +33.84 (−61.81, +148.47) |
| Heads-up | −44.17 (−88.33, −8.33) | 0 (0, 0) |
| Multiplayer | +147.08 (−32.08, +306.39) | +50.76 (−92.71, +222.71) |

The benchmark checked chip ledgers and replayed groups g0000002 and
g0000011 respectively. An independent readback checked rotations, cards,
legal actions, totals and the candidate's matching decisions. The tiny
heads-up cell went against Hell. Zero empirical spread for the ablation
there reflects identical outcomes on those deals. Both overall intervals
include zero. A stronger opponent pool, more groups, blind evaluation and
external calibration remain outstanding. These results establish neither
a reliable tier ordering nor professional playing strength.
