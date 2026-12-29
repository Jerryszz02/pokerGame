# M4 offline research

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
