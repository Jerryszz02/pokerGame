extends SceneTree
## Rebuild exported weights at the logged traversal counts. Wall time is
## a training comparison, never the reproducibility key.
const Trainer := preload("res://tools/master/v3/trainer.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[1] if args.size()>1 else "res://docs/ai/master-v3/studies.json"
	var studies: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var curves: Dictionary = studies.get("learn/curves",studies)
	var dest := args[0]
	var current: Trainer
	var n := 0
	for r in curves.holdem:
		if r.level==1:
			current = Trainer.new(r.seed,r.external,false,r.get("centered",false))
		while current.iterations<int(r.iterations):
			if not current.step():
				quit(1)
				return
		var name := "%s-%d-%d.bin" % ["external" if r.external else "path",r.seed,r.level]
		var out := dest.path_join(name)
		if Trainer.Blueprint.Table.write(out,Trainer.Blueprint.FORMAT,"4p-50bb",current.export_rows())!=OK:
			quit(1)
			return
		if FileAccess.get_sha256(out)!=r.sha256 or current.terminals!=r.terminals:
			printerr("Mismatch ",name)
			quit(1)
			return
		n += 1
	print("PASS rebuilt ",n," table digests")
	quit(int(n!=18))
