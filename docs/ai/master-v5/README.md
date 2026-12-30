# M5 offline research

The v1.1 plan has SHA-256 `74809d2b4b7c137582c3bbfbea655e44c09c40405a8fa8c2e5da6fd535ea0342`.
Work started at 2026-12-30 09:28:03 UTC. Training stops by 2027-01-04
21:28:03 UTC. Delivery ends by 2027-01-06 09:28:03 UTC. No production
registration, blind-test inputs, promotion, release or merge are authorized.

The reference profile is fixed throughout a batch. At a decision, write
c for natural chance mass divided by its proposal (including position),
o for own realization, b for other players' target reach, and q for the
sampled action prefix, excluding any enumerated action. The regret update
is c b / q times the difference between each continuation and their
current-policy expectation. The average numerator uses c o / q times
the pre-update policy. This integrates over chance and *counts* opponent
histories, without weighting them by opponent play. Each sampled suffix
uses the target/proposal ratio once. A sampled own action uses an inverse
proposal in its action-value estimator. The external sampler visits every
own action. The two samplers never pool their estimates.

The first phase rotates the relative learning position every deal and the
button every orbit. The supplemental mixture randomizes position on its
natural component. Conditional on a class, each compatible hole pair has
equal mass. The posterior over proposal routes updates after each observed
prefix action. Deviating routes revert to unrestricted exploration.
Zero counterfactual reach cannot satisfy the joint positive-support gate.

Preflight uses `tests/master_v5/math.gd` and `tests/master_v5/rules.gd`.
The historical replay uses Python 3.12 and the archived development review
evidence at `$M5_DATA/old/M3-10c59fb/evidence/final-review-{single,table,equal}`.
Place the verified release template and confirm-stock pack as Godot and
Godot.pck in old. Run `python3 tools/master/v5/replay.py`. The harness
checks the original schedule and evidence fingerprints before comparing
decision counts, public actions, chips and fallbacks for each control.

## Isolated workers

Using Python 3.12, set M5_DATA to a private local folder (default
`../m5-run`) outside the checkout. Run an editor import first, then
`python3 tools/master/v5/build.py` with the verified 4.7.2 universal
release template installed as `$M5_DATA/old/Godot`. The generated pack
contains only the allow-listed dependencies and an error stub for the
unused player personality methods. Use `python3 tools/master/v5/test_controller.py`
to inject faults into disposable runs. The 320-deal cross-runtime check
compares the full index and cumulative ledger, including a digest of each
average after each ordered write. The script also rejects mismatched packs.

Run `python3 tools/master/v5/bench.py` for the shared-model measurements.
Trial zero warms up. A single advisory lock covers the queue and the
pre-existing M4 lock location. Only existing workers may merge, and only
when every reader has returned. The timing columns are in seconds, bytes
and committed root deals per second. Machine and worker timings are
excluded from version hashes.

For each seed, a numbered .bin file contains ordered, losslessly compressed
per-root deltas. A .commit file records the checksum, previous version,
proposal, cursors, deal counts, ESS increments and ledger digest. Every
batch is a restart point. The disk hash table is a disposable cache with
full key comparison. On restart the controller reconstructs it solely from
consecutive sealed batches, checking every packet and cumulative digest.
An incomplete batch is retried under the same deal IDs. Never delete a
committed packet to work around a checksum failure.

The training-only turn improvement count matched 23,000 labels from
HandEvaluator. The frozen feature test runs 10,000 private-card, metadata
and undealt deck substitutions and 525 memoized versus stock settlement
branches. Search and playable table substitutions are separate checks.

## Coverage and recovery

The 51,200-root independent pilot records each observed fine key and an
example canonical deal with its public prefix. The frozen frequency sets
cover at least 90% of observed queries per table and street, plus costly
prefixes. See pilot.json for counts and checksums. This is a training
inventory. The separate development scoring bank locks its high-cost
denominator using both reference players before any candidate acts.

`python3 tools/master/v5/pilot.py --width 16 census supplements` runs the
pilot and equal-work sampler studies. Each 13,520-root study uses two
blocks of 169 times the number of seats per partition. The balanced design
uses one deal per stratum per block. A shuffled deck fills every remaining
seat. Supplementary routes are sampled only on block two. These small
samples cannot certify any individual cell.

`python3 tools/master/v5/test_freeze.py` independently restores both
mirror tips, resumes a corrected proposal and checks playable hashes.
The two tips refer to separate committed prefixes of the copied journal.
The export reads rows only to the requested cutoff. It then replays the
ordered root contributions of repeat children to form compatible parents,
combining each root before accumulating squared weights. Parents with
unstable consecutive windows, a single child or contradictory well-supported
children are withheld. Playable tables carry just normalized probabilities
and a stricter support flag. Neither raw journals nor audit samples enter
the play folder. The clock, hidden substitutions and strength checks are
separate from the numerical and recovery checks.

The 20-minute external sampling trials measured 260.63 and 279.70
committed roots/s at 12 and 16 processes. Both retained more than 97% of
their initial throughput. The 2,450 common batches agreed. The 95% rule
selects 16 while resource pressure permits. A model doubling several
times can alter both speed and the cost of recovery. Recheck throughput
on the growing ledger. Keep fixed-work clockless runs separate from
single-process timed matches.

### Index I/O measurement and resume

The first 1,570 batches of A used ordinary random writes to an 8 GiB
index. The initial milestone is 20,000 natural roots per cell. The
direct index was spending more than half the batch time in the merge on
this larger table. To limit random writes, a second packaging option
replaces only the 16-byte file accessor. Compare the generated store
with the original using build.adapted_store. The backend has its own
manifest. The logical model and all action and learning code stay fixed.

The buffered accessor keeps an append-only tail of slot addresses and
16-byte contents produced by Godot. The sole writer makes new slots
visible after the reader barrier. Each worker consumes the same tail.
After about four million writes, the controller copies the exact opaque
bytes at the specified offsets in order, then rotates the cache epoch.
The base index, tail and append-only rows are all disposable. The journal
is authoritative. Replay from scratch validates each ordered cumulative
digest before permitting further training.

Build with `python3 tools/master/v5/build.py --buffered` after building the
ordinary training package. Set `M5_IO=buffered` on the training command.
Do not rebuild a running package. An older direct snapshot can be used
to validate the new backend with `test_index.py` and `retune.py` before
resuming. The check against the 200,000-root snapshot compared the full
index and all cumulative rows, then repeated the same ten extra batches
with one direct, one buffered and sixteen buffered workers. See
index-validation.json and buffered-throughput.json. These extra probes
are excluded from the training journal. Only the 16-process configuration
passed the sustained speed gate in the larger-table comparison.

For a normal restart from the trusted journal use the same data directory
and run `M5_IO=buffered python3 tools/master/v5/train.py --width 16 --batch 128`.
The original wall-clock cutoff still applies. A damaged primary journal
requires restoring a separately verified mirror with durability.restore
to a **new** destination. Preserve the suspect files. The two mirror tips
are current.json and previous.json. Checksums are verified before a new
training root can count. A playable export cannot resume learning.
