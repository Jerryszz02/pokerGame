extends SceneTree
## Build a private headless lab for an installed Godot release template.
## All strategies, rules and tables come from this checkout.
var pack := PCKPacker.new()
var lab_dir: String
var failed := false
var fixed_work_only := false

func put(path: String, source: String) -> void:
	if pack.add_file(path, source) != OK:
		printerr("Cannot pack ",path)
		failed = true

func put_evaluator(path: String) -> void:
	# The private pack alone enables pruning inside evaluate(). Keep source
	# files untouched. A changed evaluator entry point requires fresh review.
	var source := FileAccess.get_file_as_string(path)
	var signature := "static func evaluate(cards: Array) -> Dictionary:\n"
	if source.count(signature) != 1:
		failed = true
		return
	var filter := '\tif cards.size() in [6,7]:\n\t\tcards = preload("res://tools/master/lab/subset.gd").select(cards)\n'
	add_text(path,source.replace(signature,signature+filter))

func collect(path: String) -> void:
	for name in DirAccess.get_directories_at(path):
		if not name.begins_with("."):
			collect(path.path_join(name))
	for name in DirAccess.get_files_at(path):
		if name.get_extension() in ["gd","bin","json","csv","txt"]:
			var item := path.path_join(name)
			if fixed_work_only and item=="res://scripts/game/hand_evaluator.gd":
				put_evaluator(item)
			else:
				put(item,item)

func add_text(path: String, text: String) -> void:
	var name := lab_dir.path_join(path.get_file())
	var file := FileAccess.open(name,FileAccess.WRITE)
	file.store_string(text)
	file.close()
	put(path,name)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	fixed_work_only = args.size()==2 and args[1]=="--fixed-only"
	if (args.size()!=1 and not fixed_work_only) or not args[0].is_absolute_path():
		quit(1)
		return
	lab_dir = args[0].get_base_dir()
	if pack.pck_start(args[0]) != OK:
		quit(1)
		return
	for dir in ["scripts","assets/art/generated/collections","tests/solver","tests/strength","tests/master_v3","tests/fixtures/master","tests/fixtures/master_v2","tools/master/v3","tools/master/lab"]:
		collect("res://" + dir)
	put("res://.godot/global_script_class_cache.cfg","res://.godot/global_script_class_cache.cfg")
	add_text("res://project.godot",'config_version=5\n[application]\nconfig/name="M3Offline"\nrun/main_scene="res://runner.tscn"\n')
	add_text("res://runner.tscn",'[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://runner.gd" id="1"]\n[node name="Lab" type="Node"]\nscript = ExtResource("1")\n')
	if fixed_work_only:
		add_text("res://fixed-only.txt","development")
	add_text("res://runner.gd",'''extends Node

func _ready() -> void:
	var path := OS.get_environment("M3_ENTRY")
	if not (path.begins_with("tools/master/") or path.begins_with("tests/master_v3/")) or ".." in path or not path.ends_with(".gd"):
		get_tree().quit(1)
		return
	if FileAccess.file_exists("res://fixed-only.txt"):
		var args = OS.get_cmdline_user_args()
		if args.size() != 2 or not path in ["tools/master/v3/paired_trace.gd","tools/master/v3/measure.gd","tools/master/v3/compare.gd","tools/master/v3/validation.gd","tools/master/v3/sessions.gd","tools/master/v3/response_audit.gd","tools/master/v3/transitions.gd"]:
			get_tree().quit(1)
			return
		var job = JSON.parse_string(args[0])
		if not job is Dictionary or int(job.get("ms",-1)) >= 0:
			get_tree().quit(1)
			return
	var script = load("res://" + path)
	if not script or not script.can_instantiate():
		get_tree().quit(1)
		return
	get_tree().set_script(script)
	get_tree().call("_initialize")
''')
	if failed or pack.flush() != OK:
		quit(1)
		return
	print("PASS lab pack")
	quit()
