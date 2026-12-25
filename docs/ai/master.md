# Master offline candidate

This experiment uses the solver-v1 action tree from `48a6fb4`, unchanged in `f5f1dc8`. Use the [offline contract](strategy-contract.md). No menu, save, export, coach or difficulty mapping changes. Keep this out of player builds pending independent evaluation.

```gdscript
const Master := preload("res://scripts/ai/master/strategy.gd")
var request := AiStrategy.candidate("master", "e3", Master, sample_seed, action_seed, 27, 4, 1200)
var choice := AiDecision.decide_offline(game, game.current_player_index, request)
# Check for stale or empty results before applying through PokerRound.apply_action().
```

## Reproduce on Godot 4.7.2

From this checkout, set GODOT to the editor executable. The following shell commands keep game data and training artifacts in a fresh local directory. A rerun with the same directory and a higher target resumes from the last complete checkpoint. Set the same target to repack. Never point multiple writers at one shard.

```sh
export HOME="$(mktemp -d)"
out="$HOME/training"
"$GODOT" --headless --path . --import
for test in tests/solver_test.gd tests/master/table_test.gd tests/master/training_test.gd tests/master/strategy_test.gd
do
  "$GODOT" --headless --path . -s "$test" || exit 1
done
for pair in 2:100 4:50 6:100 4:100 2:50 6:50 3:50 3:100 5:50 5:100 \
            2:10 2:200 4:10 4:200 6:10 6:200 3:10 3:200 5:10 5:200
do
  seats=${pair%:*}
  bb=${pair#*:}
  target=768
  if [ "$bb" = 50 ] || [ "$bb" = 100 ]; then target=1536; fi
  if [ "$pair" = 4:50 ] || [ "$pair" = 2:100 ]; then target=3072; fi
  "$GODOT" --headless --path . -s tools/master/train.gd -- "$out" "$seats" "$bb" "$target" "$((260000 + seats*1000 + bb))" 512 || exit 1
done
"$GODOT" --headless --path . -s tools/master/replay.gd -- "$out"
```

The schedule regenerates the corrected training experiment. The retained 50 and 100 BB [runtime fixtures](../../tests/fixtures/master/) are the original v1 files. To reproduce those exact files use the schedule, seeds and trainer in revision `8be0de1`. Each manifest lists the seed, configuration, iterations, terminal count, rows, refinement count, compression error, sizes and SHA-256. The trainer writes only to its explicit output directory. For independent trials, use an isolated checkout with the new runtime files and the corresponding depth selection. Never install checkpoints as runtime data.

## How it works

- The runtime shard selects the table size and the nearer of 50 and 100 BB for the actor’s starting stack. The four-depth trial also trained 10 and 200 BB shards outside the runtime directory. Shorter and deeper stacks extrapolate. Primary keys include street, relative seat, live count, effective stack to pot ratio, price, prior aggression, current raises and calls, commitment, hand features and last raise size. Postflop keys retain made hand, kicker band, board pairing, suit concentration and suited blockers. This lossy abstraction can merge strategically different hands.
- Each traversal rotates the updating player, samples a new deal, branches on the first two decisions of that player and samples the rest of the hand. The solver action tree owns legal totals, transitions, reach and terminal payments. Every sampled terminal must sum to zero. The trainer defers updates until traversal completes.
- Separate deal and action RNG states, regret vectors, average sums, visits and iteration are checkpointed losslessly by temporary write and rename. A batch stops at a complete iteration after four hours. Compressed and raw files are bounded at 256 MiB for checkpoints and 8 MiB for runtime. The reader checks size and checksum before decompressing, then validates format, shard and record kind. Only use trusted local files.
- Seven slots represent fold, check/call, 1/3, 2/3, pot, 1.5 pot and all-in. The reader interpolates responses around off-grid raises with the real pot and legal amounts intact. It merges clipped duplicate sizes and normalizes legal mass. Primary rows require two visits and positive reach. Secondary rows require four visits, share street, price, commitment and hand texture across positions, and retain blockers. Blend 30% of a primary row, or 10% of a secondary row on a primary miss, with a contextual prior. The preflop prior uses StartingHandTable, position, previous raises and effective depth. An empty row uses just the prior. These weights are experimental.
- Each job decodes only its own shard. A missing, corrupt or incompatible file returns explicit check/fold. Diagnostics distinguish `master_pool`, `master_prior`, `master_table` after interrupted search, and `check_fold`. Primary hits include interpolation. There is no delegation to a lower tier. Core shard failures remain a release blocker.
- Default search handles off-grid sizes, re-raises, all-in opponents, pots of at least 12 BB and action probabilities within 0.12. Sample a fresh unseen hand per live seat. Against a prior raiser, choose among five random pairs with weights based on that actor’s publicly observed raises and the board at each raise. Return unused cards before the next draw. This sampling approximation depends on the order of the seats. All root actions use the same synthetic world and response draws. The continuation rotates base, conservative and pressure models by world. After at most the requested depth or 12 modeled actions, check or call to an actual terminal. The resulting payouts account for side pots and refunds. The passive tail does not model later strategic raises.
- Scores use the mean chip difference versus the passive action, discounted by 0.6 estimated standard errors of that paired difference. The rollout distribution is blended with the table policy based on completed worlds. `dynamic` adds one stack-dependent size, `table` disables local search, and `prior` disables the table contribution as well. All modes still verify the input shard.
- P0 requires strictly increasing positive checkpoints. A searched decision reserves one unit for its policy draw and adds one per complete world. Read `analysis.worlds` for actual worlds and `analysis.cuts` for nonterminal leaves. Direct lookups report zero search samples. The same action draw is reused at every checkpoint. Deadlines are cooperative and can overrun during a bounded unit. A timeout before any checkpoint uses P0 check/fold.

## Corrected external sampling

Use the same Godot version for regeneration. The runtime action-tree implementation is identical in the original D and E checkouts. The training configuration is `es-v2:two:6-2-2-2:explore20`. Old checkpoints do not resume into the new sampler.

Each 12-orbit cycle schedules six preflop orbits and two orbits apiece starting on flop, turn and river. Each postflop pair includes a passive history and a 3 BB opening raise followed by calls and checks. The starting states define a training mixture. Its frequency is not an estimate of how often each public history occurs in play.

Before the traverser's second branch, sample other actors from 80% regret-matched policy and 20% uniform legal actions. For an observed prefix write `q` for the product of proposal probabilities and `p` for the opponents' target probability product. Enumerated traverser actions do not enter either product. For every traverser information set accumulate the action distribution with weight `own_reach / q`, and its regret vector with weight `p / q`. On the way back up multiply each sampled suffix by its target-to-proposal ratio once. Deal probabilities cancel under the training mixture. The rollout after the last enumerated decision is on-policy. The estimates remain subject to high variance, bucket abstraction and the two-decision limit. No equilibrium or human strength follows from the test.

The uneven short river fixture assigns 90% checking and 10% shoving to the opponent. Its exact value is 44.375 BB. The fixed 2,048-draw estimator returned 44.6062 BB. The two estimated average-policy masses were 1.0051 and 0.9766 against one each, while counterfactual masses were 0.9046 and 0.0977 against 0.9 and 0.1. Uniform sampling and exact restart retain their separate checks.

The loader checks the entire runtime payload for nonempty rows, seven legal slots and the exact integer probability sum. Even a malformed row with a valid checksum fails the whole shard. The independent error path remains an explicit check/fold.

## Repeated development screen

The following is an inexpensive screen on development deals. It uses different opponents and a smaller budget than acceptance. To reproduce, overlay the A worker and tools in a temporary archive. Compare against an isolated `8be0de1` archive with identical A files, controls, work limits and seeds. Repeat with 276504 and a different output directory.

```sh
python3 tools/strength.py --hero master --control legacy_simple \
  --pool caller --pool pressure --pool legacy_simple --seats 2,4,6 \
  --stacks 50,100 --bb 20 --budget master=6,4 --groups 5 --seed 685123 \
  --out "$HOME/screen"
```

Each score is the equally weighted mean of 18 cells, five paired rotation groups per cell and 360 hands per strategy per batch. All rows in this table use the historical ten shards. A primary hit denotes an available exact or interpolated row, including its prior blend. Controls were compared without wall-clock fields.

| Variant | 685123 BB/100 | 276504 BB/100 |
| --- | ---: | ---: |
| Original E | −168.6 | −19.5 |
| Contextual prior only | +21.7 | −2.4 |
| Updated prior plus primary rows only | −79.7 | +33.4 |
| Updated prior plus original table | −144.5 | +8.8 |
| Updated search plus original table | +0.05 | +90.7 |
| Extra dynamic raise | +7.0 | +102.9 |
| Alternate exposure discount, rejected | +90.5 | −35.3 |

Set `use_pool = false` to disable secondary lookup both at the root and in continuations. In table-only mode, adding pooled rows cost 64.8 and 24.6 BB/100. In search mode, disabling them gave +133.0 and +103.6 BB/100, an improvement of 132.9 and 13.0 across the three pools. Excluding the pressure pool changed this to losses of 44.0 and 17.5. Keep the secondary contribution enabled by default. A separate attempt to add a fourth, always-calling response model gained 128.8 in one batch and lost 73.0 in the other. It was discarded.

The updated search gained 168.6 and 110.2 BB/100 relative to the original. Estimated paired standard errors were 257.4 and 248.6. Earnings rose in both samples. The trials cannot establish a significant lead. An additional raise size gained 7.0 and 12.2 BB/100 over the updated search. These small changes remain uncertain. Leave the default sizing unchanged. The additional exposure discount failed to repeat its first improvement. These results do not establish a lead over Hell or a real-world strength tier.

A separate sizing trial moved non-premium preflop shoves to the largest regular raise whenever the effective raise exceeded three times the post-call pot. Premium hands used a starting class score of at least 0.8. Against the same deals the restriction gained 112.4 and 170.1 BB/100. Removing pressure still gave gains of 78.8 and 188.2. A higher-work follow-up on seed 486212 lost 237.2 BB/100 against the unrestricted search. It used 27 samples, four layers and three groups per cell against callers and legacy Simple. The apparent benefit failed to repeat under that budget. Keep the unrestricted action set.

### New training versus original runtime data

Substituting only the newly trained 50 and 100 BB rows in the same search gave −107.0 and +96.3 BB/100. Against the updated search with the original runtime tables, that is −107.1 and +5.7 BB/100. The pressure pool regressed in both samples. Primary river hits changed from 3 of 180 to 5 of 185, and the visited decisions differed. This trial did not establish a repeatable gain from the new tables. The 50 and 100 BB runtime data retain the original weights, with their known visitation bias. The corrected training code is for new experiments.

In the separate 10 and 200 BB test, replace the depth rule in a temporary copy with nearest-depth selection among 10, 50, 100 and 200 BB, breaking ties towards the lower depth. Add the trial 10 and 200 BB files to that copy. Use `--stacks 10,200` with seeds 317974 and 425868. The original mapping scored +604.5 and +191.8 BB/100. Dedicated short and deep shards scored +154.2 and +440.6 BB/100. The change of direction and the paired standard errors of 315.6 and 197.9 do not support promotion.

The 20-shard experiment completed 26,112 iterations with 361,211 terminal settlements over 224.1 seconds of trainer time, including writes. This averages 116.5 iterations per second. Peak process RSS was 154.3 MiB. Nine shards ran alone and eleven allowed another fixed-work development job on the same machine. None overlapped a timed test. These measurements cover the short trial only. There are 13,286 primary and 5,702 secondary rows in 251,502 bytes, with another 60,059 cold entries kept in checkpoints. The initial results did not justify extending this sampling schedule to the 30-minute limit.

A separate replay re-packed each checkpoint and compared every row with the runtime binary. Across 1,280 fresh hands it tested 7,740 decisions. Of 6,837 matched positions, 3,819 used pooled rows. Quantization changed nine choices, with maximum projected total variation 0.003032. Both versions followed the full-precision trajectory and checked or called on misses. This measures compression error only. A fresh run of the 2-player 10 BB shard reproduced all bytes of the checkpoint, runtime binary and manifest.

A matched-deal breakdown of the normal depths traced large losses against pressure to early shoves. Against this pool the new table lost ground in both trials when the first differing action was a preflop decision with a primary hit on both sides. Of 3,429 published preflop primary rows in the six trial shards, 2,095 had at most three observations. For high stack-to-pot ratios above 20 and prices up to half the pot, the 139 preflop rows assigned an unweighted mean 20.1% to the jam slot. On the river, 737 of 768 published rows had at most three observations. The corrected estimator still has high variance and the initial uniform policy can dominate sparse rows.

We tested a second proposal for the six normal-depth shards. At an unseen key, initialize the target from `Policy.project(opts, Policy.prior(node, actor))` before mixing in 20% exploration. Retain regret matching on later visits. Use an isolated checkpoint revision. With the new initial policy, the uneven short tree gave 49.1239 BB exactly and 49.4013 BB from sampling. The six runs took 175.2 seconds, reaching 12,288 iterations and 212,364 terminal settlements with 156.5 MiB peak process RSS. The number of published preflop rows with average accumulated mass above 50 fell from 1,421 to 651. In the high-depth, low-price subset the mean jam probability was still 19.8%. Against the same controls the new search with this table scored +22.9 and −185.4 BB/100. It lost ground against pressure in both samples. Keep this alternative out of the default trainer.

## Historical measurements for the original E tables

The rest of this file describes the previous training schedule and earlier search implementation at `8be0de1`. These results are development history.

On an Apple M5 Max (128 GiB, macOS arm64), one local training process at a time. The 128-iteration heads-up pilot ran at 90.6 iterations/s. The ten small runs totaled 18,432 iterations, 290,294 terminal settlements and 189.0 s including initial writes. Peak process RSS was about 152 MiB. Checkpoints totaled 2,015,183 bytes. The final repack contains 10,525 primary and 3,420 secondary rows in 183,711 bytes (780,732 raw). Another 37,190 sparse or zero-reach primary rows remain checkpoint-only. These short trials do not establish sustained four-hour throughput.

The short heads-up river fixture gave −24.875 BB under exact traversal and −24.0996 BB for 512 sampled uniform traversals. Split training reproduced both RNG states and every accumulator. Cumulative 8-bit quantization conserves probability mass. Rows over 0.003 total variation retry at 16 bits (5,030 rows). Across 640 fresh fixed-seed hands the compression probe compared 3,707 matched positions, including 1,765 pooled, out of 3,899. Four draws changed actions. Maximum variation after legal projection was 0.003345. This isolates quantization of individual rows, using passive play on misses and the full-precision path for both versions. It does not measure EV loss.

| Isolated cold read | File bytes | Desktop ms / allocated bytes | Chrome WebAssembly ms / allocated bytes |
| --- | ---: | ---: | ---: |
| 2 seats, 100 BB | 32,174 | 0.831 / 596,577 | 3.655 / 536,145 |
| 4 seats, 50 BB | 30,066 | 1.311 / 722,768 | 1.460 / 639,680 |

A standalone debug probe used the same table reader and Godot 4.7.2 web template. The two-shard probe pack transferred 67,140 bytes over loopback in 135.77 ms. Times include checksum, decompression and decoding. Allocation deltas use Godot static memory while the decoded shard is held. Single samples exclude whole-browser memory, real hosting, mobile and game integration.

## Paired development checks

In temporary archives only, overlay A's `tests/strength` and `tools/strength.py` at `61eaf83`. For D comparisons add `scripts/ai/hell` and `scripts/ai/solver/cfr.gd` from `4f91610`. The rules and shared action tree were unchanged. Import each archive first. Use one worker and change only the mode initializer in temporary copies for the three ablations.

```sh
python3 tools/strength.py --hero master --control legacy_simple --pool legacy_simple --pool pressure --pool caller --samples 4 --time-ms 100 --depth 4 --groups 5 --seats 2,3,4,5,6 --stacks 50,100 --seed 252616 --workers 1 --out "$HOME/ablation-$mode"
python3 tools/strength.py --hero master --control hell --pool legacy_simple --pool pressure --samples 27 --depth 4 --time-ms 100 --groups 5 --seats 2,4,6 --stacks 50,100 --seed 77702 --workers 1 --out "$HOME/compare"
```

Balanced profiles, seats rotated on each deal, reset stacks. Results below give equal weight to each seat-count, depth and opponent cell. Paired intervals resample whole deals within each cell 20,000 times (seed 888888). With only five groups per cell these are exploratory intervals. The raw tool score weights larger tables more heavily. All three modes used the same shards.

| Mode | Hands | BB/100 | Decisions | Primary / pooled / prior | p95 ms | Deadlines |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Table | 600 | −87.69 | 1,380 | 355 / 648 / 377 | 1.70 | 0 |
| Search | 600 | +80.64 | 1,314 | 351 / 625 / 338 | 86.93 | 57 |
| Dynamic | 600 | +49.47 | 1,315 | 353 / 624 / 338 | 91.34 | 61 |

Search minus table was +168.33 BB/100 (95% interval −148.70 to +484.45). Dynamic minus search was −31.17 (−154.41 to +65.70). Search finished at least one world on 731 decisions. Search scores by opponent were −18.44 versus old Simple, −154.59 versus pressure and +414.95 versus callers. An earlier primary-only search trial on the same seeds scored +206.51 overall, with 1,016 prior-only decisions out of 1,368. The added secondary coverage has no demonstrated strength benefit. Retain both results for development.

| Search street | Decisions | Primary | Pooled | Prior only |
| --- | ---: | ---: | ---: | ---: |
| Preflop | 704 | 321 | 331 | 52 |
| Flop | 268 | 26 | 191 | 51 |
| Turn | 190 | 4 | 71 | 115 |
| River | 152 | 0 | 32 | 120 |

### D comparison

For the second run, substitute seed 77807 and a fresh output directory. The two candidates faced identical pools, with 240 hands per strategy per run. A separate pass checked rotation, shared actor cards and button, legal amounts, chip balance, score and paired uncertainty against the saved groups.

| Seed | Master BB/100 | Hell BB/100 | Difference and exploratory 95% interval | Master deadlines | Hell deadlines |
| --- | ---: | ---: | ---: | ---: | ---: |
| 77702 | +45.42 | −86.18 | +131.60 [−413.62, +680.33] | 261/419 | 200/542 |
| 77807 | −266.81 | +482.51 | −749.32 [−1,419.69, −59.47] | 275/410 | 151/507 |

The replication went against Master. Deadline counts include decisions with an accepted partial search of complete worlds. Master used the primary table on 306 of 829 decisions across both runs, including one table-only interruption, the secondary blend on 438 and the prior alone on 85. Hell fell back to check/fold 190 times. The two batches are small, the effect changes sign and deadlines differ in practice. Keep the candidate offline. Before any promotion, improve late-street coverage and cost, then have the independent evaluator run locked blind groups. No professional-strength claim follows from these experiments.
