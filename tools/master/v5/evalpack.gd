extends "res://tools/master/lab/pack.gd"
## Separate development match harness. No opponent modules in the trainer.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	lab_dir = args[0]
	if pack.pck_start(lab_dir+"/Godot.pck")!=OK:
		quit(1)
		return
	for path in ["scripts","assets/art/generated/collections","tests/solver","tests/strength",
			"tests/fixtures/master","tests/fixtures/master_v2","tools/master/v3","tools/master/v5"]:
		collect("res://"+path)
	for name in ["strategy.gd","search.gd","blueprint.gd"]:
		put("res://scripts/ai/master_v4/"+name,lab_dir+"/"+name)
	put("res://.godot/global_script_class_cache.cfg","res://.godot/global_script_class_cache.cfg")
	add_text("res://project.godot",'config_version=5\n[application]\nconfig/name="M5Matches"\nrun/main_scene="res://runner.tscn"\n')
	add_text("res://runner.tscn",'[gd_scene format=3]\n[ext_resource type="Script" path="res://runner.gd" id="1"]\n[node name="Match" type="Node"]\nscript = ExtResource("1")\n')
	add_text("res://runner.gd",'''extends Node
func _ready() -> void:
	var entry := OS.get_environment("M5_ENTRY")
	if entry not in ["match","points","risk","challenge","forecast","events"]:
		get_tree().quit(1)
		return
	var tree := get_tree()
	tree.set_script(load("res://tools/master/v5/"+entry+".gd"))
	tree.call("_initialize")
''')
	if failed or pack.flush()!=OK:
		quit(1)
		return
	print("PASS match pack")
	quit()
