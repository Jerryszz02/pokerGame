# Round 3 decision

Retain R9 and stop algorithm development. The new proposal increased support, but the table reduced earnings on both batches. All three seeds lost relative to the search-only control on both sets of hands. This fails the [registered learning gate](r3-plan.md). These are development results on 96 complete four-seat rotations. A seed does not turn the same board into another independent observation.

| Difference in BB/100 | Batch A | Batch B | Pooled descriptive 95% interval |
|---|---:|---:|---:|
| New sampler over original sampler with equal CPU | −38.1 | +22.0 | −8.0 [−59.0, +42.9] |
| Table alone over prior | −166.1 | −99.1 | −132.6 [−222.3, −42.9] |
| Table with search over search | −133.5 | −65.0 | −99.2 [−195.3, −3.2] |
| Root only over search | −145.6 | −55.4 | −100.5 [−195.1, −5.9] |
| Owner reply only over search | −1.5 | +4.2 | +1.4 [−6.0, +8.8] |
| Full over R9 | +152.5 | −134.6 | +9.0 [−170.3, +188.3] |
| Full over C4 | +343.2 | +110.4 | +226.8 [+19.2, +434.4] |

Net profit was +188.5 BB/100, compared with +179.5 for R9 and +287.7 for the same search with the table disabled. The candidate earned +34.8 against original Medium, −96.1 against original Hard, +482.1 against B3 and +333.2 against E3. The positive pooled number does not establish a gain over R9. The same-seed sampling contrast changed sign between batches. Both the fresh and transferred external policies lost to the off control in both batches at 16×.

The new proposal raised median effective counts per coarse preflop key to 5.0–7.2, versus 2.4–2.9 for the original proposal on the same three seeds. River counts stayed low at 2.5–3.1. Learning weight reached 25% on 68.5% of natural decisions, including 83.9% preflop and 42.4% postflop. The selected action changed on 12.5%. Only 1.8% of river decisions reached that weight.

Median paired loss rose by 0.0218 BB on natural decisions and 0.0247 BB on expensive decisions, a 4.25% increase in the latter. All seeds had higher preflop loss. The direct-decision component for folding accounted for −0.0375 BB per expensive direct decision after centering on the disabled policy. The root-only contrast nearly reproduced the full loss. There is little evidence that changing only the owner's later replies would repair it. More support for the learned distribution was insufficient to improve the actions chosen at the root.

The fifteen schedules used 960.00–960.70 CPU seconds each and reached 9,423,264 terminal states. The two samplers visit different numbers of branches per traversal. No weights were clipped. The full screen records the auxiliary checkpoints and both initializations. Fifteen saved states reloaded in clean copies and twelve complete rotations matched, including every arm. The extra peer games have no promotion weight.

[CPU and traversals](r3-curves.json) · [Complete screen and 30,000 privacy checks](r3-screen.json) · [Weight audit](r3-mass.json) · [Action decomposition](r3-attribution.json) · [Frozen inventories](r3-artifacts.json) · [Clean-copy checks](r3-package-test.json) · [Peer study](r3-peers.json)
