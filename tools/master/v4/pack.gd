extends "res://tools/master/lab/pack.gd"
## Same installed template, rules and original evaluator. No UI entry.
func collect(path: String) -> void:
	if path == "res://scripts":
		super.collect("res://tools/master/v4")
		super.collect("res://tests/master_v4")
	super.collect(path)

func add_text(path: String, text: String) -> void:
	if path == "res://runner.gd":
		text = text.replace('path.begins_with("tests/master_v3/")', 'path.begins_with("tests/master_v3/") or path.begins_with("tests/master_v4/")')
	super.add_text(path,text)
