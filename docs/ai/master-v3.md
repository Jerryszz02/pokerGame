# Offline M3 experiment

See [the latest paired review](master-v3-review.md), [the initial six rounds](master-v3-results.md) and the [additional development trials](master-v3-followup.md). The original run used Godot 4.7 stable Mono (5b4e0cb0f).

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

The training unit is the active step time for 512 sampled four-seat deals. Use the same time milestones for each method and seed, excluding exports. The log includes child user CPU time. Exact traversal counts can differ by machine. Restoring the same RNG and regret state and advancing the same number of traversals must reproduce the table exactly. The full-path sampler corrects proposal probabilities at each traversed edge. The external sampler expands every traverser action and samples the other seats. Both accumulate policy mass with own reach divided by sampled prefix reach. The exported average backs off to coarser rows with effective-sample shrinkage. In the initial experiments tables affect only the tested seat’s base policy. The later centered ablation also checks each simulated responder’s own visible state against the table. The retained policy uses neither lookup.

## Formal evaluation boundary

Development diagnostics use paired two-sided 95% normal intervals or the stratified paired bootstrap as specified in each report. They are unsuitable for promotion claims. The next formal round is 2, with one-sided tail probability 0.05 / (2 × 3 × 8). The statistical helper uses the project's lower of the paired stratified bootstrap and a conservative t bound. Formal evaluation requires a separate frozen registration and two complete unseen batches. No development command creates a blind schedule. Historical controls, unobserved opponents and budgets must be checked at registration. No inference about human opponents follows from these experiments.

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

## Replaying the follow-up development grids

The [additional trials](master-v3-followup.md) use the same offline boundary. The extension started at 17:09:08 UTC on December 27 and ends at 17:09:08 UTC on December 28, 2026. It removes the version count limit. Neither the extension nor the runs below consume a formal challenge round. Keep outputs outside the project.

Use the bank, mixed reference and R2 loss files from the earlier commands. Rebuild any self-play snapshots with the original iteration counts before comparing path and external opponents. The new development grids use `legacy_medium`, `legacy_hard`, `medium` (B3), `master` (E3) and, only for four seats at 50 BB, the three original seeds per training method. A job identifier determines the deal, action and search streams. Use the same basename under a fresh parent for a replay, or the same directory with an unchanged manifest to resume. The runner verifies hashes before reusing completed shards.

### Local runtime

The follow-up uses Godot 4.7.2 stable (`ed1daf0bf`) after the initial editor trials. The optional private pack needs an existing editor and an installed export template of exactly the same version. The runner packages the local GDScript, solver fixtures and headless entry scripts. It never exports a playable build. The pack marked fixed-only narrows six or seven cards to a winning subset **inside** `HandEvaluator.evaluate()` for development runs. It retains the original comparison and tie-breaking path. Tests compare the entire result, including tied card representatives, with the unmodified evaluator over 105,322 rank, suit and random examples. The fixed-only pack refuses clocked jobs. The original evaluator is used for timing. Omit `M3_LAB` to run directly with the configured editor.

```sh
R="$OUT/more"
mkdir -p "$R/runtime"
G47=/path/to/matching/Godot
TEMPLATE="$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable/macos.zip"
"$G47" --headless --path . --import
"$G47" --headless --path . -s tools/master/lab/verify_subset.gd
python3 tools/master/lab/runtime.py "$R/runtime/fixed" --editor "$G47" --template "$TEMPLATE" --fixed-only
python3 tools/master/lab/runtime.py "$R/runtime/stock" --editor "$G47" --template "$TEMPLATE"
export M3_LAB="$R/runtime/fixed"
python3 "$V/test_development.py"
```

### Fixed-work ablations and public predictions

See [the per-version record](master-v3/followup/rounds.jsonl) for all candidate flags, both sample counts per cell, opponent pools, times, controls and paired intervals. A positive table difference means that the fixed seat won less. All six table cells are separate from the single-seat samples.

```sh
ARMS='{"pooled":{"options":{"post":"pooled"}},"mixed":{"options":{"post":"mixed"}}}'
python3 "$V/measure.py" "$R/meas9" "$OUT" --deadline "$D" --arms "$ARMS"
python3 "$V/series.py" "$R/r9" --deadline "$D" --arms "$ARMS" --base r2 --single 30 --table 15 --chunk 5
python3 "$V/batch.py" "$R/response-fit" '{"entry":"sessions","jobs":[{"split":"fit-a","count":320,"hands":20}]}' --chunk 4 --deadline "$D"
python3 "$V/batch.py" "$R/response-review" '{"entry":"sessions","jobs":[{"split":"review-a","count":140,"hands":20}]}' --chunk 4 --deadline "$D"
python3 "$V/public_study.py" "$R" "$R/public-1" --deadline "$D"
SWITCH='{"mixed":{"policy":"development","options":{"post":"mixed"}},"staged":{"policy":"development","options":{"post":"staged"}}}'
python3 "$V/transitions.py" "$R/switch" --count 5 --arms "$SWITCH" --deadline "$D"
python3 "$V/challenge_dev.py" "$R" counter14 --arms '{"r2":{"policy":"retained"},"mixed":{"policy":"development","options":{"post":"mixed"}},"staged":{"policy":"development","options":{"post":"staged"}}}' --count 40 --deadline "$D"
```

For the centered training comparison, use the editor with the original evaluator for training and reconstruction. The timers are part of the training experiment, so rebuilding logged iteration counts is necessary for exact table replay. Only re-enable the fixed pack for the subsequent fixed-work ablation.

```sh
unset M3_LAB
T="$R/centered"
mkdir -p "$T/replay"
cp "$OUT/points.jsonl" "$T/points.jsonl"
cp "$R/r2-reference.jsonl" "$T/reference.jsonl"
python3 "$V/learn.py" "$T/learn" --centered --deadline "$D"
"$G" --headless --path . -s tests/master_v3/weights.gd -- "$T/replay" "$T/learn/curves.json"
M3_LAB="$R/runtime/fixed" python3 "$V/ablate.py" "$T" centered11 --count 30 --base '{"samples":73,"respond_from_table":true}' --deadline "$D"
```

For example, reproduce the expanded sizing grid and its stratified analysis from the matching lab. The original training weights can be reconstructed from the recorded traversals into `$OUT/rebuilt` using the earlier weight check.

```sh
export M3_LAB="$R/runtime/fixed"
ARMS='{"mixed":{"options":{"post":"mixed"}},"adjacent":{"options":{"post":"mixed","sizes":"adjacent"}},"added":{"options":{"post":"mixed","sizes":"added"}},"replace":{"options":{"post":"mixed","sizes":"replace"}}}'
python3 "$V/measure.py" "$R/meas16" "$OUT" --deadline "$D" --arms "$ARMS"
python3 "$V/series.py" "$R/r16" --deadline "$D" --arms "$ARMS" --base mixed --pools legacy_medium legacy_hard medium master path external --snapshots "$OUT/rebuilt" --single 30 --table 20 --chunk 5
python3 "$V/synthesis.py" "$R/r16-report.json" "$R/r16" --arms mixed adjacent added replace --controls hard r2 mixed --bank "$R/meas16" --source "$OUT"
python3 "$V/impact.py" "$R/r16" "$R/r16-impact.json" --arm adjacent
```

The development selection uses every one of the ten known profiles in the fresh cross-test. A successful selection requires the specified cost, gain and opponent checks. A diagnostic replay can still be saved when selection fails. The corrected challenge statistics in `precision.gate` require the original registered counts for six schedules. Single-seat, M2 and held-out deltas use the same primary schedule. Single and equal-time keys are `2p-50-A` through `6p-100-D`. Table keys are e.g. `medium-Rock`. Direct-play keys are `2p-50-duel` and `2p-100-duel`. Match keys are `4p-50-free` and `4p-50-night`. A statistical check on synthetic arrays cannot establish that a registration, its policy hashes, hidden-card checks or a blind run actually occurred.

The exact development comparison can be replayed after creating `meas15` and `meas16` with the saved settings. Use the original evaluator for the second step. The opponent search freezes the whole profile grid before cross-testing on a new stream.

```sh
RIVALS='{"r2":{"policy":"retained"},"mixed":{"policy":"development","options":{"post":"mixed"}},"individual":{"policy":"development","options":{"post":"mixed","seats":"independent"}},"adjacent":{"policy":"development","options":{"post":"mixed","sizes":"adjacent"}}}'
TRIALS='{"mixed":{"policy":"development","options":{"post":"mixed"}},"individual":{"policy":"development","options":{"post":"mixed","seats":"independent"}},"adjacent":{"policy":"development","options":{"post":"mixed","sizes":"adjacent"}}}'
M3_LAB="$R/runtime/fixed" python3 "$V/challenge_dev.py" "$R" allstyles --arms "$RIVALS" --all-cross --count 100 --deadline "$D"
export M3_LAB="$R/runtime/stock"
python3 "$V/series.py" "$R/choice" --deadline "$D" --arms "$TRIALS" --base r2 --controls hard r2 --mode grid --pools legacy_medium legacy_hard medium master --single 8 --table 16 --chunk 4 --ms 900
python3 "$V/select_dev.py" "$R/choice" "$R/allstyles" --banks "{\"mixed\":\"$R/meas15\",\"individual\":\"$R/meas15\",\"adjacent\":\"$R/meas16\"}"
python3 "$V/synthesis.py" "$R/choice-report.json" "$R/choice" --arms r2 mixed individual adjacent --controls hard r2
```

## Selected offline replay

The [development selection](master-v3/followup/selection.json) picked `m3-mixed` from round 9. The replay at `scripts/ai/master_v3/pinned.gd` is independent of development flags. Its preflop policy is unchanged from R2. On later streets, it divides each simulation batch across four public response assumptions. The independent second draw can cap a proposed commitment even after pooling the two estimates. The fixed replay uses 73 samples, depth cap 4 and no learned table. Neither this policy nor the R2 comparison is registered in the game.

To rerun the timed development review, use the stock pack built with the pinned script present. Use a fresh parent directory to reproduce a previously completed experiment. Keep the exact basenames below, since they are part of the random streams. The [review record](master-v3/followup/development-review.json) contains the original engine and pack hashes, schedules, controls and number of complete rotations. The four known development opponents do not include the held-out strategies. Do not substitute these results into the formal challenge.

```sh
export M3_LAB="$R/runtime/stock"
"$G47" --headless --path . --quit-after 10 -s tests/master_v3/pinned.gd
mkdir -p "$R/verify"
cp "$OUT/points.jsonl" "$R/verify/points.jsonl"
python3 "$V/validate.py" "$R/verify" pinned --policy res://scripts/ai/master_v3/pinned.gd --samples 73 --deadline "$D"
ARM='{"policy":"pinned","samples":73}'
ARMS='{"candidate":{"policy":"pinned","samples":73}}'
review_grid() {
  local dir="$R/final-review-$1"
  local mode="$1" ms="$2" single="$3" tables="$4"
  shift 4
  python3 "$V/series.py" "$dir" --deadline "$D" --arms "$ARMS" --controls "$@" --base candidate --mode grid --pools legacy_medium legacy_hard medium master --ms "$ms" --single "$single" --table "$tables" --chunk 5 &&
  python3 "$V/synthesis.py" "$dir/report.json" "$dir" --arms candidate --controls "$@" &&
  python3 "$V/impact.py" "$dir" "$dir/impact.json" &&
  python3 "$V/review_dev.py" "$dir" "$mode"
}
review_grid single 1200 30 0 hard master_v2 &&
review_grid table 1200 0 60 hard master_v2 &&
python3 "$V/endurance.py" "$R" final-endurance --arm "$ARM" --count 30 --duel-count 240 --stress-count 15 --deadline "$D" &&
review_grid equal 900 30 0 hard &&
python3 "$V/budget.py" "$R" final- > "$R/final-budget.json"
```

The `validate.py` run uses separate search and action seeds at each time limit. In fixed-work mode it swaps hidden cards, reverses the undealt deck, changes opponent metadata, and compares the entire response except measured elapsed time. The 10,000 tests reuse the bank with independent random seeds. The bank contains more than one stress class, so 10,000 tests do not imply 10,000 distinct source hands.

Use `python3 "$V/review_matches.py" "$R"` after all four schedules complete to check the original pack, policy digest, opponent pools, time limits and sample sizes against the recorded run. The check rejects a different pack even if it can run the replay. The summary splits direct play by its recorded index boundary within each depth and reports free and night matches by complete seat rotations. A result of 0.25 in a four-seat rotation means one championship. Durations and early exits are counted by match, with no truncation of free play.

To align the original high-cost decisions with all independent validation seeds, run `python3 "$V/seed_audit.py" "$R"` after building `meas15` and completing the pinned replay checks. The optional `--repeat-until "$D"` repeats the 14 selected diagnostic cases using matched random seeds and two work limits. Run this fixed-work diagnostic separately from timed games. It keeps the reference actions and measured values fixed. The per-case intervals cover resampling the decision seeds only.

An independent recheck uses new stream labels after the whole recorded review. It covers the four default single-seat pools, six table cells, all stress depths, the previously adverse six-seat equal-time cell against legacy Medium at 50 BB, and the previously weak four-seat Balanced profile against legacy Hard. Add every cell whose descriptive 95% upper endpoint is below zero against either control. Keep a single appearance per target, with no pooling into the discovery samples. Run `python3 "$V/review_recheck.py" "$R" --count 10` for the time estimate without starting a game. Fix the count using available time before passing `--deadline "$D"`. The command preserves the schedule in `final-recheck-plan.json` and refuses later resizing.

The recorded recheck uses 45 rotations per cell, chosen from completed runtime measurements. Use the stock lab and the first complete timed schedules to reproduce it. For an exact historical pack, build with the GDScript at `4bddc19` and retain its source manifest. Later optional ablations add separate scripts to the lab. The main review and the recheck require the original pack digest.

For the 45-group recheck export, run `python3 "$V/review_recheck.py" "$R" --count 45 --report "$R/recheck-export.json"` after completing the timed recheck. Independently, `python3 "$V/replay_grid.py" "$R" --deadline "$D"` compares the first full cycle of five styles from each batch and cell against the corresponding timed records. This fixed-work check also records a separate comparison against R2. Use a fixed-work lab containing every original source digest, including the pinned replay. Neither command changes the original scores.

### Opening decisions against the two development groups

Run `python3 "$V/opening_review.py" "$R" "$R/opening-review.json"` with the completed `meas15` bank, the copied `verify/points.jsonl`, the recorded single-seat and equal-time grids, and the 45-group paired recheck. This reads existing checkpoints only. The [opening analysis](master-v3/review/opening.json) splits results at the original 6 BB or call-off boundary, including every rotation in the denominator. It separates the original Medium and Hard from B3 and E3 for reporting. Only the after-hand analysis sees replies to a particular reraise. The independent pricing comparison uses the natural decisions in the existing bank and reports both the sampled pair and its full action distributions. All subsets are exploratory. None enter selection or the formal gate.

### Stratified development study

The first 16 trials and the pinned review precede this separate study. Build a new fixed-only lab containing the stratified scripts. Keep the source files and pack used for the pinned timed review. Run each step to completion before starting the next one.

```sh
"$G47" --headless --path . --quit-after 10 -s tests/master_v3/stratified.gd
python3 tools/master/lab/runtime.py "$R/runtime/r17-fast" --editor "$G47" --template "$TEMPLATE" --fixed-only
export M3_LAB="$R/runtime/r17-fast"
ARMS='{"mixed":{"policy":"pinned"},"board":{"policy":"stratified_board"},"reply":{"policy":"stratified_reply"},"both":{"policy":"stratified"}}'
python3 "$V/measure.py" "$R/meas17" "$OUT" --deadline "$D" --arms "$ARMS"
python3 "$V/series.py" "$R/r17" --deadline "$D" --arms "$ARMS" --base mixed --pools legacy_medium legacy_hard medium master path external --snapshots "$OUT/learn/holdem" --single 30 --table 20 --chunk 5
python3 "$V/synthesis.py" "$R/r17-report.json" "$R/r17" --arms mixed board reply both --controls hard r2 mixed --bank "$R/meas17" --source "$OUT"
python3 "$V/strata_study.py" "$R" --deadline "$D"
```

### Explaining the repeated cases

After the selected-case repetition, use a **new stock** lab that includes `tools/master/v3/case_models.gd`. Run `python3 "$V/case_models.py" "$R" --deadline "$D"` with that lab in `M3_LAB`. This diagnostic compares the same two actions in independent batches under six fixed model settings. The script replays only the public prefix before masking. A positive gap favors the reference action over the tested action. These measurements estimate conditional differences for the selected cases only.

### Betting horizon development study

Use the fixed-only runtime with the future-bet scripts included. Leave the registered mixed replay unchanged.

```sh
"$G47" --headless --path . --quit-after 10 -s tests/master_v3/future_bets.gd
python3 tools/master/lab/runtime.py "$R/runtime/r18-fast" --editor "$G47" --template "$TEMPLATE" --fixed-only
export M3_LAB="$R/runtime/r18-fast"
ARMS='{"mixed":{"policy":"pinned"},"future":{"policy":"future_bets"}}'
python3 "$V/measure.py" "$R/meas18" "$OUT" --deadline "$D" --arms "$ARMS"
python3 "$V/series.py" "$R/r18" --deadline "$D" --arms "$ARMS" --base mixed --pools legacy_medium legacy_hard medium master path external --snapshots "$OUT/learn/holdem" --single 18 --table 12 --chunk 5
python3 "$V/synthesis.py" "$R/r18-report.json" "$R/r18" --arms mixed future --controls hard r2 mixed --bank "$R/meas18" --source "$OUT"
python3 "$V/impact.py" "$R/r18" "$R/future-impact.json" --arm future --control mixed
```
