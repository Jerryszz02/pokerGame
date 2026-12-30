extends SceneTree
## Explicit allow-list. The product, UI, opponent code and all tables stay out.
var pack := PCKPacker.new()
var dir := ""
var failed := false

func text_file(path: String, content: String) -> void:
	var tmp := dir.path_join(path.get_file())
	var f := FileAccess.open(tmp,FileAccess.WRITE)
	f.store_string(content)
	f.close()
	if pack.add_file("res://"+path,tmp)!=OK:
		failed = true

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0]
	if pack.pck_start(dir+"/Godot.pck")!=OK:
		quit(1)
		return
	var buffered := args.size()==2 and args[1]=="buffered"
	if buffered:
		var adapter := "res://tools/master/v5/buffered_index.gd"
		if pack.add_file(adapter,adapter)!=OK:
			failed = true
	for file in FileAccess.get_file_as_string(dir+"/sources").split("\n",false):
		var src := "res://"+file
		if buffered and file=="tools/master/v5/store.gd":
			src = dir+"/store.gd"
		if pack.add_file("res://"+file,src)!=OK:
			failed = true
	# PokerRound's unused setup and completed-record dependencies. A call to
	# either personality method fails the subprocess, even in release builds.
	text_file("scripts/ai/personalities.gd",'''class_name PersonalityProfiles
extends RefCounted
static func get_profile(_id) -> Dictionary:
	printerr("ERROR: personality lookup")
	return {}
static func random_profile() -> Dictionary:
	printerr("ERROR: random personality")
	return {}
''')
	text_file(".godot/global_script_class_cache.cfg",FileAccess.get_file_as_string(dir+"/classes"))
	text_file("project.godot",'config_version=5\n[application]\nconfig/name="M5Offline"\nrun/main_scene="res://runner.tscn"\n')
	text_file("runner.tscn",'[gd_scene format=3]\n[ext_resource type="Script" path="res://runner.gd" id="1"]\n[node name="M5" type="Node"]\nscript = ExtResource("1")\n')
	var entry := "play" if args.size()==2 and args[1]=="play" else "worker"
	text_file("runner.gd",'''extends Node
func _ready() -> void:
	var tree := get_tree()
	tree.set_script(load("res://tools/master/v5/%s.gd"))
	tree.call("_initialize")
'''%entry)
	if pack.flush()!=OK or failed:
		quit(1)
		return
	print("PASS M5 pack")
	quit()
