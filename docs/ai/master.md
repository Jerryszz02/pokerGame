# Master offline candidate

This experiment depends on the shared solver from `48a6fb4`. Use the [offline contract](strategy-contract.md). No menu, save, export, coach or difficulty mapping changes. Keep this out of player builds pending independent evaluation.

```gdscript
const Master := preload("res://scripts/ai/master/strategy.gd")
var request := AiStrategy.candidate("master", "e2", Master, sample_seed, action_seed, 27, 4, 100)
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
for pair in 2:100 4:50 6:100 3:100 5:100 2:50 4:100 6:50 3:50 5:50
do
  seats=${pair%:*}
  bb=${pair#*:}
  target=1536
  if [ "$pair" = 4:50 ] || [ "$pair" = 2:100 ]; then target=3072; fi
  "$GODOT" --headless --path . -s tools/master/train.gd -- "$out" "$seats" "$bb" "$target" "$((250000 + seats*1000 + bb))" 512 || exit 1
done
"$GODOT" --headless --path . -s tools/master/replay.gd -- "$out"
```

Check the generated manifests against [the fixtures](../../tests/fixtures/master/). Each lists the seed, configuration, iterations, terminal count, rows, refinement count, compression error, sizes and SHA-256. The trainer writes only to its explicit output directory. For independent trials, use an isolated checkout with the new runtime files or a test subclass overriding `directory`. Never install checkpoints as runtime data.

## How it works

- A shard selects the table size and the nearest 50 or 100 BB actor starting stack. Shorter and deeper stacks extrapolate. Primary keys include street, relative seat, live count, effective stack to pot ratio, price, prior aggression, current raises and calls, commitment, hand features and last raise size. Postflop keys retain made hand, kicker band, board pairing, suit concentration and suited blockers. This lossy abstraction can merge strategically different hands.
- Each iteration rotates the traverser, samples a fresh deal and samples all other actions from regret matching. Five orbits start preflop. Three further orbits start on flop, turn and river after passive actions. At the first two traverser decisions, enumerate all distinct legal candidates. Then sample to settlement. D's `ActionTree` owns legal totals, child transitions, reach and terminal net chips. The trainer checks zero sum and defers regret updates until the traversal is complete. Average weights use own reach at visited nodes. They are visitation biased in this restricted multiplayer sampler. There is no equilibrium guarantee.
- Separate deal and action RNG states, regret vectors, average sums, visits and iteration are checkpointed losslessly by temporary write and rename. A batch stops at a complete iteration after four hours. Compressed and raw files are bounded at 256 MiB for checkpoints and 8 MiB for runtime. The reader checks size and checksum before decompressing, then validates format, shard and record kind. Only use trusted local files.
- Seven slots represent fold, check/call, 1/3, 2/3, pot, 1.5 pot and all-in. The reader interpolates responses around off-grid raises with the real pot and legal amounts intact. It merges clipped duplicate sizes and normalizes legal mass. Primary rows require two visits and positive reach. Secondary rows require four visits, share street, price, commitment and hand texture across positions, and retain blockers. On a primary miss, blend 35% secondary with 65% heuristic prior if available. Otherwise use the prior. These weights are experimental.
- Each job decodes only its own shard. A missing, corrupt or incompatible file returns explicit check/fold. Diagnostics distinguish `master_pool`, `master_prior`, `master_table` after interrupted search, and `check_fold`. Primary hits include interpolation. There is no delegation to a lower tier. Core shard failures remain a release blocker.
- The default `search` mode adds local rollouts for pots of at least 12 BB, off-grid sizes, re-raises or a gap below 0.12 between the top probabilities. Each sampled world uses fresh synthetic hands and board from unseen cards, paired across actions and three continuation policies (base, conservative, pressure). Subsequent actors use their own simulated hands. Depth is capped by the request and 12 actions. A cutoff estimates pot share heuristically, so side-pot prices at cutoffs can be inaccurate. Actual terminal settlement always uses the rules engine. The optional `dynamic` mode also tests a stack-dependent size. `table` disables search.
- P0 requires strictly increasing positive checkpoints. A searched decision reserves one unit for its policy draw and adds one per complete world. Read `analysis.worlds` for actual worlds and `analysis.cuts` for nonterminal leaves. Direct lookups report zero search samples. The same action draw is reused at every checkpoint. Deadlines are cooperative and can overrun during a bounded unit. A timeout before any checkpoint uses P0 check/fold.

## Measurements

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
