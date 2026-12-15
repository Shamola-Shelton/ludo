extends Node

## Screen changes and the settings of the match about to be played.

const MATCH := "res://scenes/app/MatchScene.tscn"

## The vault doors that hid the loading of a match are out of the way: play may begin.
signal doors_opened

var match_config: Dictionary = {"room_size": 4, "human_seats": [0], "seed": 0, "mode": "casual"}
var shop_tab := "outfit"
var _doors: VaultDoors = null
var _warm: Dictionary = {}          # path -> Resource, kept in memory
var _to_warm: Array = []
var _first: Array[String] = []      # the files that every match needs
var _loader: Thread = null
var _lock := Mutex.new()            # guards _warm and _to_warm
var _quit := false
var _kept: Array[Material] = []     # prepared by the phone's graphics driver, see MenuHero3D
var _hero: MenuHero3D = null
var _after_tutorial := Callable()   # the match a new player chose before being taught


func _ready() -> void:
	# The server starts matches, whichever online screen the player happens to be on.
	NetClient.match_started.connect(func() -> void:
		match_config = {"mode": "online", "title": "ONLINE HEIST" if bool(NetClient.room.get("quick", false)) else "PRIVATE HEIST"}
		_go_match()
	)
	set_process(false)
	if get_tree().get_script() == null:   # not for tests and tools
		_load_match_scene()


## Loading gets a thread of its own. Godot's shared worker threads are busy for seconds with the
## graphics driver just when the home screen appears, and files would queue behind that.
func _load_match_scene() -> void:
	if DisplayServer.get_name() != "headless" and _loader == null:
		_to_warm = [MATCH]
		_loader = Thread.new()
		_loader.start(_load_files)
		set_process(true)


func _load_files() -> void:
	while not _quit:
		_lock.lock()
		var path := String(_to_warm.pop_front()) if not _to_warm.is_empty() else ""
		_lock.unlock()
		if path.is_empty():
			OS.delay_msec(40)
			continue
		var res: Resource = load(path)
		_lock.lock()
		_warm[path] = res
		_lock.unlock()


func _is_warm(path: String) -> bool:
	_lock.lock()
	var yes := _warm.has(path)
	_lock.unlock()
	return yes


func _exit_tree() -> void:
	_quit = true
	if _loader != null:
		_loader.wait_to_finish()


func _go(path: String) -> void:
	Telemetry.screen(path.get_file().get_basename())
	Ads.hide_banner()   # menu screens show it again
	get_tree().change_scene_to_file(path)


## Loads what a match needs while the player looks at the home screen. The first match then
## opens without reading anything from storage.
func warm_up(hero: MenuHero3D = null) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_load_match_scene()
	_hero = hero
	var paths: Array[String] = [MATCH, "res://assets/audio/music_match.wav", MeshMerger.BAKED % "floor_loot"]
	for model in ["board_heist", "vault_hatch", "jail_grate", "safe_star"]:
		paths.append("res://assets/models/%s.glb" % model)
	for seats in ["0123", "02"]:
		paths.append(MeshMerger.BAKED % ("board_%s_%s" % [Cosmetics.find("theme", ProfileStore.equipped_id("theme"))["id"], seats]))
	for skin in ["ivory", ProfileStore.equipped_id("dice")]:
		paths.append(MeshMerger.BAKED % ("dice_" + skin))
	for prop in Board3DBuilder.PROPS:
		paths.append(MeshMerger.BAKED % ("prop_" + prop))
	_first = paths.duplicate()
	for hat in Cosmetics.list("outfit").slice(1):
		paths.append("res://assets/models/hat_%s.glb" % hat["id"])
		for crew in Cosmetics.CREW_COLORS:
			paths.append(MeshMerger.BAKED % ("hat_%s_%s" % [hat["id"], crew]))
	_lock.lock()
	_to_warm = paths.filter(func(path: String) -> bool: return not _warm.has(path) and ResourceLoader.exists(path))
	_lock.unlock()
	set_process(true)


## Once the important files are there, the hero scene prepares the materials made from them.
func _process(_delta: float) -> void:
	if _first.is_empty() or not _first.all(_is_warm):
		return
	set_process(false)
	if _kept.is_empty() and is_instance_valid(_hero) and _hero.is_inside_tree():
		_kept = await _hero.prepare_match()
	if is_instance_valid(_hero):
		_hero.watching = true


func is_covered() -> bool:
	return _doors != null


## Into a match, behind the vault doors. `match_config` says which one.
func _go_match() -> void:
	if DisplayServer.get_name() == "headless":
		_go(MATCH)
		return
	if _doors != null:
		return   # already on the way; MatchScene reads match_config when it opens
	_doors = VaultDoors.new(String(match_config.get("title", "HEIST DUEL" if int(match_config.get("room_size", 4)) == 2 else "BATTLE ROYALE")))
	add_child(_doors)
	AudioManager.play("deploy", 0.5)
	_load_match_scene()
	await _doors.close()
	while not _is_warm(MATCH):
		await get_tree().process_frame   # the wheel keeps turning
	_go(MATCH)
	for _i in range(3):   # the board has to be on the screen before the doors open
		await RenderingServer.frame_post_draw
	await _doors.open()
	_doors = null
	doors_opened.emit()


## The same match settings again.
func play_again() -> void:
	_go_match()


func go_to_main_menu() -> void:
	_go("res://scenes/app/MainMenu.tscn")


func go_to_update() -> void:
	_go("res://scenes/app/UpdateScreen.tscn")


func go_to_shop(tab: String = "outfit") -> void:
	shop_tab = tab
	_go("res://scenes/app/Shop.tscn")


func go_to_online() -> void:
	if _teach_first(go_to_online):
		return
	_go("res://scenes/app/OnlineLobby.tscn")


func go_to_room_setup(default_room_size: int = 4, master: bool = false) -> void:
	match_config = {"room_size": default_room_size, "mode": "master" if master else "casual"}
	_go("res://scenes/app/RoomSetup.tscn")


func start_match(room_size: int, human_seats: Array[int], rng_seed: int = 0, master: bool = false) -> void:
	if not human_seats.is_empty() and _teach_first(start_match.bind(room_size, human_seats.duplicate(), rng_seed, master)):
		return
	match_config = {"room_size": room_size, "human_seats": human_seats.duplicate(), "seed": rng_seed, "mode": "casual"}
	if master:
		match_config.merge({"mode": "master", "title": "MASTER HEIST", "overrides": RulesEngine.MASTER}, true)
	_go_match()


func go_to_school() -> void:
	_go("res://scenes/app/School.tscn")


## A new player's first match, of any kind, starts with the tutorial. `then` follows it.
func _teach_first(then: Callable) -> bool:
	if ProfileStore.tutorial_done:
		return false
	start_lesson("first")
	_after_tutorial = then
	return true


## The tutorial was finished or skipped: on to the match the player had chosen.
func play_after_tutorial() -> void:
	var then := _after_tutorial
	_after_tutorial = Callable()
	if then.is_valid():
		then.call()
	else:
		start_match(4, [0] as Array[int])


func start_lesson(id: String) -> void:
	_after_tutorial = Callable()
	match_config = {"mode": "tutorial", "lesson": id, "title": Lessons.find(id)["title"]}
	_go_match()


func start_weekly() -> void:
	if _teach_first(start_weekly):
		return
	var week := WeeklyHeist.current()
	match_config = {"room_size": 4, "human_seats": [0], "seed": 0, "mode": "weekly", "title": week["title"], "overrides": week["overrides"]}
	_go_match()
