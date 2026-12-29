# Round 1 decision

Retain R9. The learned table changed play and failed to improve it consistently. The [registered comparison](r1-plan.md) used only four-seat 50 BB development hands. The three trained seeds shared each rotation. The 95% intervals are descriptive and include every large outcome.

| Difference in BB/100 | Batch A | Batch B | Pooled 95% interval |
|---|---:|---:|---:|
| Table alone over prior | −81.8 | +0.4 | −40.7 [−133.9, +52.5] |
| Table with search over search | −152.6 | +58.0 | −47.3 [−149.1, +54.5] |
| Root only over search | −155.6 | +57.5 | −49.1 [−150.8, +52.7] |
| Owner reply only over search | +1.6 | +17.5 | +9.6 [−7.0, +26.2] |
| Full over R9 | −225.5 | −42.1 | −133.8 [−379.4, +111.9] |
| Full over C4 | −27.4 | −199.2 | −113.3 [−318.4, +91.7] |

The full candidate earned −58.4 BB/100. Its net by source was +29.1 against original Medium, +248.9 against original Hard, −88.2 against B3 and −423.3 against E3. Opponent-specific uncertainty is wide. No seed gained in batch A. The 16× checkpoint failed to consistently beat 4×, so no 64× run was authorized by the protocol.

Learning weight reached 25% on 56.9% of natural observations, 70.1% before the flop and 31.2% after it. Realized actions changed on 15.3%. Median loss increased by 0.0283 BB on natural decisions and by 0.0328 BB (6.0%) at expensive points. The three-seed decline was largest before the flop. The [action decomposition](r1-attribution.json) points to exposure on direct choices. The [weight audit](r1-mass.json) shows substantial concentration. Test a general exposure-dependent confidence rule next. Do not optimize a named opponent or remove large pots.

[Training curves](r1-curves.json) · [Complete screen, 30,000 privacy checks and risk audit](r1-screen.json) · [Frozen inventory](r1-artifacts.json) · [Clean-copy replay and resume verification](r1-package-test.json). The 12 schedules used 960.00 to 960.95 CPU seconds each and reached 7,363,717 terminal states. All 12 copied training states reopened. Twelve complete rotations reproduced the original non-clock records. The learning gate blocks table expansion, optional model and search promotion, and formal evaluation.
