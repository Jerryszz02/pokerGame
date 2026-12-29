# Three-round development decision

**Retain R9 at `bdede2c`.** All three research versions failed the four-seat learning gate. The development champion stays on R9. The formal pointer remains empty. No holdout opponent, formal deal, reveal or formal round was used. The project has no new live difficulty.

## What changed and what it earned

Each row uses different independent four-seat, 50 BB development hands. Compare variants within a row. Every comparison replaces the same seat on the same cards, averages three training seeds within a full rotation, and gives the four seen sources equal weight. The two batches each contain 12 rotations per source. Numbers are BB/100 including all large pots. Intervals are descriptive 95% intervals from the paired groups. The quick screen can eliminate a version, never establish a champion.

| Research snapshot | Net profit | Difference from R9 | Difference from C4 | Table gain with search, batches A / B | Pooled table gain and interval |
|---|---:|---:|---:|---:|---:|
| [1. Menu-compatible averages and own-seat replies](r1-results.md) | −58.4 | −133.8 | −113.3 | −152.6 / +58.0 | −47.3 [−149.1, +54.5] |
| [2. Less trust in sparsely sampled large bets](r2-results.md) | −102.6 | −200.5 | −202.0 | +37.8 / −71.7 | −17.0 [−101.3, +67.4] |
| [3. Alternative opponent-history sampling](r3-results.md) | +188.5 | +9.0 | +226.8 | −133.5 / −65.0 | −99.2 [−195.3, −3.2] |

R3 gained 152.5 over R9 in A and lost 134.6 in B. Its pooled difference was +9.0 [−170.3, +188.3]. Search with the learned table disabled earned +287.7 on those same hands. Selecting that arm would discard the requested MCCFR contribution. The three screens give no basis for replacing R9. The best observed profit across different deals is unsuitable for choosing a winner.

| Four-seat diagnostic | R1 | R2 | R3 |
|---|---:|---:|---:|
| Seeds gaining with search in batch A, at least two required | 0/3 | 2/3 | 0/3 |
| Decisions with at least 25% learning weight | 56.9% | 56.9% | 68.5% |
| Initial distribution changed | 99.94% | 99.99% | 99.92% |
| Final conditional distribution changed | 64.24% | 62.41% | 61.61% |
| Realized move changed | 15.28% | 11.68% | 12.49% |
| Median natural loss change in BB, at most zero | +0.0283 | +0.0144 | +0.0218 |
| Median expensive loss change, at most −10% | +6.00% | +2.84% | +4.25% |
| Worst observed source | E3 | Original Hard | Original Hard |
| Net against that source | −423.3 | −395.3 | −96.1 |
| R9 minimum across the four sources | −356.2 | −204.4 | −11.8 |
| C4 minimum across the four sources | +1.2 | −81.5 | −124.7 |

The loss gates use the median of the three paired seed changes. Each round used 3,000 natural decisions and 1,000 expensive ones. The natural bank contributed 883, 963 and 913 expensive points respectively. Extra hands supplied the balance. The reference used three response assumptions, 96 draws to choose the action and 96 independent draws to price it per assumption. A new high-risk move on an otherwise ordinary hand was recorded and priced too. The three rounds recorded 1,291, 1,754 and 1,654 such choices across diagnostic arms. The [review](review.json) also reports the arithmetic mean across seeds for comparison with R9, M2 and C4. All three had greater natural and expensive decision loss than R9.

### Where the damage appeared

The loss from using the table at the initial decision was much larger than the measured effect of using it for the owner's later replies. In R2, on identical tables the exposure rule improved the point estimate over the original reader in both batches. Its interval still included zero. In R3, the sampling change raised preflop effective counts, yet the table worsened all three seeds' preflop loss. The preflop deficit remained even with lower all-in mass. One possible future investigation is to measure whether similar-looking states merged under the same coarse key have opposing action preferences after conditioning on prior raise sizes and position. This hypothesis is untested. Work stopped after the third algorithm.

### Separate peer checks

The [peer design](peer-plan.md) used six lineups per generation and two independent sets of 30 rotations per lineup. The minimum net profit and lowest paired difference from R9 were −101.2 / −181.2 in [R1](r1-peers.json), −61.8 / −400.8 in [R2](r2-peers.json), and +21.9 / −41.5 in [R3](r3-peers.json). No adjusted upper bound ruled out zero in the negative direction. The wide intervals leave vulnerability unresolved. These 1,080 rotations have zero promotion weight. They do not exercise a freshly trained, victim-specific best response or establish resistance to exploitation.

## Applicable checks and cost

| Measure | R1 | R2 | R3 |
|---|---:|---:|---:|
| CPU schedules at 60, 240 and 960 seconds | 12 | 12 | 15 |
| Effective training CPU seconds | 11,521.92 | 11,521.67 | 14,402.40 |
| Wall minutes for training including checkpoints | 16.9 | 17.0 | 33.1 |
| Sampled peak aggregate training RSS in MiB | 8,662 | 8,071 | 8,167 |
| Terminal states | 7,363,717 | 6,388,531 | 9,423,264 |
| P95 / P99 at 1,200 ms | 88.7 / 119.5 | 85.8 / 120.5 | 86.0 / 118.3 |
| P95 / P99 at 900 ms | 88.3 / 118.3 | 85.3 / 120.8 | 86.1 / 118.7 |
| Clock records | [R1](r1-latency.json) | [R2](r2-latency.json) | [R3](r3-latency.json) |

* Stage 0 reproduced the 860 rotations and 8,720 records. The original R9 passed 10,000 hidden-state substitutions. The three primary policies per generation passed an additional 90,000 substitutions in total.
* Stage 1 passed both exact games, average-strategy and regret comparisons, convergence checks and zero-error settlement cases. The three-step opponent path mixture probability differed from its explicit product formula by less than 4 × 10⁻¹⁸.
* Stage 2 completed all 39 training schedules and the four primary ablations on independent development batches. All research branches were archived. The R3 old-proposal replay matched all 288 repeated seed and rotation comparisons. All 39 final checkpoints reopened. [Resuming nine previous saves](restored.json) replayed 1,433 traversals and reproduced every solver state and average export exactly.
* The isolated reliability audit reproduced 9,000 fixed decisions before timing. Across 18,000 complete timed calls, the maximum was 212.188 ms with zero late, forced or illegal moves. The exposure test checks legal menus at two to six seats and 10, 50, 100, 200 and 1,000 BB. It is a rules and probability test only.
* The last measured development shard finished 2.96 wall hours after the start. The [cost inventory](review.json) separates training and completed shard jobs. Shared pages can inflate aggregate RSS and sampling can miss brief peaks. The total run clock includes setup, failed attempts, waiting and delivery as well.

## Unopened gates

Stage 2 blocked expansion to the ten seat and stack profiles, opponent-model promotion, targeted challenger training, deeper-search selection and the full stage 6 confirmation. There was no eligible candidate to freeze for formal play. Neither the equal-clock match series nor the whole-table and full-match studies ran. The observed response times cannot predict their results.

All 19 formal outcomes remain **unmeasured**. The [statistical code](../../../tools/master/v4/acceptance.py) and synthetic tests preserve their original thresholds. The next formal index stays at 2, with a per-endpoint one-sided error budget of 0.05 / 114 and 1,140,000 stratified bootstrap draws. A formal run would also require direction, challenge, coverage, privacy and reliability checks.

| Outcomes | Not measured |
|---|---|
| 1–3 | Single-seat and whole-table gains over C4, single-seat gain over M2 |
| 4–6 | C4 comparisons on unseen sources, equal clocks and heads-up play |
| 7–8 | Free and night tournament win-rate differences |
| 9–11 | R9 single-seat, whole-table and multiplayer comparisons |
| 12–13 | R9 equal-clock and unseen-source comparisons |
| 14 | Increment from MCCFR with the search held fixed |
| 15–18 | Each of A, B, C and D earning positive net profit |
| 19 | Direct heads-up result against R9 |

No development winner exists for a complete variance and cost pilot. Formal sample counts and hours including the 20% reserve therefore remain unknown. No part of the separate 720-hour allowance was used. [Local replay and recovery instructions](README.md#replaying-the-registered-work) cover the three frozen research snapshots.
