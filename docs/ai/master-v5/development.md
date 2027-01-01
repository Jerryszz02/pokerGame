# M5 development decision

**Keep R9. No M5 release candidate.** The three independent runs finished
their deal budgets. None had an eligible common checkpoint. The matches
below diagnose the final aligned prefix only. Independent confirmation
is conditional on qualification and remains unused. The 19 formal tests
remain sealed. There is no change to a product difficulty.

## What the training budget bought

Each row used 200,000 natural deals and 20 increments of 10,000 supplemental
deals **per seat-count and stack-depth partition**. Each seed has 31,460
ordered commits. A branch or repeated visit on one deal cannot increase
the deal count. A was designated before scoring.

| Seed | Roots | Roots with a decision | Qualifying cores at 2M | At 4M | Positive reach shortfall to 64 | Core rows short of 64 | Rows failing either ESS | Rows above 10% peak |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A | 4,000,000 | 3,783,749 | 1,795 | 2,076 | 591,914 | 12,466 | 14,407 | 13,682 |
| B | 4,000,000 | 3,788,680 | 1,812 | 2,081 | 595,326 | 12,598 | 14,447 | 13,651 |
| C | 4,000,000 | 3,788,261 | 1,806 | 2,060 | 596,637 | 12,543 | 14,441 | 13,720 |

Failure reasons overlap. Every seed reached 100 deals in each of the
6,760 starting cells after supplementation. All 16,900 core decisions
remain in each denominator. At A's final prefix, 5 had never been visited
and 726 had no positive joint support. Another 2,358 met the count and
failed quality. Only 11,375 and 11,414 cores passed the respective last
two stability windows. Thousands of underfilled cells showed no progress
in the last five increments. There is no finite defensible completion
estimate at this rate. Additional unapproved training would also change
the budget. This result does not determine the algorithm's strength ceiling.

| Players and BB | Cores | Qualified A | B | C | A preflop coverage | A high-cost coverage |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 × 50 | 338 | 187 | 188 | 194 | 83.81% | 14.50% |
| 2 × 100 | 338 | 190 | 192 | 194 | 81.86% | 16.50% |
| 3 × 50 | 845 | 232 | 203 | 232 | 60.15% | 21.65% |
| 3 × 100 | 845 | 230 | 251 | 229 | 58.37% | 22.33% |
| 4 × 50 | 1,521 | 225 | 239 | 221 | 37.87% | 12.82% |
| 4 × 100 | 1,521 | 230 | 232 | 230 | 41.14% | 13.50% |
| 5 × 50 | 2,366 | 203 | 197 | 197 | 30.11% | 7.85% |
| 5 × 100 | 2,366 | 220 | 213 | 204 | 28.73% | 8.13% |
| 6 × 50 | 3,380 | 177 | 180 | 181 | 22.60% | 5.94% |
| 6 × 100 | 3,380 | 182 | 186 | 178 | 23.45% | 5.54% |

The six training reports contain the 20 worst rows per partition, both
ESS and concentration quantiles, stability, checksums and time intervals
where positive growth was observed. The local audit journals retain the
per-row data and full failures. The elapsed training spans were 7.92,
6.11 and 6.17 hours, including the index migration during A. A, B and C
visited respectively 965,878,833, 972,434,699 and 969,922,095 terminal
branches. Those visits carry no independent sample credit.

## Development evidence

All figures in the next two tables are BB/100. Groups share deals and
rotate all seats. Seed replicas are averaged inside a group. Intervals
are descriptive two-sided 95% normal intervals from within-cell paired
variances. They do not establish a corrected formal finding. See
[screen.json](screen.json) for batches, per-seed estimates, the four
sources, omissions, tables, fixed-seat breakdowns and fingerprints.

| Fixed-work contrast | Batch 1 | Batch 2 | Pooled | Interval | Four players, 50 BB |
| --- | ---: | ---: | ---: | --- | ---: |
| Learned table minus uniform (T−U) | 220.30 | 188.43 | 204.37 | 162.97 to 245.76 | 142.24 |
| Full minus uniform search (F−S) | 63.34 | 11.35 | 37.35 | −13.45 to 88.14 | −5.67 |
| Full minus table (F−T) | 250.97 | 278.52 | 264.75 | 220.05 to 309.44 | 152.09 |
| Full minus R9 | −314.75 | −384.70 | −349.72 | −407.54 to −291.91 | −238.74 |
| Full minus M4 without a table | −322.91 | −329.98 | −326.44 | −382.69 to −270.19 | −195.66 |
| Full minus early table search | 11.93 | 39.47 | 25.70 | −13.06 to 64.46 | 26.10 |

The 960 debugging groups are separate from 4,800 measured groups,
19,200 hands per arm. F earned −139.97. The standalone table improved
on uniform, and search improved on that table. The learning contribution
inside search failed the four-player threshold. The interval for longer
training includes zero. No best seed or checkpoint was selected by score.

| Qualification format | Groups | Hands per arm | F minus R9 | F minus C4 |
| --- | ---: | ---: | ---: | ---: |
| Single seat, A | 2,400 | 9,600 | −301.25 | −194.76 |
| Three matching seats, A | 720 | 2,880 | −178.03 | −99.67 |
| Equal 900 ms, three seeds | 2,400 | 9,600 | −294.90 | −234.35 |

A lost against all four single-seat sources, averaging −100.09. In the
six table cells it improved the fixed-seat differential in one against
R9 and two against C4. At 900 ms, four-player F−S changed direction
between batches. The development clocks are ceilings. F and S shared
the same work cap of eight selection and eight check worlds. They can
enumerate 990 holdings for eligible heads-up river calls. The batch
doubling implementation supports larger caps, which these comparisons
did not test. These numbers cannot establish performance at higher work.

At matched work the effect of keeping the root policy was +55.49
[20.85, 90.12]. Keeping range inference gave −43.82 [−96.22, 8.58],
keeping the actor continuation −4.21 [−25.34, 16.93], and keeping the
original opponent replies −20.86 [−51.04, 9.31]. See
[changes-400000.json](changes-400000.json) for the paired probabilities,
action changes and completed searches. The two-action local subgame
samples joint hands and cycles the updating player. At equal time it
lost 123.56 to F, or 142.87 using another seed at the boundary. Neither
change qualifies. Multiplayer local search has no safe-improvement claim.

## Coverage, timing and adversaries

A separate B-policy bank includes 30,000 natural decisions, one per
independent deal, weighted by the number of eligible actions. The raw
street counts were 27,673, 1,841, 396 and 90. Disclosed passive prefixes
supply extra street checks without increasing natural counts. Across the
43,332 unique decisions the precomputed R9/C4 high-cost union contains
21,005 points including 13,671 natural points. [Support](support-400000.json)
counts only qualified lookups and reports rejected weak hits, misses and
natural drift. No seed-partition pair passed. Average A coverage by street
was 46.81%, 21.52%, 17.21% and 17.37%. High-cost coverage averaged 12.88%.
Natural river results are particularly uncertain.

The four equal-work proposal pilots each yielded zero eligible exported
rows. Their table decisions equal U at all points, so U also gives their
natural loss wherever the three independent price references finish.
These probes compare sampling diagnostics and cannot identify the best
mature training distribution. See [sampling.json](sampling.json) and
[pilot-quality.json](pilot-quality.json).

The [prediction study](forecast-400000-all.json) used 10,000 held-out
development responses from B, with hand classes and folded seats reported
separately. The [timing audit](latency-400000.json) used 2,000 calls per
cell per clock, 40,000 total. Worst cell P95 was 41.90 ms and P99 was
44.43 ms. Six 900 ms decisions retained the initial result. There were no
forced actions or elapsed deadline violations. The 10,000 independent
[hidden substitutions](hidden-400000.json) changed no decisions.

The [counterplay audit](counterplay.json) selected nine of 27 fitted
challengers on their own net chips and crossed them against all three
targets for 540 groups. Ten original style opponents added 2,000 groups.
The worst means were −182.54 for A, −105.46 for C4 and +17.93 for R9.
This fails the floor independently of any individual veto. The one-sided
Bonferroni family contains 38 comparisons. Both the normal approximation
and a conservative Student sensitivity are reported. For Rock on original hard,
the upper bound versus R9 moves from −1.05 to +7.76. This particular
risk remains unresolved under the sensitivity check.

## Independent decision pricing

A point has three frozen responses, the B snapshot, original hard and
C4. Each response uses 96 independent worlds for selection and a separate
96 for pricing. All legal root alternatives see the same worlds within
each half. Scores retain negative realized losses. Overall rates require
the complete frozen denominator and a positive, distinguishable reference
loss. Outside that denominator the F arms added 6,702, 6,767 and 6,738
risky actions respectively, a union of 11,166 points.

The first attempt stopped at six players and 50 BB, extra turn point 296.
On the 64th pricing world C4 returned its stock check/fold before any
complete checkpoint. An isolated replay found one such return in 7,147
continuation decisions. The corrected harness records this exact legal
no-result case and checks it through the normal rules. It neither redraws
the world nor changes C4. Invalid decisions still stop the run. The
replacement result for the failed point matched the isolated replay
byte for byte. All 335 originally successful shards were recomputed with
identical observations after removing only the new logging fields.

The order interleaves independent fixed hash permutations of the costly
list, the additional F list, natural decisions and all decisions. A point
is counted once even if multiple permutations reach it. Faster points
would overrepresent simpler decisions. Partial aggregate estimates
therefore use complete shuffled prefixes at equal depth across all ten
cells separately for each list. The all-decision permutation estimates
cost. The raw results retain every completed reference, including prices
outside these prefixes. A partially priced bank never qualifies.
