extends SceneTree
## The frozen trainer must agree after a fresh 256-step disk round-trip.
const Trainer := preload("res://tools/master/v3/trainer.gd")
const Table := Trainer.Blueprint.Table

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := int(args[1])
	var name := args[0].path_join(str(i))
	var part := name + ".partial"
	var t := Trainer.new(146501+i,false,false,true)
	for step in 512:
		if step == 256:
			if Table.write(part,"checkpoint","train",t.snapshot()) != OK:
				quit(1)
				return
			t = Trainer.new(146501+i,false,false,true)
			if not t.restore(Table.read(part,"checkpoint","train").data):
				quit(1)
				return
		if not t.step():
			quit(1)
			return
	var ref := Table.read(name+".save","checkpoint","train")
	if t.snapshot() != ref.data.state or Table.write(part,Trainer.Blueprint.FORMAT,"4p-50bb",t.export_rows()) != OK:
		quit(1)
		return
	if FileAccess.get_sha256(part) != FileAccess.get_sha256(name+"-1.bin"):
		quit(1)
		return
	DirAccess.remove_absolute(part)
	print("PASS resume ",i)
	quit()
