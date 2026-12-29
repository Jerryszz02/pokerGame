# Round 2 decision

R9 stays in place. The exposure rule reduced a specific error but failed the development gate. The [second registration](r2-plan.md) used different cards and seeds from round 1. Only comparisons inside the same batch share deals.

| Difference in BB/100 | Batch A | Batch B | Pooled 95% interval |
|---|---:|---:|---:|
| New reader over old reader on identical tables | +78.7 | +56.7 | +67.7 [−10.5, +145.9] |
| Table alone over prior | +47.7 | +2.8 | +25.2 [−52.2, +102.7] |
| Table with search over search | +37.8 | −71.7 | −17.0 [−101.3, +67.4] |
| Root only over search | +48.9 | −102.0 | −26.5 [−104.7, +51.7] |
| Reply only over search | −8.6 | +54.9 | +23.2 [−15.1, +61.4] |
| Full over R9 | −288.8 | −112.2 | −200.5 [−416.5, +15.5] |
| Full over C4 | −128.0 | −276.1 | −202.0 [−412.5, +8.4] |

Full profit was −102.6 BB/100. It earned −26.4 against original Medium, −395.3 against original Hard, −103.7 against B3 and +115.0 against E3. The weakest observed source changed across rounds. Two of three seeds gained in batch A and all three lost in B. With transferred averages, the external method at 16× gave −32.1 and −63.6 relative to search without a table. The fresh version did worse at 16× than 4× in both batches. Stop at 16×.

Coverage was 56.9% overall, 68.5% preflop and 35.4% postflop. The probability of an all-in on a direct natural choice fell to 0.36% against 0.12% without a table. On the same newly trained tables the new reader reduced expensive loss from 0.6432 to 0.6196 BB. Without the table loss was still lower at 0.6030. The median seed experienced a 2.84% increase over the off policy. Natural loss rose by 0.0144 BB. Preflop errors persisted in all seeds.

The external sampler reached medians of 18 to 19 visits per coarse preflop row but only 2.2 to 2.5 effective samples. On the river the corresponding counts were 249 to 252 visits and 2.3 to 2.8 effective samples. Test a different proposal distribution in training. Retain the R2 exposure estimator for that controlled experiment. The development winner, expansion and formal status are unchanged.

[CPU and traversal counts](r2-curves.json) · [Weight audit](r2-mass.json) · [All comparisons and 30,000 privacy checks](r2-screen.json) · [Action decomposition](r2-attribution.json) · [Frozen inventories](r2-artifacts.json) · [Clean-environment verification](r2-package-test.json)
