# M4 offline research

[Three-round decision, comparisons and untested gates](results.md)

This directory records development evidence. The game has no M4 entry. The frozen control is R9 at `bdede2c`. C4 uses 32 samples at depth 4 and M2 uses 13 at depth 4. Historical development opponents remain development-only.

The approved v1.1 protocol has SHA-256 `ecd5c37457c3dbf7070adce97f3529aaec76c60436b32630c813cf33fc9a492f`. The lab started at 2026-12-29 17:56:47 UTC. The computation cutoff is 2027-01-05 11:56:47 UTC, allowing six more hours for delivery within the 168-hour limit. Restarting the process preserves both deadlines. The separate blind evaluation allowance cannot extend development.

## Local execution

Use the matching 4.7.2 editor and release template, Python 3.12 and a private output path outside the project. The following steps build the unmodified development baseline from the original checkout, before installing M4 code. The coordinator reads `M4_DATA` for all local state. The commands below apply to the registered run during its authorized window.

```sh
export E="$HOME/.cache/pokergame/godot/4.7.2/editor/Godot.app/Contents/MacOS/Godot"
export TEMPLATE="$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable/macos.zip"
export PY="$HOME/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3"
export M4_DATA=/absolute/path/to/m4
V=tools/master/v4
"$E" --headless --path . --import
"$PY" tools/master/lab/runtime.py "$M4_DATA/base" --editor "$E" --template "$TEMPLATE"
"$PY" "$V/bench.py"
"$PY" "$V/bench_report.py"
```

### Preflight design

Warm up both old workloads once. Match batches contain 24 four-seat rotations at 50 BB with R9 and C4 against legacy Medium. Training batches use the centered M3 outcome sampler with 24 independent seeds, 512 traversals each. Rates include process startup, loading and writes. The coordinator alternates workloads and permutes the seven widths over three passes. It repeats 6 and 8 twice and retests the provisional winner twice. It selects the smallest eligible width reaching 95% of the fastest median by workload.

The [trial log](benchmark.json) contains wall seconds, actual child user and system CPU seconds, sampled aggregate resident memory, macOS pressure, swap, thermal status, decision P95, digests and late-to-first throughput ratios. RSS includes shared pages and may miss peaks between samples. These latency observations under load have no role in clock acceptance. All timed measurements take the queue exclusively with one worker and the original evaluator.

The match digest covers ordered actions, amounts, net chips, decision counts and fallbacks. The runner checks deal order, action legality and chip balance. The training digest includes independently checked binary exports. The restart test reconstructs every stream from step 256 and checks the full state and exported bytes at step 512.

| Processes | Groups/s | Match speedup | Traversals/s | Training speedup |
|---:|---:|---:|---:|---:|
| 1 | 0.618 | 1.00 | 558 | 1.00 |
| 2 | 1.169 | 1.89 | 1,069 | 1.91 |
| 4 | 2.034 | 3.29 | 2,014 | 3.61 |
| 6 | 2.415 | 3.90 | 2,558 | 4.58 |
| 8 | 2.845 | 4.60 | 3,173 | 5.68 |
| 10 | 3.287 | 5.32 | 3,365 | 6.03 |
| 12 | 3.580 | 5.79 | 4,195 | 7.51 |

Use 12 slots in total. The provisional match selection of 10 missed the cutoff after retesting. At 12 the last match and training rates were 96.7% and 99.4% of their respective first observations. Peak aggregate RSS was 1,333 MiB. No swap, pressure warnings, dropped groups, digest differences or restart differences occurred across 56 trials and 24 restart checks. Training uses a separate recalibration after the M4 trainer is available.

## Frozen controls and exact checks

The [control inventory and replay](replay.json) pin R9, C4, M2, the archive and the original game code. The previous reports record one consumed formal round for M2 and no M3 reveal. No subsequent formal registration was found. The next round is 2 with alpha 0.05 / (2 × 3 × 19) per endpoint. No holdout data are used here.

The three original development manifests, shard hashes and fixed schedules matched the checked-in review. Replaying the first five groups of every cell and batch reproduced public traces, net chips, decision counts and fallbacks in all 400 single-seat, 60 table and 400 equal-time-source groups. These are fixed-work checks on 4,800 + 720 + 3,200 original records. The extra R2 diagnostic does not count. The fixed-only evaluator is restricted to non-clock runs.

The [first bank](r1-bank.json) contains 3,000 independent natural decisions. Of these, 883 met the frozen high-cost definition. Another 117 came from distinct supplemental hands. All 10,000 fixed-seed hidden-card, deck and personality substitutions passed for R9 at ten samples. This check does not establish invariance for a new candidate.

The [small-game results](math.json) compare sampled increments to exact CFR for both seats, including varying chance weights and zero target probabilities. The second game has a public random card between streets and a re-raise. The sampler has full support. For an information set the average increment uses own reach and chance divided by the sampled prefix probability and the sum of chance reaches in that set. The latter prevents counting each hidden history as a separate visit. In the large abstraction, a constant per-key chance normalizer cancels when normalizing the average. The regret increment uses chance and other players' reach. The current action probability is corrected only in the child estimate. No update is published mid-traversal.

Across 2,048 to 32,768 traversals the three-seed median best-response loss fell by 74.5% and 76.4% in Kuhn, and 69.4% and 75.1% in the public-card game, respectively for path and external sampling. Exact holdings, side pots, returns, ties and reopened betting in the shared settlement engine had zero BB error.

```sh
# OLD points to the private M3 development archive containing more/final-review-*.
"$PY" tools/master/lab/runtime.py "$M4_DATA/fixed" --editor "$E" --template "$TEMPLATE" --fixed-only
"$PY" "$V/replay.py"
"$PY" "$V/points.py" 1
"$PY" "$V/verify_math.py"
"$PY" "$V/reference.py" 1
```

## Replaying the registered work

The exact packs, private action logs and training states live under the original `M4_DATA`. Keep this directory at its original path. The job manifests bind absolute paths, content digests, process caps and the original deadline. This repository contains the code, schedules, digests and summaries. It does not distribute the multi-gigabyte archives or the Godot executable. NumPy is used for statistical checks. The macOS workers use process CPU from `ps`, memory pressure and thermal checks. Use Python without optimization so assertion checks remain enabled.

Run the following from the branch root with the variables above and the original output directory. Use one command at a time. The checkpoint coordinator verifies the registered hash and every completed shard, and runs missing or damaged pieces on the original streams. A changed manifest fails closed. When everything is complete the round commands reproduce the reports without increasing the target CPU time. `status.py` only reads progress.

```sh
"$PY" "$V/status.py"
"$PY" "$V/run_round.py" 1 trainer1c-train
"$PY" "$V/run_round.py" 2 trainer2
"$PY" "$V/run_round.py" 3 trainer3
"$PY" "$V/peers.py" peer12b 1 2
"$PY" "$V/peers.py" trainer3 3
for n in 1 2 3; do
  "$PY" "$V/attribution.py" "$n"
  "$PY" "$V/package_test.py" "$n"
done
"$PY" "$V/restore.py"
"$PY" "$V/latency.py"
"$PY" "$V/review.py"
```

Each `rN/frozen/play` has an independently verified runtime, the average tables at 1×, 4× and 16×, and a SHA-256 inventory. Each `rN/frozen/resume` additionally has the solver state, previous complete save, RNG state, initialization lineage, referenced parents and export history. `package_test.py` works in temporary clean copies and replays every arm of the first complete shard from each development source. `restore.py` copies the backup for each of the nine primary snapshots and uses its original executable to recover to the recorded terminal iteration. It checks the full solver state and byte digest of the average table. CPU timestamps and temporary output filenames are excluded from solver equality.

For a separate reproduction in a clean directory, first generate both original runtimes from the clean `bdede2c` tree as described above. Use the M4 branch for all v4 programs. After creating the first point bank, run the following before the registered round commands. A fresh CPU-limited training job is a replication with its own traversal count. Recover the original iteration and exact bytes from the original archive. Run a replication in a separate checkout because a new report writes to its own tracked evidence directory.

```sh
"$PY" "$V/verify_math.py" --balanced
"$PY" "$V/learn.py" calibrate 1 trainer1c
"$PY" "$V/learn.py" train 1 trainer1c
```

The measured [M4 calibration](calibration.json) alternated 12 path jobs of 512 traversals and 12 external jobs of eight traversals. It selected 12 workers after 21 runs with identical exports. These mixed-job rates only compare process counts. They cannot compare samplers or estimate clocked acceptance time. The [recovery drills](recovery.json) cover loss of the latest training save, a truncated evaluation shard and exit during an uncommitted pointer write. The [additional exact test](math-balanced.json) checks the history mixture and both estimators.

## Research boundaries

The four-seat model is only available to the offline harness. A table requires matching menu, format and stack domain. No live difficulty uses these scripts. Only the acting seat receives its own learned continuation. Opponent response behavior uses the same public model in the matched controls. The pure and search variants share the same prior. The development bank uses all legal prices from three separately sampled response assumptions. Its EV numbers are conditional diagnostics and cannot substitute for actual chip profit.

The [peer diagnostics](peer-plan.md) use three separately trained alternative policies per round. The matching seed in each round can share training deals across methods. The relative order of the other seats is fixed, with the button rotating. These opponents were never selected for a particular victim. The two risk contrasts are net profit and gain over R9. The C4 comparison is descriptive. E3 reports `master_prior` and `master_pool` on primary-table misses, including completed searches. The harness counts those labels separately and rejects other fallback labels. The first attempt stopped on this distinction. All 57 already complete rotations reproduced their traces and scores after separating those labels. The first attempt contributes no extra observations.

The [clock protocol](latency-plan.md) is isolated from the batch queue. `acceptance.py` implements statistical rules for the nineteen formal questions on already paired observations. It has no formal data loader. Tests on synthetic inputs exercise thresholds, directions, sampling requirements and the time reserve. Formal runs are ineligible until all development and engineering gates pass.
