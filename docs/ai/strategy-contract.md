# Offline AI strategy contract

P0 adds a local comparison entry point. The game still calls `AiDecision.decide()` through `AiTurnWorker`. Menus, saves, the Night Cup and the coach retain their previous behavior. No candidate is registered in a player build.

## Calling a strategy

Pin the strategy ID, implementation, version, style assignment and budget for the match. Construct a request per decision so the evaluator can assign fresh seeds. The same table can be evaluated repeatedly without advancing it.

```gdscript
var seat := game.current_player_index
var old := AiStrategy.legacy("hard", 456)
var baseline := AiDecision.decide_offline(game, seat, old)
# Probe is the test-only RefCounted policy in tests/ai_foundation_test.gd.
var request := AiStrategy.candidate("probe", "1", Probe, 123, 456, 32, 4)
var choice := AiDecision.decide_offline(game, seat, request)
if not choice.is_empty():
    var applied := game.apply_action(choice.action_type, choice.amount, choice.decision_label)
    # A rejected action invalidates this evaluation.
```

The caller owns every real or simulated action through `PokerRound.apply_action()` and uses `HandEvaluator.evaluate()` for showdown. An empty result means the turn or request is invalid or stale. Never apply it. Record the original table, private cards and deal seeds only on the evaluator side.

| Owner | Files and usage |
| --- | --- |
| A | Use a separate headless entry in `tests/`. Pass `simple`, `medium`, `hard` or `hell` to `AiStrategy.legacy(level, decision_seed)` for comparisons with injected candidates. Only preload implementations that exist in the checkout. |
| B | `scripts/ai/medium/strategy.gd` implements the candidate method below. Compare it to `legacy_medium` and `legacy_hard` on the same visible position. |
| C | `scripts/ai/hard/strategy.gd` uses the same entry and optional public seat counts below. Compare to `legacy_hard` and `legacy_hell`. |
| D | `scripts/ai/hell/strategy.gd` owns the candidate and `scripts/ai/solver/` owns shared calculations. Keep the coach on `FiniteSearch`. |
| E | `scripts/ai/master/strategy.gd` owns the candidate and local table reader. Consume D's shared calculations without duplicating them. |

For example, once B lands, A can pass `AiStrategy.candidate("medium", "b1", preload("res://scripts/ai/medium/strategy.gd"), sample_seed, action_seed, 64, 4)`. C, D and E substitute their own ID, version, script and limits. Each group owns its tests. Runtime mapping is reserved for a separate integration step.

## What a candidate receives

Use a trusted, zero-argument GDScript extending `RefCounted`. Each decision creates a new instance. Avoid static mutable caches, global RNG and scene access. The interface isolates data between jobs, it does not sandbox arbitrary code.

```gdscript
extends RefCounted

func decide(game: PokerRound, seat: int, budget: AiStrategyBudget) -> Dictionary:
    var actions: Array = game.get_legal_actions(seat).actions
    var move := "check" if actions.has("check") else "fold"
    return {"action_type": move, "amount": 0, "decision_label": "probe"}
```

- The owner thread creates an `AiTurnWorker.make_snapshot()` copy. It contains the actor's cards and style, public seat and betting fields, positions, board, blinds and public actions. Read `game.get_legal_actions(seat)` and `game.get_to_call(seat)` from the copy. The true deck, shuffle state, opponents' cards and profiles, notes, replay results, arbitrary history fields and evaluator configuration stay outside the policy.
- To include earlier hands, A passes counts from this table's public actions before submitting a job, e.g. `request.with_public_counts({2: {"vpip": {"hits": 3, "opportunities": 8}}})`. C reads `budget.stats_by_seat.get(2, {})`. Allowed metrics are `vpip`, `fold_to_raise`, `call`, `reraise` and `continuation_bet`. Each pair requires integer counts with `0 <= hits <= opportunities`. Unknown fields and out-of-table seats are omitted. The evaluator owns provenance, counts each opportunity once and resets counts on leaving the table. The current hand is already in `game.public_action_history`.
- Return a legal action, integer amount and nonempty label. A raise amount is the total bet to reach. Use zero for other actions. Legacy Hell may also report an all-in at its reachable total. Optional `analysis` is a dictionary of value data. When a policy explicitly delegates, set `fallback_strategy` to the actual strategy ID and record the reason in `analysis`.

## Reproduction and budgets

Keep four independent streams. Before starting a match, set `game.shuffle_rng.seed = deal_seed`. Use a separate `RandomNumberGenerator` seeded with `style_seed` to choose named `PersonalityProfiles.PROFILES` presets. Avoid the global random preset in paired comparisons. Pick a named preset in match options or assign each offline seat's style before evaluation. Simple uses its original empty preset. Neither seed enters the candidate.

For each (deal group, hand, seat, action ordinal) reuse the same pair of independent seeds across comparisons. For example, precompute a manifest using one seeded generator for sample seeds and another for action seeds. Pass the pair to `candidate(id, version, script, sample_seed, action_seed, max_samples, max_depth, time_ms = -1)`. Draw worlds from `budget.sample_rng` and choose the final move with `budget.action_rng`. The evaluator should retain the seeds and store 64-bit RNG states as strings if serializing through JSON.

- Use `time_ms = -1` for fixed work. A nonnegative time adds a cooperative deadline measured from worker execution. Zero time or samples produces an immediate legal check or fold.
- Direct rules return one decision. For search, poll `budget.should_stop()` before each bounded work unit. Respect `budget.max_depth` and `budget.max_samples`. Evaluate all root actions on the same batch of worlds. Once every action has a score, call `budget.checkpoint(choice, cumulative_samples, depth_reached)`. Stop on false and return `{}` after checkpointing. Only the last accepted checkpoint is used. Partial, late, illegal, over-budget or non-increasing updates cannot replace it. A policy is responsible for pairing its worlds and polling during expensive loops.
- The returned `diagnostics` identifies menu difficulty, strategy ID and version, normalized style, budget version and limits, completed samples, depth, elapsed microseconds, stop reason, actual fallback ID and final RNG states. `check_fold` means no usable choice was available. Timing and deadlines are device-dependent. Exclude elapsed time from deterministic equality.
- For background work call `worker.start(game, seat, request, generation)` on an `AiStrategyWorker`. Check for `OK`, poll `is_ready()`, then call `take_result(game, generation)` on the owner thread. Increment the generation when replacing a match. The worker also checks the table instance, match ID, hand, seat, street, history length and current bet. `cancel()` suppresses the result. `finish()` cancels and joins on teardown. A synchronous call accepts a fourth argument of type `CoachCancellation`.

## Frozen comparisons

Captured before edits at `c8ab037e50c6f99912b8ae5c0d67b4ee68450b3f`, release 1.5.0, Godot `4.7.stable.mono.official.5b4e0cb0f`. The rules version is the same commit's `PokerRound`, `TableState` and `HandEvaluator`. The checkout matched the planned baseline, including rules, Night Cup and save handling.

| Legacy ID | Original policy | Effort, history, noise |
| --- | --- | --- |
| `legacy_simple` | StartingHandTable and postflop rules | 0 worlds, 0 actions, 0.12 |
| `legacy_medium` | StartingHandTable and postflop ActionEV | 120 worlds, 10 actions, 0.07 |
| `legacy_hard` | StartingHandTable and postflop ActionEV | 320 worlds, 20 actions, 0.05 |
| `legacy_hell` | FiniteSearch on all streets | 16 worlds, depth 8, all current-hand observations, 0.05 |

Legacy paths retain their single decision RNG, including the sampling and selection order. The normal Hell limit is 600 ms. Offline `legacy("hell", seed)` removes the wall-clock cutoff for reproducible fixed work. Use `legacy("hell", seed, 600)` for device measurements and report actual completed worlds. Legacy ActionEV is one bounded unit, so cancellation and time checks occur around that unit. Polling is cooperative, never a forced thread kill.

[The fixture](../../tests/fixtures/legacy_ai.gd) reconstructs heads-up and four-seat hands through the rules engine. The actors use the default Simple profile, otherwise Balanced heads-up and LooseAggressive four-way. Each of 32 rows pins the street, decision seed, action, amount, visible label, raw RNG advances and completed worlds. Compare the final RNG state after that many `randi()` advances, including when the original action consumed zero draws. Do not regenerate expected output from a changed policy.

Run `godot --headless --path . -s tests/ai_foundation_test.gd` after project import. The same test runs in `tools/verify.py`.
