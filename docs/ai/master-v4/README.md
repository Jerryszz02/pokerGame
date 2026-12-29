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
