# Offline M3 experiment

See [the initial six rounds](master-v3-results.md) and the [additional development trials](master-v3-followup.md). The original run used Godot 4.7 stable Mono (5b4e0cb0f).

M3 is available only through explicit local strategy requests. The game has no M3 menu entry. Run from the repository root with an imported Godot 4 project. Set `G` to the Godot executable and `DOTNET_ROOT` when using the Mono build. NumPy is needed only for the existing paired statistical analysis.

## Controls and sampling units

The base is `85f52f2`. Keep archival C4 at 32 samples, depth 4. The M2 scripts and 20 binary tables are copied byte for byte from `feb51ab`, with 13 samples including the checkpoint and depth 4. The archive remains `e97362d`. Compare the old 24-cell and 3-cell results separately in [the original first-round report](https://github.com/Jerryszz02/pokerGame/blob/f1691d1/docs/ai/master-v2-results.md). No legacy challenge hands enter the new bank.

Each development job hashes its own split, seat count, depth, pool, style and group index. The arena uses the original table runner and rotates the focal seat through all positions on the same deal. Sample and action draws are separated by position and turn. The bank draws one decision per hand independently of its outcome. It mixes a card-dependent policy prior, Simple and periodic Medium seats. The supplement selects among decisions facing a large commitment. Natural and supplemental results remain separate. High cost includes a facing shove, a call-off, or a call or frozen action costing at least 20 BB or 1.5 pots. New high-cost choices are flagged separately.

Strategies receive isolated snapshots through AiDecision. The diagnostic runner alone retains the line for reproduction. It replays the public prefix before calling the strategy. Synthetic cards exclude the known board and hero hand. The sole payoff is the change to the acting stack from that decision, divided by the big blind. PokerRound resolves every action, refund, side pot and showdown. The one-street search still responds to every raise on that street. Deeper continuation varies aggression. A completed checkpoint survives interruption.

The development reference uses a frozen M2 likelihood prior and three response settings. For each setting, 96 jointly sampled worlds select one action and another 96 estimate its advantage over the chosen action. Every root shares cards and response draws indexed by street, actor and occurrence. The reference uses complete continuation through the river. The independent estimator can be negative. It shares response assumptions with the candidate and cannot certify playing strength. The reported error categories are diagnostics on realized choices. A size mistake is separate from a shove or omitted value bet.

## Reproduction

Use a fresh output directory outside the import tree. Set an absolute Unix deadline with enough time left for reporting. The original run started on 2026-12-27 at 03:19 UTC, with a maximum duration of 24 hours and six algorithm versions. Development comparisons run at most two Godot workers. Timed runs and training run separately. Repeat an identical command after interruption. Completed shards are validated against stored hashes. Use the exact code revision from the run and preserve the original directory. A changed manifest requires a new output directory.

```sh
export OUT=/absolute/path/to/new/m3-run
export G=/Applications/Godot_mono.app/Contents/MacOS/Godot
export DOTNET_ROOT="$HOME/.dotnet"
mkdir -p "$OUT"
D=$(( $(date +%s) + 82800 ))
V=tools/master/v3
"$G" --headless --path . --import
"$G" --headless --path . -s tests/master_v3/settlement.gd
"$G" --headless --path . -s tests/master_v3/replay.gd
python3 "$V/test_stats.py"
python3 "$V/batch.py" "$OUT/bank" '{"jobs":[{"kind":"bank","split":"natural","count":3000},{"kind":"bank","split":"pressure-points","count":2300,"stress":true}]}' --deadline "$D" --chunk 50
python3 "$V/points.py" "$OUT/bank" "$OUT/points.jsonl"
python3 "$V/batch.py" "$OUT/hidden1" "{\"entry\":\"audit\",\"jobs\":[{\"bank\":\"$OUT/points.jsonl\",\"hidden\":true,\"samples\":10,\"count\":10000}]}" --deadline "$D" --chunk 100
python3 "$V/study.py" "$OUT" reference audit --count 3191 --chunk 16 --worlds 96 --samples 37 --arms strategy,anchored --deadline "$D"
python3 "$V/trial.py" "$OUT" forecast forecast --count 96 --deadline "$D"
python3 "$V/trial.py" "$OUT" ranges points --count 3191 --deadline "$D"
python3 "$V/learn.py" "$OUT/learn" --deadline "$D"
```

The training unit is the active step time for 512 sampled four-seat deals. Use the same time milestones for each method and seed, excluding exports. The log includes child user CPU time. Exact traversal counts can differ by machine. Restoring the same RNG and regret state and advancing the same number of traversals must reproduce the table exactly. The full-path sampler corrects proposal probabilities at each traversed edge. The external sampler expands every traverser action and samples the other seats. Both accumulate policy mass with own reach divided by sampled prefix reach. The exported average backs off to coarser rows with effective-sample shrinkage. Tables affect only the tested seat's base policy. Simulated responders never consult a blueprint.

## Formal evaluation boundary

Development diagnostics use paired, descriptive two-sided 95% normal intervals. They are unsuitable for promotion claims. The next formal round is 2, with one-sided tail probability 0.05 / (2 × 3 × 8). The statistical helper uses the project's lower of the paired stratified bootstrap and a conservative t bound. Formal evaluation requires a separate frozen registration and two complete unseen batches. No development command creates a blind schedule. Historical controls, unobserved opponents and budgets must be checked at registration. No inference about human opponents follows from these experiments.

### Component and cost studies

The main development reference took about 32 minutes on the original two workers. Do not mix its rows with other menus. `trial.py ranges` assembles the reference file from completed shards. The mixture audit reconstructs M2's conditional weights with the frozen sample stream, the C4 preflop and postflop probabilities and the M3 opening distribution. It checks the realized move for every point. Additional sizes with nonzero control probability use the original independent measurement stream, with the reference winner unchanged.

```sh
python3 "$V/batch.py" "$OUT/mixed" "{\"entry\":\"mixtures\",\"jobs\":[{\"bank\":\"$OUT/points.jsonl\",\"reference\":\"$OUT/reference.jsonl\",\"count\":3191}]}" --deadline "$D" --chunk 32
python3 "$V/report.py" "$OUT/mixed" > "$OUT/mixed/summary.json"
python3 "$V/ablate.py" "$OUT" table1 --count 12 --deadline "$D"
python3 "$V/study.py" "$OUT" resource pilot --count 3 --chunk 3 --samples 37 --arms anchored --ms 1200 --deadline "$D"
python3 "$V/precision.py" "$OUT/resource" anchored > "$OUT/precision.json"
python3 "$V/sweep.py" "$OUT" r1 --groups 15 --deadline "$D"
python3 "$V/challenge_dev.py" "$OUT" counter1 --arms '{"anchor":{}}' --count 3 --deadline "$D"
python3 "$V/trial.py" "$OUT" r1-table table --count 3 --arms '{"anchor":{}}' --deadline "$D"
python3 "$V/rounds.py" "$OUT" 2 --base anchor --arms '{"anchor":{},"more":{"samples":73},"paired":{"pooled":true,"samples":73}}' --deadline "$D"
python3 "$V/challenge_dev.py" "$OUT" counter2 --arms '{"more":{"samples":73}}' --count 3 --deadline "$D"
python3 "$V/rounds.py" "$OUT" 3 --base more --arms '{"more":{"samples":73},"realize":{"samples":73,"realize":true}}' --deadline "$D"
python3 "$V/rounds.py" "$OUT" 4 --base more --arms '{"more":{"samples":73},"river":{"samples":73,"integrate":true}}' --deadline "$D"
python3 "$V/rounds.py" "$OUT" 5 --base more --arms '{"more":{"samples":73},"position":{"samples":73,"position":true}}' --groups 24 --tables 4 --deadline "$D"
python3 "$V/rounds.py" "$OUT" 6 --base more --arms '{"more":{"samples":73},"adaptive":{"samples":145,"allocation":true}}' --groups 24 --tables 4 --deadline "$D"
```

### Retained R2

The frozen entry is [retained.gd](../../scripts/ai/master_v3/retained.gd) at `f569c62`. Construct a local request with `AiStrategy.candidate("master_v3", Fixed.VERSION, Fixed, sample_seed, action_seed, Fixed.SAMPLES, Fixed.DEPTH, time_ms)` and use `AiDecision.decide_offline`. See [the equivalence check](../../tests/master_v3/retained.gd). The development label `more` denotes the same policy. The base strategy file is the original uniform ablation. The 73-sample cap includes one complete legal checkpoint and at most 72 sampled worlds.

```sh
"$G" --headless --path . -s tests/master_v3/retained.gd
mkdir -p "$OUT/rebuilt"
"$G" --headless --path . -s tests/master_v3/weights.gd -- "$OUT/rebuilt"
python3 "$V/validate.py" "$OUT" retained --samples 73 --deadline "$D"
python3 "$V/endurance.py" "$OUT" endurance --arm '{"samples":73}' --count 4 --deadline "$D"
python3 "$V/confirm_dev.py" "$OUT" --arm '{"samples":73}' --deadline "$D"
python3 "$V/recheck.py" "$OUT" --deadline "$D"
python3 "$V/budget.py" "$OUT" > "$OUT/revised-budget.json"
python3 "$V/evidence.py" "$OUT" "$OUT/evidence" --through 6 --final-review
```

The retained comparison uses two new development batches with equal cell weights, five full rotations per cell per batch for the single-seat grid, eight for the table grid and three at equal time. Each batch covers 30 single-seat cells from 2–6 seats, 50/100 BB and three known pools. The table grid uses all six fixed-seat styles. `confirm_dev.py` uses 20,000 paired stratified bootstrap replicates for descriptive intervals. Timing-only probes reuse natural decisions with independent action and search streams. Neither enters formal scores. The endurance pilot uses four rotation groups per format or depth. Both match arms retain the same opening deal and identical deck order through the common hand prefix. Night wins exclude ties. Each cell has a separate descriptive normal interval. The follow-up rechecks use ten new rotations per selected cell. Selection includes all six table cells, all three default single-seat pools, the frozen counterstrategy grid, the 200 BB stress cell, and any cell with an upper normal limit below zero. These estimates stay separate from the initial results.

Raw data stay in the caller-specified output folder. Evidence exports contain decisions and statistics only. Fixed work is exactly reproducible with matching engine, source, input and stream. CPU time and timed choices can vary across machines. Self-play tables are excluded from the retained build. To reproduce the original training curves use the logged iterations and the weight reconstruction test, not a new calibration.
