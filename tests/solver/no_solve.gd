extends "res://scripts/ai/hell/strategy.gd"
## Offline ablation. Preserve the same table, seats, limits and rollout model.
func use_solver() -> bool:
	return false
