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
