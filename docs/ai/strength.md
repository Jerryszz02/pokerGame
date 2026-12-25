# Offline strength evaluation

Run the engine and the Python 3.9+ standard library locally. The Python runner schedules at most two headless workers and checks the public chip ledger. All strategies, legal moves and settlements run in Godot through the [offline contract](strategy-contract.md). Nothing here changes a player difficulty, launches a game scene, opens a save or submits a result.

## Start with a development run

From the project root, after selecting a Godot 4.7.2 executable, use a fresh local directory outside the project. Keep it for replay.

```sh
export GODOT=godot
export HOME=$(mktemp -d)
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . -s tests/strength_test.gd
python3 tools/test_strength.py -v

python3 tools/strength.py --hero legacy_medium --control legacy_simple \
  --pool legacy_simple --seats 2,4,6 --stacks 10,50,100,200 \
  --seed 21 --groups 1 --workers 2 --out "$HOME/pilot"
python3 tools/strength.py --hero legacy_medium --control legacy_simple \
  --pool legacy_simple --seats 2,4,6 --stacks 10,50,100,200 \
  --seed 22 --groups 5 --workers 2 --estimate-from "$HOME/pilot" --out "$HOME/dev"
python3 tools/strength.py --out "$HOME/dev" --replay g0000000
python3 tools/strength.py --out "$HOME/dev" --resume
```

The first test prints `PASS strength settlement, deck integrity and public counts`. The Python tests include engine integration tests when GODOT is set. Check for script errors even when Godot returns zero. The CLI checks worker logs. The 5-group matrix plays 240 hands per arm against one pool and one style. It tests operation and cost. It cannot establish a ranking.

| Setting | Meaning |
|---|---|
| `--hero`, `--control` | The two focal players, tested separately against identical rosters. To include a direct comparison, set `--pool` to the control ID. The second arm then measures self-play. |
| `--pool` | Repeat for additional strata. A comma-separated list fills the other seats cyclically in clockwise order. Use at most N−1 entries for N seats. |
| Available players | `legacy_simple`, `legacy_medium`, `legacy_hard`, `legacy_hell`. Test fixtures `caller` checks/calls, `weak` folds even when checking is free, `pressure` frequently raises. |
| Candidate players | `medium`, `hard`, `hell`, `master` load only from `scripts/ai/<id>/strategy.gd` in the local tree. Missing files stop the run. Preserve their dependencies and tables in a separate test copy. Include the solver for Hell and Master, and copy Master’s complete shard set under `tests/fixtures/master/`. |
| Budgets | `--samples 64 --depth 4` are defaults for candidates. Repeat `--budget medium=200,1 --budget hard=32,4` to set individual limits. Legacy effort is fixed. `--time-ms -1` uses fixed work. A separate run with e.g. `--time-ms 600` measures cooperative deadlines and fallback. |
| Styles | `--hero-style Balanced` for both arms. `--styles Balanced,TightAggressive,LooseAggressive,CallingStation,Rock` crosses opponent styles with every roster. `random` uses seeded presets. `default` uses an empty profile except for legacy Hard's seeded presets. Simple always uses its empty profile. |
| Table | `--seats 2,3,4,5,6`, `--sb 5 --bb 10` in chips, `--stacks 10,50,100,200` in big blinds. The fixture sets the opening stacks directly before the engine deals so depths outside menu presets remain possible. |
| Sessions | `--mode reset` starts fresh each hand. `--mode match` continues until the focal player busts or wins. `--mode night` fixes the practice Night Cup rules, 4 seats, 1,000 chips, 10/20 blinds, three seeded legacy Hard opponents and at most ten hands. Omit table overrides in night mode. No rewards run. |

## Pairing and visibility

Engine seat zero determines match termination. Rotate the opening button so the focal player visits every deal position while the other players keep their order. Rotation zero starts on the button. The shuffle seed is shared across both arms and all rotations. Later in a match the same shuffle can allocate cards differently after eliminations. Seed style independently of deals and draw the hero's style independently of the roster. Sampling and final decisions use distinct streams keyed by group, hand, initial relative seat and that seat's turn ordinal. Legacy players retain their single decision stream. RNG states and seeds use decimal strings.

Every choice uses a new `AiDecision.decide_offline` snapshot. The worker only passes earlier public counts to `with_public_counts`. `--no-counts` disables their injection. VPIP counts one opportunity per seat with a preflop decision and one hit for any voluntary preflop payment. Call counts each priced decision. Fold-to-raise starts after a raise over the blind or an existing bet. Reraise requires that the player can legally increase it. A flop continuation opportunity belongs to the last preflop aggressor when checked to with betting open. Counts reset on each new table. The current hand remains in public history.

Every action goes through `PokerRound.apply_action()`. The engine handles side pots, refunds and `HandEvaluator.evaluate()` at showdown. The evaluator checks all 52 cards for duplicates, nonnegative stacks and chip conservation. A second ledger recomputes every seat's final chips from short blinds, payments, refunds and payouts. Invalid decisions, impossible ledgers, missing seats, script errors, or guards at 2,048 actions per hand or 10,000 hands per match invalidate the group. No losing or slow hand is trimmed.

## Reading a run

- `manifest.json` pins the source fingerprint, checkout revision (or archive), engine, platform, limits, arms, matrix, seeds and sample size. Keep the exact checkout. The fingerprint covers scripts including strategy data under scripts, Master shards under `tests/fixtures/master/`, worker, reporter, launcher and project settings. Retain an external record of any separately supplied data.
- `g0000000.json` and peers keep both arms with all rotations, stacks, focal cards, public actions, legal amounts, decision diagnostics, pots, payouts and refunds. Never pass these files to a policy. A reference such as `g0000000/arm0/r1/h1` means first arm, rotation one, first hand. Replay regenerates the whole group from seeds and compares everything except elapsed times. Timed results are device dependent.
- `state.json` tracks verified groups and wall time. Only manifest IDs count. Resume reuses verified outputs, archives corrupt or unverified groups under `failed-*` and replays missing work. A killed worker can require replaying its current shard. Run one launcher per output directory. On a failed group use the same manifest with `--resume`. Changing code requires a fresh run.
- `report.md` gives the verdict, intervals, direct-play lines, largest swings, first disputed choice, all-in calls, aggressive shoves, slow calls and fallback examples when present. `summary.json` includes denominators, bust hand histograms and fallback destinations. Latencies cover the focal decision including snapshot construction. Calls that exhaust the stack count as all-in calls even when encoded as ordinary calls. A zero denominator means no opportunity.

## Scoring and cost

For reset hands, a rotation group's score is 100 times total focal net chips divided by big blind and rotation count. For match and night runs use sole wins per 100 sessions and count ties separately. Keep all rotations of the entire match together. Compute the difference of the two arms for each independent group. Average within each table size × depth × roster × style cell, then average cells equally over the full Cartesian product. This gives equal weight to each table size. Raw per-hand rates in the detail table can differ.

Use 20,000 seeded percentile bootstrap replicates. Within each cell sample the original number of whole groups with replacement, sharing draws across arms. Report the weighted mean across strata and separate heads-up and multiplayer estimates. One group gives no interval. Tiny samples can have spuriously narrow intervals. `--family 4` uses 98.75% intervals for a family of four adjacent comparisons, otherwise use 95%.

For planning, estimate groups per cell as `ceil(z² × sum(cell difference variances) / (cell count × target half-width)²)`. Set the half-width with `--precision` (default 10). The tool uses a conservative 30-group minimum per cell for eligibility and planning. No variance estimate means no projection. Pilot process time divided by workers assumes ideal parallelism and excludes scheduling, bootstrap and I/O. The default eight-hour play allowance can be lowered with `--hours`. Each invocation has a fresh slice of at most eight hours. A timeout can interrupt a worker. Resume the same manifest to recover complete, verified groups. An incomplete run produces no ranking.

## Five-tier development matrices

Use an isolated archive with the candidate subdirectories, one solver version and the Master data. The development runner uses the Python standard library. Formal resampling additionally uses local NumPy 1.22 or later for scoring. The engine has no new dependency.

```sh
python3 tools/strength.py --matrix individual --hero hard --control medium \
  --budget hard=32,4 --budget medium=200,1 --groups 5 --seed 301 --workers 2 --out "$HOME/individual"
python3 tools/strength.py --matrix table --hero hard --control medium \
  --budget hard=32,4 --budget medium=200,1 --clock medium=300 --clock hard=600 \
  --groups 5 --seed 302 --out "$HOME/table"
python3 tools/strength_series.py new-run old-run --out "$HOME/version-delta.json"
```

- Individual uses 2, 4 and 6 seats at 50 and 100 BB with 10/20 blinds. Slots s0–s3 are legacy Medium Balanced, legacy Hard TightAggressive, legacy Hard LooseAggressive and the passive caller. Higher minus lower measures the focal seat's gain.
- Table keeps a legacy Medium test player in seat zero and replaces the other three seats simultaneously using default styles. Slots s0–s2 are Rock, Balanced and CallingStation. The reported contrast reverses the arms to measure the test player's loss of earnings. Raw arm zero still faces the higher tier. Use `--mode match` to score complete sessions. `--swap-table` also works with a custom single-player pool.
- Stress covers 3 and 5 seats, 10/200/1000 BB and legacy Simple, legacy Hard Rock, pressure and mixed seats. The deepest stack uses 10,000 chips at 5/10. Duel scores the higher tier directly against its neighbor. Keep these diagnostics separate.
- For a version comparison, use exactly the same command in two frozen copies with separate outputs. Use the candidate as hero and an unchanged independent control. The comparator checks matching job streams, budgets, control versions and, for fixed work, identical control traces. Repeat on a second development cohort.
- `--clock ID=MS` applies at every seat assigned that policy. The default for unspecified seats is fixed work. Timed runs require one worker and no simultaneous training. For fixed reset hands only, the worker can reuse a background decision from the identical rotation and public action prefix. `--no-reuse` disables this optimization. Every reused move is still applied through the rules engine. No decision is reused in timed play or across sessions.

## Independent scoring

Use one private ledger across all disclosures. Keep it outside development worktrees and away from tuning. Save all six full commit IDs (`heads` keys P, A, B, C, D, E), table digests (`tables`), pilot projections (`pilot`) and counts (`counts`) in a settings JSON. Both pilot and count maps use keys medium, hard, hell and master. Pilot entries hold individual and table groups per cell per batch from `strength_series.sample_size` using precision 10 and 5. Counts also include equal, match, stress and duel. Set every entry to at least 30. Pilot estimates are approximate. Verify the roster behavior and immutable source assembly before registration.

```sh
python3 tools/strength_round.py "$LEDGER" freeze --settings "$SETTINGS"
python3 tools/strength_round.py "$LEDGER" run --hours 8
# Repeat run on the same frozen archive until every shard has sealed.
python3 tools/strength_round.py "$LEDGER" reveal
```

Each round freezes two fresh streams, versions, counts, clocks, equal weights and stopping conditions. Only a complete set of sealed parts can be scored. A standalone `--split blind` job also suppresses reports. Never extend on interim scores. Identical fixed-work control arms can be reused after checking source, engine, inputs and verified trace digests. A failure requires recovery on the original inputs. Keep failed groups and audit them before accepting a run.

For disclosure r the per-endpoint one-sided error budget is 0.05 / (8 × r × (r+1)). The report uses at least 100,000 stratified paired draws and targets at least 500 draws in the lower tail. The unit is the entire rotation group within batch and cell. A variance-based Student t guard can only reduce the lower bound. A primary pass requires two positive batches, mean at least 20 and lower bound above 10 individually, mean at least 10 and lower bound above zero at the table. Check both heads-up and multiplayer and every leave-one-pool-out score for positivity. At least two test styles must be positive.

Review every flagged reverse interval on fresh independent deals. An unresolved reversal blocks approval. Require a positive Master–Hell result at 900 ms each. Match rows contain sessions, wins, summed elimination hands, eliminations and summed second-half BB change for each raw arm. Review table timings on at least 2,000 decisions per tier, P95 within budget, P99 within 110% and forced check/fold at most 0.5%. Timing counts the higher arm only to avoid duplicating adjacent tiers. The output stays pending until independent checks of legality, visibility, table integrity, legacy equivalence, session performance and all four comparisons succeed together. These measurements do not establish professional strength or enable any product setting.
