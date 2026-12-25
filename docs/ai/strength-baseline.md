# Development example · legacy Hell against legacy Hard

**The sample does not distinguish the two policies.** Across 60 paired groups, the table-weighted difference was −168.21 BB/100 with a 95% interval of [−873.81, +527.07]. This run exercises the [offline evaluator](strength.md). It provides no held-out or professional calibration.

```sh
python3 tools/strength.py --hero legacy_hell --control legacy_hard \
  --pool legacy_hard --groups 5 --seats 2,4,6 --stacks 10,50,100,200 \
  --seed 106 --workers 2 --out "$HOME/legacy-dev"
python3 tools/strength.py --out "$HOME/legacy-dev" --replay g0000038
```

Godot 4.7.2 stable ed1daf0bf on macOS arm64, rules and legacy policies c8ab037 through the d413e65 offline interface. Both arms faced only Balanced legacy Hard at 5/10 blinds. The focal style was Balanced. Work was fixed, with no deadline. Each of 12 cells contained five independent deals rotated across all seats, for 240 hands per arm. The comparison used 20,000 paired stratified bootstrap draws.

| Reset hands | Groups | Hands per arm | Hell minus Hard, BB/100 | 95% interval |
|---|---:|---:|---:|---:|
| Heads-up | 20 | 40 | +176.25 | −1,636.00 to +1,921.00 |
| Four and six seats | 40 | 200 | −340.44 | −892.29 to +211.79 |
| Equal weight per table size | 60 | 240 | −168.21 | −873.81 to +527.07 |

Hard playing its own policy returned zero across the complete rotations. Hell won chips in 112/240 hands but lost 647.3 BB in aggregate. Weighting each hand equally would give −269.71 BB/100 because larger tables contribute more hands. The headline gives each table size the same weight.

| Observation | Hell | Hard |
|---|---:|---:|
| Voluntary preflop entry | 171/239 | 120/239 |
| Reraises | 94/156 | 28/178 |
| Preflop aggressive all-ins | 75/240 | 1/240 |
| All-in calls, all streets | 19/240 | 33/240 |
| Busts | 38/240 | 32/240 |
| Fallback decisions | 0/346 | 0/385 |

The first run took about 217 wall seconds with two workers and about 341 cumulative worker seconds. A 10 BB/100 half-width would require roughly 31,430 groups per cell under the pilot variance estimate, about 298 extra hours even with ideal two-way scheduling. A second run at ffeeccf took about 276 wall seconds (501 cumulative worker seconds, projecting 437 extra hours) and reproduced all 60 paired traces after removing elapsed times. With five groups per cell the variance estimate itself is unstable. Do not use this projection as a promise of precision or extend the run after seeing its outcome.

## Hands worth replaying

- `g0000038/r2/h1/action4` shows a raise to 85 versus a call after the same public prefix. The outcomes diverged by 224.5 BB.
- `g0000016/arm0/r0/h1` shows a 200 BB preflop shove with J♣8♣. Both policies lost the full stack on different lines.
- `g0000035/arm0/r0/h1` shows a flop call for the last 1,908 chips. The control folded before the flop.
- `g0000037/arm0/r3/h1` shows a three-way all-in with pocket eights for a net +401 BB.

These examples identify decisions for review. A realized payout alone cannot establish an action's expected value.
