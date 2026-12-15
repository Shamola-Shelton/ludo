extends SceneTree

## Writes every merged mesh of the game to assets/models/baked/, so a match opens without
## building them. Run it after changing a model, the shop's colours or the board builder:
##   godot --path client -s res://tools/bake_meshes.gd     (not --headless: it needs real meshes)

const OUT := "res://assets/models/baked"


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	# Loaded here and not by name: a script started with -s is compiled before the autoloads exist.
	var merger: GDScript = load("res://scripts/board/MeshMerger.gd")
	var cosmetics: GDScript = load("res://scripts/meta/Cosmetics.gd")
	var thief_model: GDScript = load("res://scripts/board/ThiefModel.gd")
	var dice_3d: GDScript = load("res://scripts/board/Dice3D.gd")
	var builder: GDScript = load("res://scripts/board/Board3DBuilder.gd")
	var library: GDScript = load("res://scripts/board/ModelLibrary.gd")
	DirAccess.make_dir_recursive_absolute(OUT)
	for f in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + "/" + f)
	merger.bake_dir = OUT
	var hats: Array = cosmetics.list("outfit").slice(1)
	for crew in cosmetics.CREW_COLORS:
		thief_model.create(crew).free()
		for hat in hats:
			cosmetics.make_hat(String(hat["id"]), crew).free()
	for skin in cosmetics.list("dice"):
		var die: Node3D = dice_3d.new()
		die.set_skin(String(skin["id"]))
		die.free()
	merger.baked("hero_set", load("res://scripts/ui/MenuHero3D.gd").make_scenery)
	for prop in builder.PROPS:
		library.instantiate_merged(prop).free()
	var engine := RulesEngine.create_default(1)
	for theme in cosmetics.list("theme"):
		for size in [2, 4]:
			var seats: Array[int] = []
			for s in engine.ruleset["room_configs"][str(size)]["active_seats"]:
				seats.append(int(s))
			var board: Node3D = builder.new()
			board.theme = theme
			root.add_child(board)
			board.build_board(engine.graph, seats)
			board.free()
	var mark := FileAccess.open(OUT + "/source.txt", FileAccess.WRITE)
	mark.store_string(merger.source_hash())
	mark.close()
	print("Baked %d meshes" % (DirAccess.get_files_at(OUT).size() - 1))
	quit()
