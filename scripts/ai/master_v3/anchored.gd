extends "res://scripts/ai/master_v3/strategy.gd"
## Retain the archival preflop opener. Apply the C4 public likelihood
## prior to postflop and expensive preflop comparisons.
func _init() -> void:
	anchor = true
