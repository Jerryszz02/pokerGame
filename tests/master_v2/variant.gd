extends "res://scripts/ai/master_v2/strategy.gd"
## One immutable development configuration per isolated worker process.
func _init() -> void:
	mode = OS.get_environment("POKER_STUDY_MODE")
	directory = OS.get_environment("POKER_STUDY_LIBRARY")
