extends Node3D

const ISL := 140.0
const HALF := 70.0
const SEG := 56
const DAY_LEN := 400.0

var world_seed := 4242
const DEFAULT_WORLD_SEED := 20261220
var time_override := -1.0
var stand_x := 99999.0
var stand_z := 99999.0
var yaw_override := 99999.0
var pitch_override := 99999.0
var pred_pin := Vector3(99999.0, 0.0, 99999.0)
var day_time := 0.30
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var sky_mat: ShaderMaterial
var sun_up := true
var env_node: WorldEnvironment
var water: MeshInstance3D
var player
var hud
var net: Node
var ghost: Node3D = null
var ghost_target := Vector3.ZERO
var ghost_have := false
var net_send_t := 0.0
var net_idle_t := 0.0
var perf_t := 0.0
var shore_pos := Vector3(9999.0, 0.0, 9999.0)
var pending_join := ""
var beacon: MeshInstance3D = null
var beacon_t := 0.0
var bench_mode := false
var lod_on := false
var bench_done := false
var net_last_pos := Vector3(9999.0, 9999.0, 9999.0)
const BUILD_TAG := "GAME_BUILD 2329 web"
var shot_path := ""
var testing_run := false
var shot_frames := 0
var frames := 0
var audio
var inv := {"wood": 0, "stone": 0, "fiber": 0, "meat": 0}
var stats := {"hp": 100.0, "hunger": 100.0, "thirst": 100.0}
var deaths := 0
var save_t := 0.0
var surv_test := false
const SAVE_PATH := "user://save.json"
var tools := {"axe": false}
# camp roles: picked at the fire, one perk each, 60 s before you can switch again
# co-op down state: with a friend on the island a death is not the end, he can
# pick you up if he reaches you inside 25 s
var down := false
var down_t := 0.0
var revive_acc := 0.0
var revives := 0
const DOWN_SECS := 25.0
const REVIVE_RANGE := 2.6
const REVIVE_HOLD := 1.8
var role := ""
var role_ready_ms := 0
const ROLE_COOLDOWN_MS := 60000
const ROLES := [
	{"id": "builder", "ar": "بنّاء", "perk": "البناء أرخص بخشب واحد"},
	{"id": "hunter", "ar": "صياد", "perk": "ضربتك للحيوان أقوى"},
	{"id": "cook", "ar": "طباخ", "perk": "اللحم المشوي يشبع أكتر"},
	{"id": "explorer", "ar": "مستكشف", "perk": "الجري أسرع"},
]
var tree_nodes: Array = []
var rock_nodes: Array = []
var berry_nodes: Array = []
var mm_trunk: MultiMeshInstance3D
var mm_c1: MultiMeshInstance3D
var mm_c2: MultiMeshInstance3D
var mm_rock: MultiMeshInstance3D
var animals: Array = []
var builds: Array = []
# night sea: the tide comes in after dark, surges roll up the beach and hurt you,
# a built floor above the water keeps you dry
var tide_f := 0.0
var wave_phase := 0.0
var wave_crest_armed := false
var wave_hits := 0
var water_y := -0.28
var ponds: Array = []
var build_mode := false
var piece := "wall"
const PIECES := [
	{"id": "wall", "ar": "حائط", "wood": 2},
	{"id": "floor", "ar": "أرضية", "wood": 1},
	{"id": "ramp", "ar": "منحدر", "wood": 2},
	{"id": "door", "ar": "باب", "wood": 3},
	{"id": "fire", "ar": "نار", "wood": 3},
	{"id": "crop", "ar": "زرع", "wood": 2},
]

func piece_cost(k: String) -> int:
	var base := 2
	for pd in PIECES:
		if str(pd["id"]) == k:
			base = int(pd["wood"])
	if role == "builder":
		base = maxi(1, base - 1)
	return base

func set_piece(k: String) -> void:
	piece = k
	if hud:
		hud.refresh()
var preview: MeshInstance3D
var preview_hide := 0.0
const CELL := 2.4

var crumb_file: FileAccess = null
var prev_crumb := ""

func _crumb_init() -> void:
	if FileAccess.file_exists("user://crumb.txt"):
		var f := FileAccess.open("user://crumb.txt", FileAccess.READ)
		if f != null:
			var txt := f.get_as_text()
			f.close()
			var lines := txt.split("\n")
			for i in range(lines.size() - 1, -1, -1):
				if lines[i].strip_edges() != "":
					prev_crumb = lines[i].strip_edges()
					break
	crumb_file = FileAccess.open("user://crumb.txt", FileAccess.WRITE)
	_crumb("boot")

var crumb_buf: Array = []
var crumb_last := 0

func _crumb(tag: String) -> void:
	# memory only on the hot path: no disk write per hit
	crumb_buf.append(str(Time.get_ticks_msec()) + " " + tag)
	if crumb_buf.size() > 40:
		crumb_buf.remove_at(0)

func _crumb_flush() -> void:
	if crumb_file == null:
		return
	for line in crumb_buf:
		crumb_file.store_line(str(line))
	crumb_file.flush()
	crumb_buf.clear()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_crumb_flush()
	# a screen nobody is looking at must not burn the battery
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		Engine.max_fps = 10
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_apply_quality_now()

const BOOT_LOG := "user://boot.log"
var boot_steps: Array[String] = []
var prev_boot := ""

# The APK died at launch on his phone with no trace to read. Every build now
# writes the startup step it reached into user://boot.log and shows the last
# run's trace on screen when the game comes up, so a crash leaves a record.
func _boot(step: String) -> void:
	boot_steps.append(step)
	var f := FileAccess.open(BOOT_LOG, FileAccess.WRITE)
	if f != null:
		f.store_string(" > ".join(boot_steps))
		f.flush()
		f.close()
	print("BOOT ", step)

func _ready() -> void:
	if FileAccess.file_exists(BOOT_LOG):
		var pf := FileAccess.open(BOOT_LOG, FileAccess.READ)
		if pf != null:
			prev_boot = pf.get_as_text()
			pf.close()
	_boot("start")
	# Single-variable test for the Android crash: the diagnostic app (no 3D, no
	# MSAA) is what we are comparing against, so this build turns MSAA off on
	# phones and changes nothing else.
	if OS.has_feature("android"):
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		print("ANDROID msaa off")
	print(BUILD_TAG)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__build='%s';" % BUILD_TAG, true)
	print("SEED ", world_seed)
	_crumb_init()
	print("TEST prev_crumb=", prev_crumb)
	for a0 in OS.get_cmdline_user_args():
		if a0.begins_with("--shot=") or a0 in ["--selftest", "--demo", "--demo2", "--perf", "--chopshot", "--charshot", "--animalshot", "--clothshot", "--colltest", "--catshot", "--pieceshot", "--longsoak", "--floortest", "--feettest", "--gridcheck", "--faulttest", "--swingshot", "--ramptest", "--walltest", "--skyshot", "--survtest", "--firetest", "--skybench", "--wavetest", "--walktest", "--drinktest", "--herdtest", "--watertest", "--lhshot", "--farshot", "--predtest", "--eyetest", "--pickershot", "--dragtest", "--firetest"]:
			testing_run = true
	# One island, not a new one every time he opens the game: the world seed is
	# fixed unless ?seed=N asks for another, and it travels in the co-op hello so
	# both players are always standing on the same island.
	world_seed = DEFAULT_WORLD_SEED
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
		elif a.begins_with("--time="):
			day_time = float(a.substr(7))
	_boot("env")
	_make_env()
	_boot("terrain")
	_make_terrain()
	_boot("water")
	_make_water()
	_boot("ponds")
	_make_ponds()
	_boot("scatter")
	_make_scatter()
	_boot("lighthouse")
	_make_lighthouse()
	_boot("farislands")
	_make_far_islands()
	_boot("shorecamp")
	_make_shore_camp()
	_boot("trail")
	_make_trail()
	_boot("player")
	_make_player()
	_boot("animals")
	_make_animals()
	_boot("preview")
	_make_preview()
	_boot("hud")
	_make_hud()
	if prev_boot != "" and not prev_boot.ends_with("ok"):
		var cl := CanvasLayer.new()
		cl.layer = 90
		add_child(cl)
		var bl := Label.new()
		bl.text = "التشغيل اللي فات: " + prev_boot
		bl.position = Vector2(24, 120)
		bl.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
		bl.add_theme_font_size_override("font_size", 22)
		cl.add_child(bl)
		print("PREV_BOOT ", prev_boot)
	_bench_flags()
	audio = Node.new()
	audio.set_script(load("res://audio.gd"))
	add_child(audio)
	if not testing_run:
		var loaded: bool = _load_game()
		print("SAVE_LOADED ", loaded)
	_boot("ok")
	if time_override >= 0.0:
		day_time = time_override
		print("TIME_OVERRIDE ", "%.2f" % day_time)
	if stand_x < 90000.0 and player != null and is_instance_valid(player):
		player.global_position = Vector3(stand_x, height_at(stand_x, stand_z) + 1.2, stand_z)
		print("STAND ", "%.1f,%.1f" % [stand_x, stand_z])
	if yaw_override < 90000.0 and player != null and is_instance_valid(player):
		player.rotation.y = deg_to_rad(yaw_override)
		player.set("cam_yaw", deg_to_rad(yaw_override))
	if pitch_override < 90000.0 and player != null and is_instance_valid(player):
		player.set("cam_pitch", deg_to_rad(pitch_override))
	for a in OS.get_cmdline_user_args():
		if a == "--selftest":
			testing_run = true
			_selftest()
		if a == "--demo":
			_demo()
		if a == "--demo2":
			testing_run = true
			_demo2()
		if a == "--perf":
			testing_run = true
			_perf()
		if a == "--chopshot":
			testing_run = true
			_chopshot()
		if a == "--charshot":
			testing_run = true
			_charshot()
		if a == "--clothshot":
			testing_run = true
			_clothshot()
		if a == "--colltest":
			testing_run = true
			_colltest()
		if a == "--catshot":
			testing_run = true
			_catshot()
		if a == "--pieceshot":
			testing_run = true
			_pieceshot()
		if a == "--pickshot":
			_pickshot()
		if a == "--swingshot":
			testing_run = true
			_swingshot()
		if a == "--dragtest":
			_dragtest()
		if a == "--pickershot":
			_pickershot()
		if a == "--skybench":
			_skybench()
		if a == "--firetest":
			_firetest()
		if a == "--survtest":
			_survtest()
		if a == "--lhshot":
			_lhshot()
		if a == "--farshot":
			_farshot()
		if a == "--predtest":
			_predtest()
		if a == "--eyetest":
			_eyetest()
		if a == "--watertest":
			_watertest()
		if a == "--herdtest":
			_herdtest()
		if a == "--drinktest":
			_drinktest()
		if a == "--walktest":
			_walktest()
		if a == "--wavetest":
			_wavetest()
		if a == "--skyshot":
			_skyshot()
		if a == "--walltest":
			_walltest()
		if a == "--ramptest":
			_ramptest()
		if a == "--faulttest":
			testing_run = true
			_faulttest()
		if a == "--gridcheck":
			testing_run = true
			_gridcheck()
		if a == "--feettest":
			testing_run = true
			_feettest()
		if a == "--floortest":
			testing_run = true
			_floortest()
		if a == "--longsoak":
			testing_run = true
			_longsoak()
		if a == "--soak":
			testing_run = true
			_soak()
		if a == "--animalshot":
			testing_run = true
			_animalshot()

func _demo() -> void:
	await get_tree().create_timer(0.6).timeout
	inv["wood"] = 20
	inv["stone"] = 8
	inv["meat"] = 4
	player.global_position = Vector3(0, height_at(0, 0) + 1.0, 0)
	player.rotation.y = 0.0
	toggle_build_mode()
	for i in range(4):
		place_piece()
		await get_tree().create_timer(0.22).timeout
		player.global_position.x += 2.4
	player.global_position.x -= 2.4
	player.rotation.y = PI * 0.5
	await get_tree().create_timer(0.2).timeout
	for i in range(2):
		place_piece()
		await get_tree().create_timer(0.22).timeout
		player.global_position.z -= 2.4
	toggle_build_mode()
	player.cam_yaw = 0.0
	player.rotation.y = 0.0
	if animals.size() > 1:
		for k in range(2):
			var a: Dictionary = animals[k]
			var off := Vector3(-2.6 + 5.2 * k, 0, -2.2 - 0.6 * k)
			a["pos"] = player.global_position + off
			a["root"].position = Vector3(a["pos"].x, height_at(a["pos"].x, a["pos"].z), a["pos"].z)
			a["root"].rotation.y = PI + 0.4 * k
	player.cam_pitch = 0.18
	player.global_position = Vector3(3.0, height_at(3.0, 3.0) + 1.0, 3.0)
	await get_tree().create_timer(0.5).timeout
	refresh_hud()

func _selftest() -> void:
	if audio != null:
		audio.trace = true
	await get_tree().create_timer(0.6).timeout
	# keep animals out of the swing test so it always hits the tree it aims at
	for a in animals:
		a["pos"] = Vector3(240, 0, 240)
		a["root"].position = Vector3(240, 0, 240)
	var t: Dictionary = tree_nodes[0]
	var tp: Vector3 = t["pos"]
	player.global_position = Vector3(tp.x, height_at(tp.x, tp.z + 1.4), tp.z + 1.4)
	for i in range(3):
		on_swing()
		await get_tree().create_timer(0.08).timeout
	print("TEST tree_hp=", t["hp"], " alive=", t["alive"], " wood=", inv["wood"], " trees_dead=", tree_nodes.filter(func(n): return not n["alive"]).size())
	await get_tree().create_timer(1.6).timeout
	var ps2: Array = t["parts"]
	var held := ps2.size() > 0
	for pr2 in ps2:
		if not lod_hidden.has(str(pr2[0].get_instance_id()) + ":" + str(pr2[1])):
			held = false
	print("TEST tree_stays_down held=", held, " alive=", t["alive"], " wood=", inv["wood"], " dead=", tree_nodes.filter(func(n): return not n["alive"]).size())
	var r: Dictionary = rock_nodes[0]
	var rp: Vector3 = r["pos"]
	player.global_position = Vector3(rp.x, height_at(rp.x, rp.z + 1.4), rp.z + 1.4)
	for i in range(4):
		on_swing()
		await get_tree().create_timer(0.08).timeout
	print("TEST rock_hp=", r["hp"], " alive=", r["alive"], " stone=", inv["stone"], " rocks_dead=", rock_nodes.filter(func(n): return not n["alive"]).size())
	inv["wood"] = 6
	inv["stone"] = 4
	craft_axe()
	print("TEST axe=", tools["axe"], " wood=", inv["wood"], " stone=", inv["stone"])
	player.global_position = Vector3(0, height_at(0, 0) + 1.0, 0)
	await get_tree().create_timer(0.2).timeout
	player.rotation.y = 0.0
	toggle_build_mode()
	var pv := compute_placement()
	print("TEST place_ok=", pv["ok"], " at=", pv["x"], ",", pv["z"])
	place_piece()
	await get_tree().create_timer(0.3).timeout
	player.global_position = Vector3(pv["x"] + 2.4, height_at(pv["x"] + 2.4, pv["z"]) + 1.0, pv["z"])
	await get_tree().create_timer(0.2).timeout
	var pv2 := compute_placement()
	print("TEST place2_ok=", pv2["ok"], " snapped_to=", pv2["x"], ",", pv2["z"])
	place_piece()
	if builds.size() >= 2:
		var d := Vector2(builds[1]["x"] - builds[0]["x"], builds[1]["z"] - builds[0]["z"]).length()
		print("TEST builds=", builds.size(), " gap=", d, " wood=", inv["wood"])
	else:
		print("TEST builds=", builds.size(), " wood=", inv["wood"])
	# fire costs 3 wood: with an empty bag the placement must say what is
	# missing instead of doing nothing at all
	set_piece("fire")
	inv["wood"] = 0
	player.global_position = Vector3(0, height_at(0, 6.0) + 1.0, 6.0)
	await get_tree().create_timer(0.2).timeout
	player.rotation.y = 0.0
	var pv3 := compute_placement()
	var before3: int = builds.size()
	trail_msg = ""
	place_piece()
	print("TEST fire_spot_ok=", pv3["ok"], " refused=", builds.size() == before3, " msg=", trail_msg)
	if animals.is_empty():
		print("TEST animals=0 skip_animal_checks")
		return
	var a: Dictionary = animals[0]
	var ap: Vector3 = a["pos"]
	player.global_position = Vector3(ap.x, height_at(ap.x, ap.z + 1.4), ap.z + 1.4)
	await get_tree().create_timer(0.2).timeout
	var na := _nearest_animal(4.2)
	var pd: float = Vector2(a["pos"].x - player.global_position.x, a["pos"].z - player.global_position.z).length()
	print("TEST animals=", animals.size())
	if animals.size() > 1:
		var sk0: Skeleton3D = animals[1]["root"].find_child("Skeleton3D", true, false)
		var ap0: AnimationPlayer = animals[1]["root"].get_meta("anim", null)
		if sk0 != null and ap0 != null:
			var qa := sk0.get_bone_pose_rotation(3)
			var ta := ap0.current_animation_position
			await get_tree().create_timer(0.35).timeout
			var qb := sk0.get_bone_pose_rotation(3)
			print("TEST bone_delta=", abs(qb.x - qa.x) + abs(qb.y - qa.y) + abs(qb.z - qa.z), " clip=", ap0.current_animation, " t=", ta, "->", ap0.current_animation_position)
	if animals.size() > 0:
		var a0anim: AnimationPlayer = animals[0]["root"].get_meta("anim", null)
		print("TEST anim_playing=", a0anim.is_playing() if a0anim else "none", " clip=", a0anim.current_animation if a0anim else "-", " pos=", a0anim.current_animation_position if a0anim else -1.0)
	print("TEST animal_dist=", pd, " found=", not na.is_empty(), " hp_before=", a["hp"])
	for i in range(5):
		on_swing()
		await get_tree().create_timer(0.08).timeout
	print("TEST animal_dead=", not a["alive"], " meat=", inv["meat"], " kind=", a["kind"])
	print("TEST audio_streams=", audio.streams.size())
	get_tree().quit()

func _hash2(x: float, y: float, s: float) -> float:
	var h := sin(x * 127.1 + y * 311.7 + s * 74.7) * 43758.5453
	return h - floorf(h)

func _vnoise(x: float, y: float, s: float) -> float:
	var xi: float = floorf(x)
	var yi: float = floorf(y)
	var xf: float = x - xi
	var yf: float = y - yi
	var u: float = xf * xf * (3.0 - 2.0 * xf)
	var v: float = yf * yf * (3.0 - 2.0 * yf)
	var a := _hash2(xi, yi, s)
	var b := _hash2(xi + 1.0, yi, s)
	var c := _hash2(xi, yi + 1.0, s)
	var d := _hash2(xi + 1.0, yi + 1.0, s)
	return lerp(lerp(a, b, u), lerp(c, d, u), v)

func _fbm(x: float, y: float, s: float) -> float:
	var v := 0.0
	var amp := 0.5
	var f := 1.0
	for i in range(4):
		v += _vnoise(x * f, y * f, s + i * 17.0) * amp
		f *= 2.0
		amp *= 0.5
	return v

var hgrid := PackedFloat32Array()
var hgrid_n := 0

# the height the camera must rise to if it has ended up inside a canopy, or
# -999 when the point is in the open. Standing against a trunk used to bury the
# camera in leaves; lifting it above the canopy keeps the player in view.
# the height to lift the camera to if the line from the player to the camera
# passes through a canopy, or -999 if the view is clear
func canopy_lift(from_p: Vector3, to_p: Vector3) -> float:
	var best := -999.0
	for t in tree_nodes:
		if not t["alive"]:
			continue
		var tp: Vector3 = t["pos"]
		var r: float = float(t.get("cr", 1.7))
		var top: float = float(t.get("top", tp.y + 6.4))
		var base: float = tp.y + 1.8
		var hit := false
		for i in range(7):
			var f := float(i) / 6.0
			var q: Vector3 = from_p.lerp(to_p, f)
			if q.y < top and q.y > base and Vector2(tp.x - q.x, tp.z - q.z).length() < r:
				hit = true
				break
		if hit and top > best:
			best = top
	return best

func canopy_ceil(p: Vector3) -> float:
	var best := -999.0
	for t in tree_nodes:
		if not t["alive"]:
			continue
		var tp: Vector3 = t["pos"]
		var r: float = float(t.get("cr", 1.7)) * 0.85
		if Vector2(tp.x - p.x, tp.z - p.z).length() < r:
			var top: float = float(t.get("top", tp.y + 6.4))
			if top > best:
				best = top
	return best


# how far a point sits outside the nearest live tree canopy, in metres:
# negative means the point is inside the leaves
func foliage_clear(p: Vector3) -> float:
	var best := 99.0
	for t in tree_nodes:
		if not t["alive"]:
			continue
		var tp: Vector3 = t["pos"]
		var d := Vector2(tp.x - p.x, tp.z - p.z).length() - float(t["rad"])
		if d < best:
			best = d
	return best


func height_at(x: float, z: float) -> float:
	# sample the SAME surface the renderer draws: linear interpolation over the
	# terrain grid, using the same two triangles per cell as the mesh builder.
	if hgrid.is_empty():
		return height_raw(x, z)
	var step := ISL / float(SEG)
	var fx := (x + HALF) / step
	var fz := (z + HALF) / step
	if fx < 0.0 or fz < 0.0 or fx >= float(SEG) or fz >= float(SEG):
		return height_raw(x, z)
	var i := int(floor(fx))
	var j := int(floor(fz))
	var u := fx - float(i)
	var v := fz - float(j)
	var a := hgrid[j * hgrid_n + i]
	var b := hgrid[j * hgrid_n + i + 1]
	var c := hgrid[(j + 1) * hgrid_n + i]
	var d := hgrid[(j + 1) * hgrid_n + i + 1]
	if u + v <= 1.0:
		return a + (b - a) * u + (c - a) * v
	return d + (c - d) * (1.0 - u) + (b - d) * (1.0 - v)

func height_raw(x: float, z: float) -> float:
	var d := Vector2(x, z).length() / HALF
	var falloff := clampf(1.0 - d * d, 0.0, 1.0)
	var n := _fbm(x * 0.035, z * 0.035, float(world_seed))
	var ridge := 1.0 - absf(_vnoise(x * 0.02, z * 0.02, float(world_seed + 31)) * 2.0 - 1.0)
	var h := (n * 0.95 + ridge * 0.5) * 9.2 * falloff - 1.7
	h += falloff * 1.6
	var pk := maxf(0.0, 1.0 - Vector2(x * 0.8 + 6.0, z * 0.8 - 8.0).length() / 26.0)
	h += pk * pk * 5.5 * falloff
	return h

func _terrain_color(v: Vector3, slope: float) -> Color:
	var sand := Color(0.85, 0.78, 0.54)
	var grass := Color(0.31, 0.56, 0.27)
	var grass2 := Color(0.24, 0.48, 0.23)
	var rock := Color(0.55, 0.52, 0.47)
	var snow := Color(0.91, 0.93, 0.95)
	var c: Color
	if v.y < -0.15:
		c = sand
	elif v.y < 1.1:
		c = sand.lerp(grass, clampf((v.y + 0.15) / 1.25, 0.0, 1.0))
	elif v.y < 7.5:
		c = grass.lerp(grass2, clampf((v.y - 1.1) / 6.4, 0.0, 1.0))
	else:
		c = rock.lerp(snow, clampf((v.y - 9.5) / 2.5, 0.0, 1.0))
	if v.y > 0.6:
		c = c.lerp(rock, clampf((slope - 0.35) * 1.6, 0.0, 0.85))
	var j := 0.9 + _hash2(v.x, v.z, float(world_seed)) * 0.2
	return Color(c.r * j, c.g * j, c.b * j)

func _make_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := ISL / float(SEG)
	var hs := []
	for j in range(SEG + 1):
		var row := []
		for i in range(SEG + 1):
			var x := -HALF + i * step
			var z := -HALF + j * step
			row.append(Vector3(x, height_at(x, z), z))
		hs.append(row)
	for j in range(SEG):
		for i in range(SEG):
			var a: Vector3 = hs[j][i]
			var b: Vector3 = hs[j][i + 1]
			var c: Vector3 = hs[j + 1][i]
			var d: Vector3 = hs[j + 1][i + 1]
			_tri(st, a, b, c, step)
			_tri(st, b, d, c, step)
	hgrid_n = SEG + 1
	hgrid.resize(hgrid_n * hgrid_n)
	for j in range(hgrid_n):
		for i in range(hgrid_n):
			hgrid[j * hgrid_n + i] = hs[j][i].y
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/grass_diff.jpg")
	mat.albedo_color = Color(0.94, 1.00, 0.88)
	mat.normal_enabled = true
	mat.normal_texture = load("res://assets/grass_nor.jpg")
	mat.normal_scale = 0.7
	mat.roughness_texture = load("res://assets/grass_rough.jpg")
	mat.roughness = 1.0
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.22, 0.22, 0.22)
	mat.vertex_color_use_as_albedo = true
	mi.material_override = mat
	add_child(mi)

func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, step: float) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.y < 0.0:
		n = -n
	var slope := 1.0 - n.y
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.set_color(_terrain_color(v, slope))
		st.add_vertex(v)

var water_near: MeshInstance3D = null
var water_mat: StandardMaterial3D = null
var water_baked_at := 999.0
var water_bake_ms := 0.0
var water_h_cache := PackedFloat32Array()
var water_last_bake_ms := 0

func _make_ripple_normal() -> ImageTexture:
	# a small procedural normal map so the sea is not a mirror
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in range(n):
		for x in range(n):
			var fx: float = float(x) / float(n) * TAU * 3.0
			var fy: float = float(y) / float(n) * TAU * 3.0
			var dx: float = 0.5 * cos(fx) + 0.25 * cos(fx * 2.3 + fy * 1.7) + 0.25 * cos(fy * 3.1)
			var dy: float = 0.5 * sin(fy) + 0.25 * sin(fy * 2.1 - fx * 1.3) + 0.25 * sin(fx * 2.7)
			var nx: float = dx * 0.35
			var ny: float = dy * 0.35
			var nz: float = sqrt(maxf(0.05, 1.0 - nx * nx - ny * ny))
			img.set_pixel(x, y, Color(nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5))
	return ImageTexture.create_from_image(img)

func _make_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(1400, 1400)
	water = MeshInstance3D.new()
	water.mesh = pm
	water.position.y = -0.28
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.13, 0.42, 0.60, 0.92)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.22
	m.metallic = 0.12
	m.emission_enabled = true
	m.emission = Color(0, 0, 0)
	water.material_override = m
	add_child(water)
	# the near water is a coloured grid: shallow turquoise, deep blue, a foam line
	# where it meets the sand, and a moving ripple normal
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.18
	mat.metallic = 0.10
	mat.normal_enabled = true
	mat.normal_texture = _make_ripple_normal()
	mat.normal_scale = 0.55
	mat.uv1_scale = Vector3(26.0, 26.0, 1.0)
	water_mat = mat
	water_near = MeshInstance3D.new()
	water_near.material_override = mat
	water_near.position.y = 0.006
	add_child(water_near)
	_bake_water()

func _bake_water() -> void:
	if water_near == null:
		return
	var t0: int = Time.get_ticks_usec()
	var n := 80
	var span := 220.0
	var vcount: int = (n + 1) * (n + 1)
	if water_h_cache.size() != vcount:
		water_h_cache = PackedFloat32Array()
		water_h_cache.resize(vcount)
		for iz in range(n + 1):
			for ix in range(n + 1):
				var cx: float = -span * 0.5 + span * float(ix) / float(n)
				var cz: float = -span * 0.5 + span * float(iz) / float(n)
				water_h_cache[iz * (n + 1) + ix] = height_at(cx, cz)
	var vp := PackedVector3Array()
	var cl := PackedColorArray()
	var nr := PackedVector3Array()
	vp.resize(vcount)
	cl.resize(vcount)
	nr.resize(vcount)
	for iz in range(n + 1):
		for ix in range(n + 1):
			var i: int = iz * (n + 1) + ix
			vp[i] = Vector3(-span * 0.5 + span * float(ix) / float(n), 0.0, -span * 0.5 + span * float(iz) / float(n))
			nr[i] = Vector3(0.0, 1.0, 0.0)
			var depth: float = water_y - water_h_cache[i]
			if depth <= 0.0:
				cl[i] = Color(0.90, 0.95, 0.97, 0.96)
			elif depth < 0.22:
				cl[i] = Color(0.90, 0.95, 0.97, 0.96).lerp(Color(0.28, 0.76, 0.74, 0.94), depth / 0.22)
			else:
				cl[i] = Color(0.28, 0.76, 0.74, 0.94).lerp(Color(0.03, 0.20, 0.46, 0.96), clampf((depth - 0.22) / 2.4, 0.0, 1.0))
	var idx := PackedInt32Array()
	idx.resize(n * n * 6)
	var k := 0
	for iz in range(n):
		for ix in range(n):
			var i0: int = iz * (n + 1) + ix
			var i1: int = i0 + 1
			var i2: int = i0 + (n + 1)
			var i3: int = i2 + 1
			idx[k] = i0
			idx[k + 1] = i2
			idx[k + 2] = i1
			idx[k + 3] = i1
			idx[k + 4] = i2
			idx[k + 5] = i3
			k += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vp
	arr[Mesh.ARRAY_NORMAL] = nr
	arr[Mesh.ARRAY_COLOR] = cl
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	water_near.mesh = am
	water_baked_at = water_y
	water_last_bake_ms = Time.get_ticks_msec()
	water_bake_ms = float(Time.get_ticks_usec() - t0) / 1000.0

var lighthouse_pos := Vector3.ZERO
var lighthouse_beam: Node3D = null
var lighthouse_light: OmniLight3D = null
var lighthouse_glass: StandardMaterial3D = null
var lighthouse_shaft: MeshInstance3D = null
var transmitter_pulse: MeshInstance3D = null
var carvings: Array = []
var trail_found := 0
var trail_powered := false
var act1_done := false
var raft_root: Node3D = null
var raft_sail: MeshInstance3D = null
var raft_done := false
var raft_pos := Vector3.ZERO
var trail_msg := ""
var trail_msg_until := 0

func _make_lighthouse() -> void:
	# the one thing you can see from anywhere: a striped tower on the far coast
	# so the island has a direction, not just a green hill in every direction
	var best := Vector3.ZERO
	var best_h := -999.0
	for ix in range(-16, 17):
		for iz in range(-16, 17):
			var x: float = float(ix) * 6.0
			var z: float = float(iz) * 6.0
			var rr: float = Vector2(x, z).length()
			if rr < 20.0 or rr > 88.0:
				continue
			var h: float = height_at(x, z)
			if h > best_h:
				best_h = h
				best = Vector3(x, h, z)
	if best_h < 1.0:
		best = Vector3(72.0, height_at(72.0, 0.0), 0.0)
	lighthouse_pos = best
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__lh={x:%.2f,y:%.2f,z:%.2f};" % [best.x, best.y, best.z], true)
	var root := Node3D.new()
	root.position = best
	add_child(root)
	var white := _mat_c(Color(0.90, 0.89, 0.86), 0.85)
	var red := _mat_c(Color(0.62, 0.14, 0.12), 0.85)
	var dark := _mat_c(Color(0.20, 0.21, 0.23), 0.7)
	var base_m := CylinderMesh.new()
	base_m.top_radius = 4.0
	base_m.bottom_radius = 4.6
	base_m.height = 3.0
	var bs := MeshInstance3D.new()
	bs.mesh = base_m
	bs.material_override = _mat_c(Color(0.44, 0.42, 0.38), 0.95)
	bs.position.y = 1.5
	root.add_child(bs)
	var y := 3.0
	for seg in range(5):
		var cm := CylinderMesh.new()
		var r_bot: float = 3.0 - float(seg) * 0.22
		cm.bottom_radius = r_bot
		cm.top_radius = r_bot - 0.22
		cm.height = 4.2
		var mi := MeshInstance3D.new()
		mi.mesh = cm
		mi.material_override = white if seg % 2 == 0 else red
		mi.position.y = y + 2.1
		root.add_child(mi)
		y += 4.2
	# clear the trees around it so the tower actually stands in the open
	var cleared := 0
	for tn in tree_nodes:
		if not (tn is Dictionary) or not tn.has("pos"):
			continue
		var tp: Vector3 = tn["pos"]
		if Vector2(tp.x - best.x, tp.z - best.z).length() < 21.0:
			tn["alive"] = false
			_hide_instance(tn, "tree")
			cleared += 1
	# clear a walking sightline from the shore camp to the tower: without it the
	# lamp is lit and the story says so, but trees stand between the player and it
	var camp_anchor := Vector2(61.0, 0.0)
	var seg2 := Vector2(best.x, best.z) - camp_anchor
	var seglen2 := seg2.length()
	if seglen2 > 1.0:
		for tn2 in tree_nodes:
			if not (tn2 is Dictionary) or not tn2.has("pos"):
				continue
			var tp2: Vector3 = tn2["pos"]
			var p2 := Vector2(tp2.x, tp2.z)
			var tt2: float = clampf((p2 - camp_anchor).dot(seg2) / (seglen2 * seglen2), 0.0, 1.0)
			var near2 := camp_anchor + seg2 * tt2
			if (p2 - near2).length() < 8.0:
				tn2["alive"] = false
				_hide_instance(tn2, "tree")
				cleared += 1
	print("LIGHTHOUSE cleared_trees=", cleared, " at ", lighthouse_pos)
	var lant := CylinderMesh.new()
	lant.top_radius = 2.0
	lant.bottom_radius = 2.0
	lant.height = 0.3
	# the lamp room is a frame, not a solid drum: a solid cylinder hides the lit
	# glass inside it and the tower reads as dead at night from any distance
	var lm := MeshInstance3D.new()
	lm.mesh = lant
	lm.material_override = dark
	lm.position.y = y + 0.15
	root.add_child(lm)
	var lm2 := MeshInstance3D.new()
	var lant2 := CylinderMesh.new()
	lant2.top_radius = 2.0
	lant2.bottom_radius = 2.0
	lant2.height = 0.3
	lm2.mesh = lant2
	lm2.material_override = dark
	lm2.position.y = y + 2.05
	root.add_child(lm2)
	for k in range(6):
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.16, 1.9, 0.16)
		post.mesh = pm
		post.material_override = dark
		var ang: float = TAU * float(k) / 6.0
		post.position = Vector3(cos(ang) * 1.95, y + 1.1, sin(ang) * 1.95)
		root.add_child(post)
	var glass := CylinderMesh.new()
	glass.top_radius = 1.95
	glass.bottom_radius = 1.95
	glass.height = 1.4
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(1.0, 0.92, 0.62)
	gm.emission_enabled = true
	gm.emission = Color(1.0, 0.86, 0.48)
	gm.emission_energy_multiplier = 6.0
	lighthouse_glass = gm
	var gi := MeshInstance3D.new()
	gi.mesh = glass
	gi.material_override = gm
	gi.position.y = y + 1.2
	root.add_child(gi)
	var roof := CylinderMesh.new()
	roof.top_radius = 0.15
	roof.bottom_radius = 2.3
	roof.height = 1.6
	var rm := MeshInstance3D.new()
	rm.mesh = roof
	rm.material_override = red
	rm.position.y = y + 3.0
	root.add_child(rm)
	var lp := Marker3D.new()
	lp.position = Vector3(0.0, y + 1.2, 0.0)
	root.add_child(lp)
	var beam_pivot := Node3D.new()
	beam_pivot.position = Vector3(0.0, y + 1.2, 0.0)
	root.add_child(beam_pivot)
	var spot := SpotLight3D.new()
	spot.light_color = Color(1.0, 0.94, 0.74)
	spot.light_energy = 0.0
	spot.spot_range = 90.0
	spot.spot_angle = 9.0
	spot.rotation = Vector3(deg_to_rad(-12.0), 0.0, 0.0)
	spot.position = Vector3(0.0, 0.0, -1.0)
	beam_pivot.add_child(spot)
	var ol := OmniLight3D.new()
	ol.light_color = Color(1.0, 0.88, 0.60)
	ol.light_energy = 0.0
	ol.omni_range = 22.0
	beam_pivot.add_child(ol)
	lighthouse_beam = beam_pivot
	lighthouse_light = ol
	print("LIGHTHOUSE at ", best, " height=", "%.1f" % best_h, " children=", root.get_child_count(), " aabb=", (root.get_child(1) as MeshInstance3D).get_aabb() if root.get_child_count() > 1 else "none", " vis=", root.visible)

func _say(line: String, secs: float = 4.0) -> void:
	trail_msg = line
	trail_msg_until = Time.get_ticks_msec() + int(secs * 1000.0)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__sayn=%d;" % line.length(), true)

func _make_trail() -> void:
	# Act I, the crew's trail: the wreck still has a working transmitter, three
	# carvings inland pulse in the dark, and together they bring the lighthouse
	# back. Nothing here is decoration - each piece is a thing to walk to.
	var marks := _mat_c(Color(0.30, 0.30, 0.32), 0.9)
	var tp := Vector3(51.0, 0.0, 2.5)
	if shore_pos.x < 9000.0:
		tp = shore_pos + Vector3(-2.4, 0.0, 2.0)
	var tbox := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.95, 0.52, 0.62)
	tbox.mesh = tb
	tbox.material_override = _mat_c(Color(0.30, 0.33, 0.36), 0.6)
	tbox.position = Vector3(tp.x, height_at(tp.x, tp.z) + 0.30, tp.z)
	tbox.rotation = Vector3(0.0, 0.5, 0.0)
	add_child(tbox)
	var ant := MeshInstance3D.new()
	var ac := CylinderMesh.new()
	ac.top_radius = 0.02
	ac.bottom_radius = 0.035
	ac.height = 1.4
	ant.mesh = ac
	ant.material_override = marks
	ant.position = Vector3(tbox.position.x + 0.22, tbox.position.y + 0.92, tbox.position.z)
	ant.rotation = Vector3(0.0, 0.0, 0.34)
	add_child(ant)
	var pulse := MeshInstance3D.new()
	var psph := SphereMesh.new()
	psph.radius = 0.07
	psph.height = 0.14
	pulse.mesh = psph
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.albedo_color = Color(1.0, 0.35, 0.25)
	pmat.emission_enabled = true
	pmat.emission = Color(1.0, 0.25, 0.15)
	pmat.emission_energy_multiplier = 3.2
	pulse.material_override = pmat
	pulse.position = Vector3(tbox.position.x - 0.22, tbox.position.y + 0.20, tbox.position.z + 0.34)
	add_child(pulse)
	transmitter_pulse = pulse
	print("TRAIL transmitter at ", tbox.position)
	var spots := [Vector3(28.0, 0.0, -26.0), Vector3(6.0, 0.0, 34.0), Vector3(-34.0, 0.0, -6.0)]
	for i in range(spots.size()):
		var want: Vector3 = spots[i]
		var cx := want.x
		var cz := want.z
		var guard := 0
		while height_at(cx, cz) < 1.0 and guard < 40:
			cx += 2.0
			cz += 1.0
			guard += 1
		var root := Node3D.new()
		root.position = Vector3(cx, height_at(cx, cz), cz)
		add_child(root)
		var slab := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = Vector3(0.72, 1.2, 0.24)
		slab.mesh = sb
		slab.material_override = _mat_c(Color(0.42, 0.42, 0.44), 0.95)
		slab.position = Vector3(0.0, 0.52, 0.0)
		slab.rotation = Vector3(-0.06, 0.0, 0.03)
		root.add_child(slab)
		var glyph := MeshInstance3D.new()
		var gb := BoxMesh.new()
		gb.size = Vector3(0.32, 0.32, 0.06)
		glyph.mesh = gb
		var gmat := StandardMaterial3D.new()
		gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gmat.albedo_color = Color(0.55, 0.85, 1.0)
		gmat.emission_enabled = true
		gmat.emission = Color(0.45, 0.80, 1.0)
		gmat.emission_energy_multiplier = 2.2
		glyph.material_override = gmat
		glyph.position = Vector3(0.0, 0.74, -0.15)
		root.add_child(glyph)
		var glyph2 := MeshInstance3D.new()
		glyph2.mesh = gb
		var gmat2 := StandardMaterial3D.new()
		gmat2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gmat2.albedo_color = Color(0.55, 0.85, 1.0)
		gmat2.emission_enabled = true
		gmat2.emission = Color(0.45, 0.80, 1.0)
		gmat2.emission_energy_multiplier = 2.2
		glyph2.material_override = gmat2
		glyph2.position = Vector3(0.0, 0.74, 0.15)
		root.add_child(glyph2)
		var gl := OmniLight3D.new()
		gl.light_color = Color(0.45, 0.80, 1.0)
		gl.light_energy = 0.9
		gl.omni_range = 8.0
		gl.position = Vector3(0.0, 0.85, -0.35)
		root.add_child(gl)
		carvings.append({"root": root, "glyph": glyph, "light": gl, "pos": root.position, "got": false})
		print("TRAIL carving ", i, " at ", root.position)
	print("TRAIL carvings=", carvings.size())
	# the way out: a raft on the waterline that only becomes a way out once the
	# lighthouse is burning again
	var rp := Vector3(shore_pos.x + 7.0, 0.0, shore_pos.z - 5.0)
	if shore_pos.x > 9000.0:
		rp = Vector3(66.0, 0.0, -4.0)
	var g3 := 0
	while height_at(rp.x, rp.z) > 0.30 and g3 < 40:
		rp.x += 1.0
		g3 += 1
	rp.y = water_y + 0.12
	raft_pos = rp
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__raftpos=[%f,%f,%f];" % [rp.x, rp.y, rp.z], true)
	var rr := Node3D.new()
	rr.position = rp
	rr.rotation.y = 0.4
	add_child(rr)
	raft_root = rr
	var wood := _mat_c(Color(0.45, 0.31, 0.19), 0.9)
	var rope := _mat_c(Color(0.62, 0.55, 0.38), 0.9)
	for sgn in [-1.0, 1.0]:
		var fl := MeshInstance3D.new()
		var fb := BoxMesh.new()
		fb.size = Vector3(2.6, 0.34, 0.46)
		fl.mesh = fb
		fl.material_override = wood
		fl.position = Vector3(0.0, 0.0, sgn * 0.62)
		rr.add_child(fl)
	for i in range(5):
		var pl := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(2.4, 0.08, 0.24)
		pl.mesh = pb
		pl.material_override = wood
		pl.position = Vector3(0.0, 0.22, -0.6 + float(i) * 0.3)
		rr.add_child(pl)
	var mast := MeshInstance3D.new()
	var mc := CylinderMesh.new()
	mc.top_radius = 0.05
	mc.bottom_radius = 0.07
	mc.height = 2.3
	mast.mesh = mc
	mast.material_override = wood
	mast.position = Vector3(0.2, 1.35, 0.0)
	rr.add_child(mast)
	var yard := MeshInstance3D.new()
	var yb := BoxMesh.new()
	yb.size = Vector3(0.06, 0.06, 1.5)
	yard.mesh = yb
	yard.material_override = rope
	yard.position = Vector3(0.2, 2.3, 0.0)
	rr.add_child(yard)
	var sail := MeshInstance3D.new()
	var sb2 := BoxMesh.new()
	sb2.size = Vector3(0.05, 1.15, 1.4)
	sail.mesh = sb2
	var smat := _mat_c(Color(0.86, 0.82, 0.70), 0.95)
	sail.material_override = smat
	sail.position = Vector3(0.2, 1.72, 0.0)
	sail.visible = false
	rr.add_child(sail)
	raft_sail = sail
	print("TRAIL raft at ", rp)

func _trail_tick(_delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	if transmitter_pulse != null and is_instance_valid(transmitter_pulse):
		transmitter_pulse.visible = int(Time.get_ticks_msec() / 700) % 2 == 0
	var p: Vector3 = player.global_position
	for c in carvings:
		if bool(c["got"]):
			continue
		var cp: Vector3 = c["pos"]
		if Vector2(p.x - cp.x, p.z - cp.z).length() < 2.4:
			c["got"] = true
			trail_found += 1
			var g := c["glyph"] as MeshInstance3D
			if g != null and is_instance_valid(g):
				var gm := g.material_override as StandardMaterial3D
				if gm != null:
					gm.emission_energy_multiplier = 7.0
			var l := c["light"] as OmniLight3D
			if l != null and is_instance_valid(l):
				l.light_energy = 3.2
				l.omni_range = 12.0
			_say("نقش " + str(trail_found) + " من 3 - حد كان هنا قبلك", 4.5)
			if OS.has_feature("web"):
				JavaScriptBridge.eval("window.__trail=%d;" % trail_found, true)
			if trail_found >= 3 and not trail_powered:
				trail_powered = true
				_say("الثلاث نقوش ليها نفس العلامة - الفنار مستنيك", 6.0)
				if OS.has_feature("web"):
					JavaScriptBridge.eval("window.__act1='carvings';", true)
	if trail_powered and not act1_done:
		if Vector2(p.x - lighthouse_pos.x, p.z - lighthouse_pos.z).length() < 9.0:
			act1_done = true
			_say("الفنار ولّع تاني - الطوف مستنيك على الشط", 8.0)
			if raft_sail != null and is_instance_valid(raft_sail):
				raft_sail.visible = true
			if OS.has_feature("web"):
				JavaScriptBridge.eval("window.__act1='done';", true)
	if act1_done and not raft_done:
		if Vector2(p.x - raft_pos.x, p.z - raft_pos.z).length() < 7.5:
			raft_done = true
			_say("الفصل الأول خلص. الطوف جاهز - الباقي في الفصل التاني", 9.0)
			var sub := "الطوف جاهز للبحر - الفنار ولّع تاني والنقوش وصلتك للشط"
			if deaths > 0:
				sub += " - مات " + str(deaths) + " مرة"
			if hud != null:
				hud.show_end(sub)
			if OS.has_feature("web"):
				JavaScriptBridge.eval("window.__raft='done';window.__end=1;", true)

func _make_ponds() -> void:
	# fresh water inland: without these, thirst drains with no way to fix it
	var made := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed * 31 + 7
	var tries := 0
	while made < 3 and tries < 400:
		tries += 1
		var x: float = rng.randf_range(-70.0, 70.0)
		var z: float = rng.randf_range(-70.0, 70.0)
		var h: float = height_at(x, z)
		if h < 1.4 or h > 6.0:
			continue
		var ok := true
		for p in ponds:
			if Vector2(x - float(p["x"]), z - float(p["z"])).length() < 22.0:
				ok = false
				break
		if not ok:
			continue
		var cm := CylinderMesh.new()
		cm.top_radius = 3.2
		cm.bottom_radius = 3.2
		cm.height = 0.12
		var mi := MeshInstance3D.new()
		mi.mesh = cm
		mi.position = Vector3(x, h + 0.02, z)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.10, 0.42, 0.50, 0.92)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.1
		mat.emission_enabled = true
		mat.emission = Color(0.04, 0.16, 0.20)
		mi.material_override = mat
		add_child(mi)
		ponds.append({"x": x, "y": h, "z": z, "r": 3.2})
		made += 1
	print("PONDS made=", made)

func _near_pond() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	for p in ponds:
		if Vector2(player.global_position.x - float(p["x"]), player.global_position.z - float(p["z"])).length() < float(p["r"]) + 0.9:
			return true
	return false

func drink_water() -> void:
	if not _near_pond():
		_crumb("drink:far")
		return
	stats["thirst"] = minf(100.0, float(stats["thirst"]) + 45.0)
	if audio != null:
		audio.play("pickup")
	_crumb("drink")
	refresh_hud()

# --- quality ladder -----------------------------------------------------------
# One knob the player owns: auto / high / medium / low. It only changes render
# cost (3D render scale, shadows, sky reflections, fog reach). Nothing in the
# world, the controls or the gameplay changes, so a weaker phone still plays the
# same game. High is the default and the setting he already runs.
var quality := "high"
var last_sky_push := -9999
const QUALITY_LEVELS := ["auto", "high", "medium", "low"]

func quality_label(q: String) -> String:
	match q:
		"auto": return "تلقائي"
		"medium": return "متوسط"
		"low": return "منخفض"
		_: return "عالي"

func apply_quality(q: String) -> void:
	quality = q if q in QUALITY_LEVELS else "high"
	if hud != null:
		hud.set_quality(quality)
	_save_quality()
	_apply_quality_now()

func _apply_quality_now() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var e: Environment = null
	if env_node != null:
		e = env_node.environment
	_apply_tree_shadows(quality != "low" and quality != "medium")
	match quality:
		"low":
			Engine.max_fps = 30
			if e != null and e.sky != null:
				e.sky.radiance_size = Sky.RADIANCE_SIZE_32
			vp.scaling_3d_scale = 0.68
			if sun != null:
				sun.shadow_enabled = false
			if e != null:
				e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
				e.fog_depth_end = 210.0
				if e.sky != null:
					e.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		"medium":
			Engine.max_fps = 45
			if e != null and e.sky != null:
				e.sky.radiance_size = Sky.RADIANCE_SIZE_32
			vp.scaling_3d_scale = 0.84
			if sun != null:
				sun.shadow_enabled = true
				sun.directional_shadow_max_distance = 18.0
			if e != null:
				e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
				e.fog_depth_end = 260.0
		_:
			Engine.max_fps = 60
			if e != null and e.sky != null:
				e.sky.radiance_size = Sky.RADIANCE_SIZE_64
				# INCREMENTAL spreads the cubemap over several frames; REALTIME
				# re-rendered six faces every frame and that is pure heat
				e.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
			vp.scaling_3d_scale = 1.0
			if sun != null:
				sun.shadow_enabled = true
				sun.directional_shadow_max_distance = 32.0
			if e != null:
				e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
				e.fog_depth_end = 320.0

func _apply_tree_shadows(on: bool) -> void:
	for e in tree_lod:
		if not (e is Dictionary) or not e.has("mmi"):
			continue
		var mm: MultiMeshInstance3D = e["mmi"]
		if mm != null and is_instance_valid(mm):
			mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _quality_path() -> String:
	return "user://settings.cfg"

func _save_quality() -> void:
	var cf := ConfigFile.new()
	cf.set_value("video", "quality", quality)
	cf.save(_quality_path())

func _load_quality() -> String:
	var cf := ConfigFile.new()
	if cf.load(_quality_path()) == OK:
		return str(cf.get_value("video", "quality", "high"))
	return "high"

# auto: start at high, watch the first seconds of play, and step down only if the
# device cannot hold the frames. The choice is stored, so it settles once.
var _auto_probe_frames := 0
var _auto_probe_time := 0.0
var _auto_done := false

func _auto_quality_tick(delta: float) -> void:
	if quality != "auto" or _auto_done:
		return
	_auto_probe_time += delta
	_auto_probe_frames += 1
	if _auto_probe_time < 3.5:
		return
	var fps := float(_auto_probe_frames) / maxf(_auto_probe_time, 0.001)
	_auto_done = true
	print("AUTOQUALITY fps=", "%.1f" % fps)
	if fps < 26.0:
		quality = "low"
		_apply_quality_now()
	elif fps < 45.0:
		quality = "medium"
		_apply_quality_now()

func _make_env() -> void:
	env_node = WorldEnvironment.new()
	var e := Environment.new()
	# Real sky: a Sky resource driven by our own sky shader, so dawn, dusk, the
	# moon and the stars all come from one place, and ambient light and water
	# reflections are read from the same sky the world sits under.
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://sky.gdshader")
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	sky_mat = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	# The sky still draws as the background, but ambient light and reflections no
	# longer come from a radiance cubemap: that cubemap was re-rendered into a
	# texture every frame for a value we already know, and it was the most
	# expensive thing in the frame. Ambient is computed from the sun height.
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.42, 0.52, 0.66)
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.ambient_light_energy = 0.38
	e.fog_enabled = true
	e.fog_light_color = Color(0.72, 0.83, 0.92)
	e.fog_depth_begin = 120.0
	e.fog_depth_end = 320.0
	e.fog_sky_affect = 0.0
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 0.88
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.04
	e.adjustment_contrast = 1.06
	env_node.environment = e
	add_child(env_node)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	# One split over a shorter distance. With two splits every nearby caster is
	# drawn once per split: measured at the fixed benchmark view that was 66 draw
	# calls and 132,183 triangles, more than half the frame. One split over 24 m
	# keeps shadows on the player and the trees around him and costs a third less.
	sun.directional_shadow_max_distance = 24.0
	sun.light_energy = 1.6
	sun.shadow_bias = 0.03
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_blend_splits = false
	add_child(sun)
	# a soft light from straight above so the ground never goes black while the
	# sky is still bright; it carries the dusk warmth instead of the sun
	fill = DirectionalLight3D.new()
	fill.shadow_enabled = false
	fill.rotation = Vector3(deg_to_rad(-62.0), deg_to_rad(20.0), 0.0)
	fill.light_energy = 0.2
	fill.light_color = Color(1.0, 0.94, 0.86)
	add_child(fill)
	_update_sky()
	var q0 := _load_quality()
	if OS.has_feature("web"):
		var qs := str(JavaScriptBridge.eval("location.search", true))
		var i := qs.find("q=")
		if i >= 0:
			var v := qs.substr(i + 2)
			var j := v.find("&")
			if j >= 0:
				v = v.substr(0, j)
			if v in QUALITY_LEVELS:
				q0 = v
	quality = q0
	_apply_quality_now()
	if audio != null:
		audio.set_night(day_time < 0.22 or day_time > 0.78)

func _update_sky() -> void:
	var ang := (day_time - 0.25) * TAU
	sun.rotation = Vector3(-ang, deg_to_rad(35.0), 0.0)
	var elev: float = sin(ang)
	sun_up = elev > 0.0
	var light_f := clampf(elev * 1.25 + 0.34, 0.0, 1.0)
	sun.light_energy = maxf(light_f * 1.05, 0.30)
	sun.light_color = Color(0.62, 0.72, 0.95).lerp(Color(1.0, 0.96, 0.86), clampf(light_f * 1.6, 0.0, 1.0))
	sun.visible = true
	if fill != null:
		fill.light_energy = 0.16 + light_f * 0.22
		fill.light_color = Color(1.0, 0.80, 0.62).lerp(Color(0.90, 0.94, 1.0), clampf(light_f * 1.8, 0.0, 1.0))
	var e := env_node.environment
	e.ambient_light_energy = 0.34 + light_f * 0.46
	# same sky-tinted ambient the cubemap used to give, for free
	e.ambient_light_color = Color(0.06, 0.09, 0.17).lerp(Color(0.56, 0.68, 0.84), light_f)
	var night := Color(0.05, 0.08, 0.15)
	var dayc := Color(0.52, 0.66, 0.80)
	e.fog_light_color = night.lerp(dayc, light_f)
	if sky_mat:
		e.fog_light_color = e.fog_light_color.lerp(Color(0.52, 0.66, 0.80) if light_f > 0.3 else Color(0.06, 0.09, 0.17), 0.5)
	var sky_ms := Time.get_ticks_msec()
	if sky_mat and sky_ms - last_sky_push > 250:
		last_sky_push = sky_ms
		# float-only uniforms: every colour is computed inside the shader
		var dayness: float = clampf(elev * 5.0 + 0.10, 0.0, 1.0)
		var dusk: float = clampf(1.0 - absf(elev) * 5.0, 0.0, 1.0)
		sky_mat.set_shader_parameter("sun_elev", elev)
		sky_mat.set_shader_parameter("dayness", dayness)
		sky_mat.set_shader_parameter("duskness", dusk)
		sky_mat.set_shader_parameter("sun_glow", clampf(dayness + dusk * 0.6, 0.0, 1.0))
		sky_mat.set_shader_parameter("moon_vis", clampf(-elev * 2.2, 0.0, 1.0))
		sky_mat.set_shader_parameter("star_amount", clampf(-elev * 3.0 - 0.02, 0.0, 1.0))
		sky_mat.set_shader_parameter("cloud_cover", 0.42)
		sky_mat.set_shader_parameter("clouds_on", 1.0)
	if water:
		var wm := water.material_override as StandardMaterial3D
		wm.albedo_color = Color(0.03, 0.09, 0.18, 0.94).lerp(Color(0.06, 0.24, 0.44, 0.94), light_f)
	if lighthouse_beam != null and is_instance_valid(lighthouse_beam):
		var nf2: float = clampf(-elev * 3.2 - 0.05, 0.0, 1.0)
		lighthouse_beam.rotation.y = float(Time.get_ticks_msec()) / 1000.0 * 0.9
		var spot2 := lighthouse_beam.get_child(0) as SpotLight3D
		if spot2 != null:
			spot2.light_energy = 2.6 if trail_powered else 2.6 * nf2
		if lighthouse_light != null and is_instance_valid(lighthouse_light):
			lighthouse_light.light_energy = 2.0 if trail_powered else 2.0 * nf2
		if lighthouse_glass != null:
			lighthouse_glass.emission_energy_multiplier = 6.0 if trail_powered else 0.5

func _scatter_positions(count: int, hmin: float, hmax: float) -> Array:
	var out := []
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed * 7 + 13
	var tries := 0
	while out.size() < count and tries < count * 30:
		tries += 1
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * HALF * 0.86
		var x := cos(a) * r
		var z := sin(a) * r
		var h := height_at(x, z)
		if h < hmin or h > hmax:
			continue
		var ok := true
		for p in out:
			if Vector2(p.x - x, p.z - z).length() < 3.0:
				ok = false
				break
		if ok:
			out.append(Vector3(x, h, z))
	return out

func _multimesh(mesh: Mesh, xs: Array, col_a: Color, col_b: Color, scl: float, tex_name: String = "", uv: Vector3 = Vector3.ONE, rough: float = 0.95) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xs.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + xs.size()
	for i in range(xs.size()):
		var p: Vector3 = xs[i]
		var s := scl * (0.8 + rng.randf() * 0.6)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * (0.9 + rng.randf() * 0.3), s))
		mm.set_instance_transform(i, Transform3D(b, p))
		mm.set_instance_color(i, col_a.lerp(col_b, rng.randf()))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var m: StandardMaterial3D
	if tex_name != "":
		m = _pbr(tex_name, uv, Color(1, 1, 1), rough)
		m.vertex_color_use_as_albedo = true
	else:
		m = StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = rough
	mmi.material_override = m
	add_child(mmi)
	return mmi

func _collect_meshes(n: Node, xf: Transform3D, out: Array) -> void:
	var cur := xf
	if n is Node3D:
		cur = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			out.append({"mesh": mi.mesh, "mat": mi.get_active_material(0), "xf": cur})
	for c in n.get_children():
		_collect_meshes(c, cur, out)

func _tree_model(path: String) -> Array:
	if not ResourceLoader.exists(path):
		return []
	var ps := load(path) as PackedScene
	if ps == null:
		return []
	var inst := ps.instantiate()
	var out: Array = []
	_collect_meshes(inst, Transform3D(), out)
	inst.free()
	return out

var tree_lod: Array = []
var tree_far: Array = []   # cheap silhouettes for trees past TREE_LOD_NEAR
var lod_hidden := {}   # "<mmi id>:<instance idx>" -> true, chopped trees that must stay hidden
const TREE_LOD_DIST := 58.0
const TREE_LOD_NEAR := 34.0   # inside this a tree draws its full model

func _multimesh_mat(mesh: Mesh, mat: Material, xs: Array, base: Transform3D, scl: float, cast_shadow: bool = true) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xs.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + xs.size() * 13 + 5
	var xf_list: Array = []
	for i in range(xs.size()):
		var p: Vector3 = xs[i]
		var s := scl * (0.85 + rng.randf() * 0.45)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * (0.92 + rng.randf() * 0.18), s))
		xf_list.append(Transform3D(b, p) * base)
		mm.set_instance_transform(i, xf_list[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# no material_override: the model's own per-surface materials carry bark and leaf textures
	add_child(mmi)
	tree_lod.append({"mmi": mmi, "xfs": xf_list, "n": xs.size()})
	return mmi

func _multimesh_xf(mesh: Mesh, xfs: Array, tex_name: String, uv: Vector3, rough: float, ca: Color, cb: Color) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + xfs.size() * 7 + 3
	for i in range(xfs.size()):
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_color(i, ca.lerp(cb, rng.randf()))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var m: StandardMaterial3D = _pbr(tex_name, uv, Color(1, 1, 1), rough)
	m.vertex_color_use_as_albedo = true
	mmi.material_override = m
	# small scattered props cost fill for nothing once they are a dot on screen
	mmi.visibility_range_end = 95.0
	mmi.visibility_range_end_margin = 12.0
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(mmi)
	return mmi

func _bind_parts(parts: Dictionary, gidx: Array, mmi: MultiMeshInstance3D) -> void:
	for j in range(gidx.size()):
		var gi: int = gidx[j]
		parts[gi].append([mmi, j])

func _make_far_islands() -> void:
	# depth cues on the horizon: real silhouettes in the haze instead of an empty
	# fog line, so the sea reads as water with somewhere beyond it
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 4242
	var made := 0
	var nearest := 9999.0
	for i in range(6):
		var ang: float = TAU * float(i) / 6.0 + rng2.randf_range(-0.35, 0.35)
		var dist: float = rng2.randf_range(200.0, 320.0)
		var c := Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
		var hill_n: int = 3 + (i % 3)
		var base_h: float = rng2.randf_range(26.0, 44.0)
		var root := Node3D.new()
		root.name = "FarIsland%d" % i
		root.position = c
		add_child(root)
		for h2 in range(hill_n):
			var mi := MeshInstance3D.new()
			var sm := SphereMesh.new()
			var wide: float = rng2.randf_range(38.0, 70.0)
			sm.radius = wide
			sm.height = wide * rng2.randf_range(0.55, 0.9)
			mi.mesh = sm
			var off := Vector3(rng2.randf_range(-40.0, 40.0), base_h * rng2.randf_range(-0.15, 0.05), rng2.randf_range(-40.0, 40.0))
			mi.position = off
			var mat := StandardMaterial3D.new()
			var shade: float = rng2.randf_range(0.10, 0.20)
			mat.albedo_color = Color(0.06 + shade * 0.4, 0.13 + shade * 0.7, 0.10 + shade * 0.5)
			mat.roughness = 1.0
			mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			mat.disable_receive_shadows = true
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
			made += 1
		var d2: float = c.length()
		if d2 < nearest:
			nearest = d2
	print("FAR_ISLANDS meshes=", made, " nearest=", snappedf(nearest, 0.1))


func _eyetest() -> void:
	testing_run = true
	day_time = 0.92
	await get_tree().create_timer(0.8).timeout
	var base := Vector3(0.0, 0.0, 0.0)
	var g := 0
	while height_at(base.x, base.z) < 1.5 and g < 60:
		base = Vector3(0.0, 0.0, 10.0 - float(g) * 0.5)
		g += 1
	var wolf := _animal_rig("wolf")
	wolf.position = Vector3(base.x, height_at(base.x, base.z), base.z)
	wolf.rotation.y = PI
	add_child(wolf)
	var cam2 := Camera3D.new()
	cam2.fov = 62.0
	cam2.far = 200.0
	add_child(cam2)
	cam2.global_position = Vector3(base.x, height_at(base.x, base.z) + 1.15, base.z + 2.6)
	cam2.look_at(Vector3(base.x, height_at(base.x, base.z) + 0.85, base.z), Vector3.UP)
	cam2.make_current()
	await get_tree().create_timer(0.7).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/eyeshine.png")
	print("EYETEST wolf at ", wolf.position, " cam ", cam2.global_position)
	get_tree().quit()


func _predtest() -> void:
	testing_run = true
	_pred_debug = false
	day_time = 0.82
	await get_tree().create_timer(0.8).timeout
	var cam2 := Camera3D.new()
	cam2.fov = 62.0
	cam2.far = 600.0
	add_child(cam2)
	var w0: Dictionary = {}
	for a in animals:
		if bool(a.get("predator", false)):
			w0 = a
			break
	if w0.is_empty():
		print("PREDTEST no prowler")
		get_tree().quit()
		return
	var wp: Vector3 = w0["pos"]
	# stand him on land near the prowler, not in the sea
	var to_c := Vector3(-wp.x, 0.0, -wp.z)
	if to_c.length() < 1.0:
		to_c = Vector3(1.0, 0.0, 0.0)
	to_c = to_c.normalized()
	var spot: Vector3 = wp + to_c * 16.0
	var guard := 0
	while height_at(spot.x, spot.z) < 1.2 and guard < 40:
		spot = wp + to_c * (16.0 - float(guard) * 0.3)
		guard += 1
	player.global_position = Vector3(spot.x, height_at(spot.x, spot.z) + 1.0, spot.z)
	print("PREDTEST stand=", player.global_position, " wolf=", wp)
	await get_tree().create_timer(4.0).timeout
	var pp: Vector3 = player.global_position
	var d0: float = Vector2(float(w0["pos"].x) - pp.x, float(w0["pos"].z) - pp.z).length()
	print("PREDTEST_A nofire_dist=", snappedf(d0, 0.1))
	var cam_l := OmniLight3D.new()
	cam_l.light_energy = 3.2
	cam_l.omni_range = 22.0
	cam_l.light_color = Color(0.85, 0.90, 1.0)
	cam2.add_child(cam_l)
	cam_l.position = Vector3(0.0, 0.6, 0.0)
	cam2.global_position = pp + Vector3(0.0, 1.7, 0.0)
	cam2.look_at(Vector3(float(w0["pos"].x), height_at(float(w0["pos"].x), float(w0["pos"].z)) + 0.8, float(w0["pos"].z)), Vector3.UP)
	cam2.make_current()
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/prowler_night.png")
	print("SHOT1 saved")
	# stage two: a fire beside him, lit so the prowler is visible
	_pred_test_fire = pp + Vector3(1.2, 0.0, 0.0)
	var fl := OmniLight3D.new()
	fl.light_energy = 2.4
	fl.omni_range = 14.0
	fl.light_color = Color(1.0, 0.62, 0.28)
	fl.position = _pred_test_fire + Vector3(0.0, 0.7, 0.0)
	add_child(fl)
	await get_tree().create_timer(3.5).timeout
	var pp2: Vector3 = player.global_position
	var d1: float = Vector2(float(w0["pos"].x) - pp2.x, float(w0["pos"].z) - pp2.z).length()
	var df1: float = Vector2(float(w0["pos"].x) - float(_pred_test_fire.x), float(w0["pos"].z) - float(_pred_test_fire.z)).length()
	print("PREDTEST_B fire_dist=", snappedf(d1, 0.1), " to_fire=", snappedf(df1, 0.1))
	cam2.global_position = pp2 + Vector3(0.0, 1.7, 0.0)
	cam2.look_at(Vector3(float(w0["pos"].x), height_at(float(w0["pos"].x), float(w0["pos"].z)) + 0.8, float(w0["pos"].z)), Vector3.UP)
	cam2.make_current()
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/prowler_fire.png")
	print("SHOT2 saved")
	get_tree().quit()


func _farshot() -> void:
	testing_run = true
	await get_tree().create_timer(1.0).timeout
	var cam2 := Camera3D.new()
	cam2.fov = 62.0
	cam2.far = 900.0
	add_child(cam2)
	var target := Vector3.ZERO
	var best := 99999.0
	for ch in get_children():
		if String(ch.name).begins_with("FarIsland"):
			var d: float = ch.position.length()
			if d < best:
				best = d
				target = ch.position
	var eye := Vector3(0.0, height_at(0.0, 0.0) + 12.0, 0.0)
	cam2.global_position = eye
	cam2.look_at(Vector3(target.x, 8.0, target.z), Vector3.UP)
	cam2.make_current()
	print("FARSHOT target=", target, " dist=", snappedf(best, 0.1))
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/far_islands.png")
	print("SHOT_SAVED /downloads/far_islands.png")
	get_tree().quit()


func _make_scatter() -> void:
	var trees := _scatter_positions(95, 1.2, 8.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 31
	# species: 0 broadleaf, 1 fir, 2 palm, 3 dead snag
	var sp_pos: Array = [[], [], [], [], [], []]
	var sp_gidx: Array = [[], [], [], [], [], []]
	var sp_of: Array = []
	for i in range(trees.size()):
		var r := rng.randf()
		var sp := 0
		if r < 0.24:
			sp = 0
		elif r < 0.46:
			sp = 1
		elif r < 0.64:
			sp = 2
		elif r < 0.80:
			sp = 3
		elif r < 0.92:
			sp = 4
		else:
			sp = 5
		sp_pos[sp].append(trees[i])
		sp_gidx[sp].append(i)
		sp_of.append(sp)
	var parts := {}
	for i in range(trees.size()):
		parts[i] = []
	var tree_tint := Color(0.98, 0.96, 0.92)

	var species_models := ["res://assets/trees/Pine_1.gltf", "res://assets/trees/CommonTree_1.gltf",
		"res://assets/trees/Birch_1.gltf", "res://assets/trees/DeadTree_1.gltf",
		"res://assets/trees/TwistedTree_1.gltf", "res://assets/trees/GiantPine_1.gltf"]
	var species_scale := [1.0, 1.0, 1.05, 0.95, 1.0, 1.15]
	for sp_i in range(mini(species_models.size(), sp_pos.size())):
		var plist: Array = sp_pos[sp_i]
		if plist.size() == 0:
			continue
		var parts_list := _tree_model(species_models[sp_i])
		if parts_list.size() == 0:
			continue
		for pm in parts_list:
			var sm := pm["mat"] as StandardMaterial3D
			var is_leaf := sm != null and sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
			var mmi := _multimesh_mat(pm["mesh"], pm["mat"], plist, pm["xf"], species_scale[sp_i], false)
			_bind_parts(parts, sp_gidx[sp_i], mmi)
		# past TREE_LOD_NEAR the whole tree becomes one cone: a full model is
		# hundreds of triangles per part, this is a dozen, and at 35 m in the
		# fog it reads the same. Instances start hidden and are switched by
		# _update_tree_lod as the player moves.
		var sc: float = species_scale[sp_i]
		var cm := CylinderMesh.new()
		cm.radial_segments = 6
		cm.rings = 1
		cm.height = 6.4 * sc
		cm.top_radius = 0.18
		cm.bottom_radius = 1.7 * sc
		var fm := StandardMaterial3D.new()
		fm.albedo_color = Color(0.36, 0.29, 0.20) if sp_i == 3 else Color(0.15, 0.27, 0.14)
		fm.roughness = 0.95
		var fmmi := _multimesh_mat(cm, fm, plist, Transform3D(Basis(), Vector3(0.0, 3.2 * sc, 0.0)), sc, false)
		var fe: Dictionary = tree_lod[tree_lod.size() - 1]
		tree_lod.pop_back()
		var fxs: Array = fe["xfs"]
		var fmm := fmmi.multimesh
		for fi in range(fxs.size()):
			fmm.set_instance_transform(fi, Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), (fxs[fi] as Transform3D).origin))
		tree_far.append(fe)

	# --- rocks
	var rocks_all := _scatter_positions(45, 0.8, 9.0)
	var rocks: Array = []
	for rp0 in rocks_all:
		var clear := true
		for tp0 in trees:
			if Vector2(rp0.x - tp0.x, rp0.z - tp0.z).length() < 2.4:
				clear = false
				break
		if clear:
			rocks.append(rp0)
	var rock := SphereMesh.new()
	rock.radius = 0.8
	rock.height = 1.0
	rock.radial_segments = 6
	rock.rings = 3
	var rm := _multimesh(rock, rocks, Color(1.0, 1.0, 1.0), Color(0.72, 0.72, 0.70), 1.0, "rock_face_03", Vector3(1.4, 1.4, 1.4), 0.95)
	rm.position.y = 0.3
	mm_rock = rm
	tree_nodes = []
	var trunk_rad := [0.30, 0.34, 0.26, 0.24, 0.28, 0.46]
	for i in range(trees.size()):
		var tp: Vector3 = trees[i]
		var spx: int = int(sp_of[i]) if i < sp_of.size() else 0
		var rr: float = float(trunk_rad[spx]) * float(species_scale[spx])
		var csc: float = float(species_scale[spx])
		tree_nodes.append({"pos": tp, "hp": 3, "alive": true, "inst": i, "parts": parts[i], "rad": rr,
			"cr": 1.7 * csc, "top": tp.y + 6.4 * csc})
	rock_nodes = []
	for i in range(rocks.size()):
		var rp: Vector3 = rocks[i]
		rock_nodes.append({"pos": rp, "hp": 4, "alive": true, "inst": i})
	# --- berry bushes: food you can find without planting anything
	var berry_leaf := _mat_c(Color(0.20, 0.46, 0.18), 0.9)
	var berry_red := _mat_c(Color(0.80, 0.16, 0.18), 0.55)
	var bspots := _scatter_positions(90, 0.8, 9.0)
	berry_nodes = []
	for bp in bspots:
		var clear2 := true
		for tp2 in trees:
			if Vector2(bp.x - tp2.x, bp.z - tp2.z).length() < 1.9:
				clear2 = false
				break
		if not clear2:
			continue
		var clear3 := true
		for rp3 in rocks:
			if Vector2(bp.x - rp3.x, bp.z - rp3.z).length() < 2.0:
				clear3 = false
				break
		if not clear3:
			continue
		for bq in berry_nodes:
			if Vector2(bp.x - bq["pos"].x, bp.z - bq["pos"].z).length() < 4.0:
				clear3 = false
				break
		if not clear3:
			continue
		if berry_nodes.size() >= 18:
			continue
		var bn := Node3D.new()
		bn.position = Vector3(bp.x, height_at(bp.x, bp.z), bp.z)
		add_child(bn)
		# a lumpy cluster of leaves, not one smooth ball: five blobs in a ring and
		# one on top, then the berries sit proud of the foliage where you can see them
		for k2 in range(5):
			var blob := MeshInstance3D.new()
			var bs := SphereMesh.new()
			bs.radius = 0.30
			bs.height = 0.44
			blob.mesh = bs
			blob.material_override = berry_leaf
			var ang0 := float(k2) * TAU / 5.0
			blob.position = Vector3(cos(ang0) * 0.30, 0.34, sin(ang0) * 0.30)
			bn.add_child(blob)
		var cap := MeshInstance3D.new()
		var cs2 := SphereMesh.new()
		cs2.radius = 0.26
		cs2.height = 0.38
		cap.mesh = cs2
		cap.material_override = berry_leaf
		cap.position = Vector3(0.0, 0.56, 0.0)
		bn.add_child(cap)
		var bpts: Array = []
		for k3 in range(5):
			var berry := MeshInstance3D.new()
			var bm2 := SphereMesh.new()
			bm2.radius = 0.095
			bm2.height = 0.19
			berry.mesh = bm2
			berry.material_override = berry_red
			var ang2 := float(k3) * TAU / 5.0 + 0.3
			berry.position = Vector3(cos(ang2) * 0.22, 0.78, sin(ang2) * 0.22)
			bn.add_child(berry)
			bpts.append(berry)
		berry_nodes.append({"pos": bn.position, "node": bn, "left": 5, "cool": 0.0, "berries": bpts})
	print("BERRIES ", berry_nodes.size())

# ---- Act I: the shore --------------------------------------------------
# He wakes on the sand next to what is left of the boat, and a slow pulse of
# light marks the spot so a friend joining later can find him from inland.
func _make_shore_camp() -> void:
	var spot := Vector3.ZERO
	var found := false
	for a in range(48):
		var ang := TAU * float(a) / 48.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		for r in range(40, 74):
			var x := dir.x * float(r)
			var z := dir.z * float(r)
			var h := height_at(x, z)
			if h < 0.55:
				# one step back inland so he stands on sand, not in water
				var bx := dir.x * float(r - 3)
				var bz := dir.z * float(r - 3)
				spot = Vector3(bx, height_at(bx, bz), bz)
				found = true
				break
		if found:
			break
	if not found:
		return
	shore_pos = spot + Vector3(0.0, 0.2, 0.0)
	# wreck: planks and a crate, half buried
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.36, 0.25, 0.15)
	wood.roughness = 0.95
	for i in range(5):
		var pl := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2.6 - float(i) * 0.25, 0.16, 0.42)
		pl.mesh = bm
		pl.material_override = wood
		var off := Vector3(-1.4 + float(i) * 0.7, 0.0, -2.2 + float(i) * 0.55)
		# each plank sits on the ground under itself, not on the camp centre: the
		# beach slopes and the first version buried them
		pl.position = Vector3(spot.x + off.x, height_at(spot.x + off.x, spot.z + off.z) + 0.18 + float(i) * 0.06, spot.z + off.z)
		pl.rotation = Vector3(0.0, float(i) * 0.5 - 0.4, 0.06 * float(i) - 0.1)
		add_child(pl)
	var crate := MeshInstance3D.new()
	var cb := BoxMesh.new()
	cb.size = Vector3(0.9, 0.7, 0.9)
	crate.mesh = cb
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.40, 0.27, 0.16)
	cmat.roughness = 0.9
	crate.material_override = cmat
	crate.position = Vector3(spot.x + 0.3, height_at(spot.x + 0.3, spot.z + 2.3) + 0.35, spot.z + 2.3)
	crate.rotation = Vector3(0.0, 0.6, 0.0)
	add_child(crate)
	# the beacon: a proper signal fire on a post, not a slab of light. A wood
	# post, an iron basket, a flame, and a warm lamp that lights the sand.
	var bwood := StandardMaterial3D.new()
	bwood.albedo_color = Color(0.26, 0.18, 0.11)
	bwood.roughness = 0.95
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.09
	pm.bottom_radius = 0.13
	pm.height = 2.6
	post.mesh = pm
	post.material_override = bwood
	var gy := height_at(spot.x, spot.z)
	post.position = Vector3(spot.x, gy + 1.3, spot.z)
	add_child(post)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.24, 0.22, 0.20)
	iron.roughness = 0.8
	var basket := MeshInstance3D.new()
	var bkm := CylinderMesh.new()
	bkm.top_radius = 0.42
	bkm.bottom_radius = 0.30
	bkm.height = 0.34
	basket.mesh = bkm
	basket.material_override = iron
	basket.position = Vector3(spot.x, gy + 2.72, spot.z)
	add_child(basket)
	beacon = MeshInstance3D.new()
	# a flame, not a ball: a tapered cone standing in the basket
	var fsm := CylinderMesh.new()
	fsm.top_radius = 0.02
	fsm.bottom_radius = 0.30
	fsm.height = 0.95
	beacon.mesh = fsm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(1.0, 0.52, 0.16)
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.42, 0.10)
	bmat.emission_energy_multiplier = 4.0
	beacon.material_override = bmat
	beacon.position = Vector3(spot.x, gy + 3.36, spot.z)
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beacon)
	# hot core inside the flame so it is not one flat ball of colour
	var core := MeshInstance3D.new()
	var csm := CylinderMesh.new()
	csm.top_radius = 0.01
	csm.bottom_radius = 0.16
	csm.height = 0.55
	core.mesh = csm
	var kmat := StandardMaterial3D.new()
	kmat.albedo_color = Color(1.0, 0.90, 0.55)
	kmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	kmat.emission_enabled = true
	kmat.emission = Color(1.0, 0.85, 0.45)
	kmat.emission_energy_multiplier = 6.0
	core.material_override = kmat
	core.position = Vector3(spot.x, gy + 3.22, spot.z)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core)
	var bl := OmniLight3D.new()
	bl.light_color = Color(1.0, 0.70, 0.38)
	bl.light_energy = 3.4
	bl.omni_range = 14.0
	bl.shadow_enabled = false
	bl.position = Vector3(spot.x, gy + 2.9, spot.z)
	add_child(bl)
	# first camp tier: a fire pit and a lean-to, so the beach reads as a camp
	# and not just a wreck. Everything sits on its own ground height.
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.30, 0.30, 0.31)
	stone.roughness = 0.95
	var fx := spot.x - 0.6
	var fz := spot.z + 0.9
	for i in range(8):
		var sang := TAU * float(i) / 8.0
		var sx := fx + cos(sang) * 0.62
		var sz := fz + sin(sang) * 0.62
		var stn := _camp_box(Vector3(0.30, 0.26, 0.30), stone, sang)
		stn.position = Vector3(sx, height_at(sx, sz) + 0.12, sz)
		add_child(stn)
	var fgy := height_at(fx, fz)
	var ash := _camp_box(Vector3(0.92, 0.10, 0.92), stone, 0.3)
	ash.position = Vector3(fx, fgy + 0.05, fz)
	add_child(ash)
	var cflame := MeshInstance3D.new()
	var cfm := CylinderMesh.new()
	cfm.top_radius = 0.02
	cfm.bottom_radius = 0.18
	cfm.height = 0.55
	cflame.mesh = cfm
	var cfmat := StandardMaterial3D.new()
	cfmat.albedo_color = Color(1.0, 0.55, 0.18)
	cfmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cfmat.emission_enabled = true
	cfmat.emission = Color(1.0, 0.45, 0.12)
	cfmat.emission_energy_multiplier = 3.0
	cflame.material_override = cfmat
	cflame.position = Vector3(fx, fgy + 0.30, fz)
	add_child(cflame)
	var fcl := OmniLight3D.new()
	fcl.light_color = Color(1.0, 0.62, 0.30)
	fcl.light_energy = 1.8
	fcl.omni_range = 7.0
	fcl.shadow_enabled = false
	fcl.position = Vector3(fx, fgy + 0.5, fz)
	add_child(fcl)
	# lean-to: two thick posts, a cross beam, a roof that comes down to the
	# sand at the back, and a plank windbreak on the seaward side
	var lx := spot.x + 0.4
	var lz := spot.z + 4.4
	var lg := height_at(lx, lz)
	var p1 := _camp_box(Vector3(0.22, 2.30, 0.22), bwood, 0.0)
	p1.position = Vector3(lx - 0.95, lg + 1.15, lz - 1.05)
	add_child(p1)
	var p2 := _camp_box(Vector3(0.22, 2.30, 0.22), bwood, 0.0)
	p2.position = Vector3(lx + 0.95, lg + 1.15, lz - 1.05)
	add_child(p2)
	var beam := _camp_box(Vector3(2.30, 0.18, 0.18), bwood, 0.0)
	beam.position = Vector3(lx, lg + 2.20, lz - 1.05)
	add_child(beam)
	var rslope := deg_to_rad(38.0)
	for i in range(5):
		var rp := _camp_box(Vector3(0.44, 0.12, 3.10), bwood, 0.0)
		rp.position = Vector3(lx - 1.00 + float(i) * 0.50, lg + 1.22, lz + 0.12)
		rp.rotation = Vector3(rslope, 0.0, 0.0)
		add_child(rp)
	var wind := _camp_box(Vector3(0.12, 1.60, 2.30), bwood, 0.0)
	wind.position = Vector3(lx + 1.12, lg + 0.80, lz + 0.05)
	add_child(wind)

	# camp tier 2: the reinforced cabin. A floor, three log walls and a front
	# wall with a doorway facing the camp, plank courses and a window on the
	# wall the player actually walks up to, under a gable roof.
	var cx := spot.x - 1.5
	var cz := spot.z - 3.8
	var cg := height_at(cx, cz)
	var roofmat := StandardMaterial3D.new()
	roofmat.albedo_color = Color(0.20, 0.15, 0.10)
	roofmat.roughness = 0.95
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.06, 0.05, 0.05)
	dark.roughness = 1.0
	var fl := _camp_box(Vector3(4.2, 0.20, 3.6), bwood, 0.0)
	fl.position = Vector3(cx, cg + 0.10, cz)
	add_child(fl)
	var back := _camp_box(Vector3(0.20, 2.40, 3.4), bwood, 0.0)
	back.position = Vector3(cx - 2.0, cg + 1.30, cz)
	add_child(back)
	var sidea := _camp_box(Vector3(4.0, 2.40, 0.20), bwood, 0.0)
	sidea.position = Vector3(cx, cg + 1.30, cz - 1.7)
	add_child(sidea)
	# the +X wall is solid; the doorway is in the +Z wall, facing the camp
	var front := _camp_box(Vector3(0.20, 2.40, 3.4), bwood, 0.0)
	front.position = Vector3(cx + 2.0, cg + 1.30, cz)
	add_child(front)
	var doorw := 1.00
	var wallz := cz + 1.70
	var leftw := 1.55
	var rightw := 4.0 - doorw - leftw
	var dl := _camp_box(Vector3(leftw, 2.40, 0.20), bwood, 0.0)
	dl.position = Vector3(cx - 2.0 + leftw * 0.5, cg + 1.30, wallz)
	add_child(dl)
	var dr := _camp_box(Vector3(rightw, 2.40, 0.20), bwood, 0.0)
	dr.position = Vector3(cx + 2.0 - rightw * 0.5, cg + 1.30, wallz)
	add_child(dr)
	var dlintel := _camp_box(Vector3(doorw, 0.50, 0.20), bwood, 0.0)
	dlintel.position = Vector3(cx - 2.0 + leftw + doorw * 0.5, cg + 2.15, wallz)
	add_child(dlintel)
	# plank courses across that wall so it is not one flat slab
	for i in range(3):
		var course := _camp_box(Vector3(4.05, 0.07, 0.24), dark, 0.0)
		course.position = Vector3(cx, cg + 0.55 + float(i) * 0.60, wallz)
		add_child(course)
	# a window with a dark opening and two bars, on the wide side of the wall
	var win := _camp_box(Vector3(0.85, 0.75, 0.10), dark, 0.0)
	win.position = Vector3(cx + 1.25, cg + 1.62, wallz + 0.06)
	add_child(win)
	var bar1 := _camp_box(Vector3(0.06, 0.75, 0.14), bwood, 0.0)
	bar1.position = Vector3(cx + 1.25, cg + 1.62, wallz + 0.09)
	add_child(bar1)
	var bar2 := _camp_box(Vector3(0.85, 0.06, 0.14), bwood, 0.0)
	bar2.position = Vector3(cx + 1.25, cg + 1.62, wallz + 0.09)
	add_child(bar2)
	var rg := deg_to_rad(16.0)
	var roofa := _camp_box(Vector3(2.40, 0.16, 3.70), roofmat, 0.0)
	roofa.position = Vector3(cx + 1.05, cg + 2.70, cz)
	roofa.rotation = Vector3(0.0, 0.0, -rg)
	add_child(roofa)
	var roofb := _camp_box(Vector3(2.40, 0.16, 3.70), roofmat, 0.0)
	roofb.position = Vector3(cx - 1.05, cg + 2.70, cz)
	roofb.rotation = Vector3(0.0, 0.0, rg)
	add_child(roofb)
	# camp tier 3: a workshop bench and a farm plot, behind the cabin and
	# beyond the lean-to, so the camp grows inland as the tiers unlock
	var soil := StandardMaterial3D.new()
	soil.albedo_color = Color(0.24, 0.17, 0.11)
	soil.roughness = 1.0
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color(0.28, 0.55, 0.22)
	leaf.roughness = 0.9
	var wx := spot.x - 2.0
	var wz := spot.z - 7.5
	var wg := height_at(wx, wz)
	var top := _camp_box(Vector3(2.0, 0.14, 0.9), bwood, 0.0)
	top.position = Vector3(wx, wg + 0.92, wz)
	add_child(top)
	for lx2 in [-0.85, 0.85]:
		for lz2 in [-0.35, 0.35]:
			var leg := _camp_box(Vector3(0.12, 0.92, 0.12), bwood, 0.0)
			leg.position = Vector3(wx + lx2, wg + 0.46, wz + lz2)
			add_child(leg)
	var vice := _camp_box(Vector3(0.26, 0.20, 0.30), iron, 0.0)
	vice.position = Vector3(wx + 0.72, wg + 1.08, wz + 0.10)
	add_child(vice)
	var anvil := _camp_box(Vector3(0.44, 0.26, 0.24), iron, 0.0)
	anvil.position = Vector3(wx - 0.70, wg + 1.12, wz - 0.05)
	add_child(anvil)
	# tool rack behind the bench
	for rx in [-0.8, 0.8]:
		var rpost := _camp_box(Vector3(0.10, 1.70, 0.10), bwood, 0.0)
		rpost.position = Vector3(wx + rx, wg + 0.85, wz - 0.75)
		add_child(rpost)
	var rbar := _camp_box(Vector3(1.80, 0.10, 0.10), bwood, 0.0)
	rbar.position = Vector3(wx, wg + 1.62, wz - 0.75)
	add_child(rbar)
	# farm plot with furrows and sprouts, fenced with low posts
	var fx2 := spot.x - 3.0
	var fz2 := spot.z + 8.0
	var fg2 := height_at(fx2, fz2)
	var plot := _camp_box(Vector3(3.4, 0.10, 2.2), soil, 0.0)
	plot.position = Vector3(fx2, fg2 + 0.06, fz2)
	add_child(plot)
	for row in range(4):
		for col in range(6):
			var sprout := _camp_box(Vector3(0.07, 0.26, 0.07), leaf, 0.0)
			var sxp := fx2 - 1.25 + float(col) * 0.50
			var szp := fz2 - 0.75 + float(row) * 0.50
			sprout.position = Vector3(sxp, height_at(sxp, szp) + 0.22, szp)
			add_child(sprout)
	for fp in range(10):
		var fpx := fx2 - 1.80 + float(fp % 5) * 0.90
		var fpz := fz2 - 1.20 + float(fp / 5) * 2.40
		var fpost := _camp_box(Vector3(0.09, 0.55, 0.09), bwood, 0.0)
		fpost.position = Vector3(fpx, height_at(fpx, fpz) + 0.27, fpz)
		add_child(fpost)
	print("TIER3 bench ", "%.1f,%.1f" % [wx, wz], " plot ", "%.1f,%.1f" % [fx2, fz2])

	# camp tier 4: the signal dock. A plank jetty out over the water on posts,
	# with a mast and a lamp at the end so the crew can see it from the sea.
	var dx0 := spot.x + 1.0
	var dz0 := spot.z + 3.4
	var dy := height_at(dx0, dz0) + 0.55
	var decklen := 8.0
	var deckwid := 1.9
	for i in range(10):
		var board := _camp_box(Vector3(0.72, 0.12, deckwid), bwood, 0.0)
		board.position = Vector3(dx0 + 0.4 + float(i) * 0.78, dy, dz0)
		add_child(board)
	for px2 in [0.6, 2.6, 4.6, 6.6, 7.6]:
		for pz2 in [-1, 1]:
			var dpost := MeshInstance3D.new()
			var pm2 := CylinderMesh.new()
			pm2.top_radius = 0.11
			pm2.bottom_radius = 0.13
			var ph := dy + 1.6
			pm2.height = ph
			dpost.mesh = pm2
			dpost.material_override = bwood
			dpost.position = Vector3(dx0 + px2, dy - ph * 0.5, dz0 + float(pz2) * (deckwid * 0.5 - 0.12))
			add_child(dpost)
	# low rail along the seaward side
	for px3 in [0.6, 2.6, 4.6, 6.6]:
		var rp2 := _camp_box(Vector3(0.10, 0.85, 0.10), bwood, 0.0)
		rp2.position = Vector3(dx0 + px3, dy + 0.45, dz0 - deckwid * 0.5 + 0.10)
		add_child(rp2)
	var rail2 := _camp_box(Vector3(7.4, 0.09, 0.09), bwood, 0.0)
	rail2.position = Vector3(dx0 + 3.8, dy + 0.85, dz0 - deckwid * 0.5 + 0.10)
	add_child(rail2)
	# signal mast with a lamp at the end of the dock
	var mast := MeshInstance3D.new()
	var mm := CylinderMesh.new()
	mm.top_radius = 0.08
	mm.bottom_radius = 0.11
	mm.height = 3.6
	mast.mesh = mm
	mast.material_override = bwood
	mast.position = Vector3(dx0 + 7.4, dy + 1.8, dz0)
	add_child(mast)
	var cross := _camp_box(Vector3(1.30, 0.10, 0.10), bwood, 0.0)
	cross.position = Vector3(dx0 + 7.4, dy + 3.35, dz0)
	add_child(cross)
	var lamp2 := _camp_box(Vector3(0.26, 0.34, 0.26), iron, 0.0)
	lamp2.position = Vector3(dx0 + 7.95, dy + 3.15, dz0)
	add_child(lamp2)
	var glow := MeshInstance3D.new()
	var gsm := SphereMesh.new()
	gsm.radius = 0.15
	gsm.height = 0.30
	glow.mesh = gsm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(1.0, 0.86, 0.55)
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.emission_enabled = true
	gmat.emission = Color(1.0, 0.78, 0.42)
	gmat.emission_energy_multiplier = 3.5
	glow.material_override = gmat
	glow.position = Vector3(dx0 + 7.95, dy + 3.15, dz0)
	add_child(glow)
	var dl2 := OmniLight3D.new()
	dl2.light_color = Color(1.0, 0.78, 0.45)
	dl2.light_energy = 1.5
	dl2.omni_range = 9.0
	dl2.shadow_enabled = false
	dl2.position = Vector3(dx0 + 7.95, dy + 3.15, dz0)
	add_child(dl2)
	print("TIER4 dock ", "%.1f,%.1f" % [dx0, dz0], " deck_y=", "%.2f" % dy)

	print("CABIN at ", "%.1f,%.1f,%.1f" % [cx, cg, cz])

	print("SHORE camp at ", spot, " beacon_y=", "%.2f" % beacon.position.y, " crate_y=", "%.2f" % crate.position.y)
	if OS.has_feature("web"):
		# make the camp readable from the page: if this never appears in the
		# browser, the function is not running there at all
		JavaScriptBridge.eval("window.__shore={x:%f,z:%f,y:%f,by:%f,vis:%s,children:%d};" % [spot.x, spot.z, spot.y, beacon.position.y, "1" if beacon.visible else "0", get_child_count()], true)


func _camp_box(size: Vector3, mat: Material, rot_y: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.rotation.y = rot_y
	return mi

func _beacon_tick(delta: float) -> void:
	if beacon == null or not is_instance_valid(beacon):
		return
	beacon_t += delta
	var m := beacon.material_override as StandardMaterial3D
	if m == null:
		return
	# one slow breath every three seconds, not a strobe
	var pulse: float = 0.55 + 0.45 * sin(beacon_t * 2.1)
	# fast flicker on top of the slow breath, and the flame leans and stretches
	var flick: float = 0.86 + 0.14 * sin(beacon_t * 13.0) * sin(beacon_t * 7.3)
	m.emission_energy_multiplier = (1.6 + pulse * 2.6) * flick
	beacon.scale = Vector3(1.0, 0.90 + 0.14 * flick, 1.0)


func _make_player() -> void:
	player = CharacterBody3D.new()
	player.set_script(load("res://player.gd"))
	player.set("main", self)
	var sp := Vector3(6.0, 0.0, 6.0)
	var sea_yaw := 0.0
	var has_sea_yaw := false
	# Act I opens with him washed up on the beach beside the wreck, not inland
	if shore_pos.x < 9000.0:
		# stand a few steps inland of the camp and face out over it at the sea,
		# so the wreck is in the opening frame instead of behind him
		var od := Vector3(shore_pos.x, 0.0, shore_pos.z)
		if od.length() > 0.01:
			od = od.normalized()
			sp = shore_pos - od * 7.5
			sea_yaw = atan2(-od.x, -od.z)
			has_sea_yaw = true
		else:
			sp = shore_pos
	else:
		for cand in [Vector3(6, 0, 6), Vector3(-8, 0, 4), Vector3(0, 0, -12), Vector3(12, 0, -6), Vector3(-4, 0, 16)]:
			var free := true
			for n in tree_nodes:
				if Vector2(n["pos"].x - cand.x, n["pos"].z - cand.z).length() < 6.0:
					free = false
					break
			if free:
				sp = cand
				break
	sp.y = height_at(sp.x, sp.z) + 1.2
	player.position = sp
	add_child(player)
	if has_sea_yaw:
		player.set("cam_yaw", sea_yaw)
		player.rotation.y = sea_yaw
	print("SPAWN ", sp, " shore=", shore_pos, " yaw=", sea_yaw)

# Measurement flags, read here because this is where reading location.search is
# known to work in the web build (?play=1 has used it for a while).
# ?bench=1  stand at a fixed spot in daylight and report one frame's cost
# ?lod=1    draw the far tree silhouettes
# ?shadows=0  sun shadows off, for comparing the shadow pass
func _bench_flags() -> void:
	if not OS.has_feature("web"):
		return
	var q := str(JavaScriptBridge.eval("location.search", true))
	var si := q.find("seed=")
	if si >= 0:
		var sv := q.substr(si + 5)
		var sj := sv.find("&")
		if sj >= 0:
			sv = sv.substr(0, sj)
		if sv.is_valid_int():
			world_seed = int(sv)
	var ji := q.find("join=")
	if ji >= 0:
		var jv := q.substr(ji + 5)
		var jj := jv.find("&")
		if jj >= 0:
			jv = jv.substr(0, jj)
		pending_join = jv
	var ti := q.find("time=")
	if ti >= 0:
		var tv := q.substr(ti + 5)
		var tj := tv.find("&")
		if tj >= 0:
			tv = tv.substr(0, tj)
		if tv.is_valid_float():
			day_time = clampf(float(tv), 0.0, 0.999)
			time_override = day_time
	var sti := q.find("stand=")
	if sti >= 0:
		var sv2 := q.substr(sti + 6)
		var se2 := sv2.find("&")
		if se2 >= 0:
			sv2 = sv2.substr(0, se2)
		var sparts := sv2.split(",")
		if sparts.size() == 2 and sparts[0].is_valid_float() and sparts[1].is_valid_float():
			stand_x = float(sparts[0])
			stand_z = float(sparts[1])
	var yvi := q.find("yaw=")
	if yvi >= 0:
		var yv2 := q.substr(yvi + 4)
		var ye2 := yv2.find("&")
		if ye2 >= 0:
			yv2 = yv2.substr(0, ye2)
		if yv2.is_valid_float():
			yaw_override = float(yv2)
	var pvi := q.find("pitch=")
	if pvi >= 0:
		var pv2 := q.substr(pvi + 6)
		var pe2 := pv2.find("&")
		if pe2 >= 0:
			pv2 = pv2.substr(0, pe2)
		if pv2.is_valid_float():
			pitch_override = float(pv2)
	var qpi := q.find("pred=")
	if qpi >= 0:
		var qv := q.substr(qpi + 5)
		var qe := qv.find("&")
		if qe >= 0:
			qv = qv.substr(0, qe)
		var pparts := qv.split(",")
		if pparts.size() == 2 and pparts[0].is_valid_float() and pparts[1].is_valid_float():
			pred_pin = Vector3(float(pparts[0]), 0.0, float(pparts[1]))
	var wvi := q.find("wolf=")
	if wvi >= 0 and stand_x < 9000.0:
		var wv := q.substr(wvi + 5)
		var we := wv.find("&")
		if we >= 0:
			wv = wv.substr(0, we)
		if wv.is_valid_float():
			var yaww: float = deg_to_rad(yaw_override if yaw_override < 9000.0 else 0.0)
			var wp: Vector3 = Vector3(stand_x, 0.0, stand_z) + Vector3(-sin(yaww), 0.0, -cos(yaww)) * float(wv)
			for aw in animals:
				if not bool(aw.get("predator", false)):
					continue
				var arw = aw["root"]
				if arw != null and is_instance_valid(arw):
					var apw := Vector3(wp.x, height_at(wp.x, wp.z), wp.z)
					arw.position = apw
					aw["pos"] = apw
				break
			print("WOLF_AT ", wp)
	if q.find("predfwd=1") >= 0 and stand_x < 9000.0:
		var yawr: float = deg_to_rad(yaw_override if yaw_override < 9000.0 else 0.0)
		pred_pin = Vector3(stand_x, 0.0, stand_z) + Vector3(-sin(yawr), 0.0, -cos(yawr)) * 3.0 + Vector3(cos(yawr), 0.0, -sin(yawr)) * 0.6
	var hpi := q.find("hp=")
	if hpi >= 0:
		var hv := q.substr(hpi + 3)
		var he := hv.find("&")
		if he >= 0:
			hv = hv.substr(0, he)
		if hv.is_valid_float():
			stats["hp"] = float(hv)
			print("HP_OVERRIDE ", hv)
	var hui := q.find("hunger=")
	if hui >= 0:
		var huv := q.substr(hui + 7)
		var hue := huv.find("&")
		if hue >= 0:
			huv = huv.substr(0, hue)
		if huv.is_valid_float():
			stats["hunger"] = float(huv)
			print("HUNGER_OVERRIDE ", huv)
	if q.find("cropfast=1") >= 0:
		crop_secs = 4.0
		print("CROPFAST 4s")
	if q.find("fire=") >= 0:
		var fvi := q.find("fire=")
		var fv := q.substr(fvi + 5)
		var fe := fv.find("&")
		if fe >= 0:
			fv = fv.substr(0, fe)
		if fv.is_valid_float():
			fire_dist = float(fv)
		call_deferred("_spawn_test_fire")
	if q.find("wall=1") >= 0:
		call_deferred("_spawn_test_wall")
	if q.find("crop=1") >= 0:
		call_deferred("_spawn_test_crop")
	if q.find("door=1") >= 0:
		call_deferred("_spawn_test_door")
	if q.find("down=1") >= 0:
		call_deferred("_force_down")
	if pred_pin.x < 9000.0:
		print("PREDPIN ", pred_pin)
		for a in animals:
			if not bool(a.get("predator", false)):
				continue
			var ar = a["root"]
			if ar != null and is_instance_valid(ar):
				var ap := Vector3(pred_pin.x, height_at(pred_pin.x, pred_pin.z), pred_pin.z)
				ar.position = ap
				a["pos"] = ap
				a["pinned"] = true
				JavaScriptBridge.eval("window.__pred='%s';" % str(ap), true)
				print("PREDMOVED to ", ap)
			break
	if q.find("act1=1") >= 0:
		for c in carvings:
			c["got"] = true
		trail_found = 3
		trail_powered = true
		act1_done = true
		if raft_sail != null and is_instance_valid(raft_sail):
			raft_sail.visible = true
		print("TRAIL debug act1 done")
	if q.find("carv=3") >= 0:
		for c in carvings:
			c["got"] = true
		trail_found = 3
		trail_powered = true
		print("TRAIL debug all carvings found")
	bench_mode = q.find("bench=1") >= 0
	lod_on = q.find("lod=1") >= 0
	if q.find("friend=1") >= 0:
		call_deferred("_debug_show_friend")
	if q.find("shadows=0") >= 0 and sun != null:
		sun.shadow_enabled = false
	# one shadow split over a shorter distance: with two splits the same nearby
	# tree is drawn once per split, which is the biggest single cost in a frame
	if q.find("shadows=cheap") >= 0 and sun != null:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 24.0
	JavaScriptBridge.eval("window.__flags={bench:%d,lod:%d,sh:%d};" % [1 if bench_mode else 0, 1 if lod_on else 0, 0 if (sun != null and not sun.shadow_enabled) else 1], true)
	JavaScriptBridge.eval("window.__islandSeed=%d;" % world_seed, true)
	if pending_join != "" and net != null:
		# we came back from the reload with the host's seed: walk straight in
		net.join_room(pending_join)
	if not bench_mode or player == null:
		return
	day_time = 0.35
	player.global_position = shore_pos + Vector3(0.0, 1.2, 0.0) if shore_pos.x < 9000.0 else Vector3(6.0, height_at(6.0, 6.0) + 1.2, 6.0)
	player.rotation.y = 0.0
	player.cam_yaw = 0.0
	player.cam_pitch = 0.06
	_update_sky()

func _make_hud() -> void:
	hud = CanvasLayer.new()
	hud.set_script(load("res://hud.gd"))
	add_child(hud)
	net = Node.new()
	net.set_script(load("res://net.gd"))
	add_child(net)
	net.status.connect(_on_net_status)
	net.peer_message.connect(_on_peer_message)
	var skip_picker := false
	if OS.has_feature("web"):
		var q := str(JavaScriptBridge.eval("location.search", true))
		skip_picker = q.find("play=1") >= 0
	if not testing_run and player != null and not skip_picker:
		_crumb("picker_open")
		hud.build_tag = BUILD_TAG
		hud.coop_create.connect(_coop_create)
		hud.coop_join.connect(_coop_join)
		hud.quality_pick.connect(apply_quality)
		hud.manual_open.connect(_manual_open)
		hud.manual_offer.connect(_manual_offer)
		hud.manual_answer.connect(_manual_answer)
		hud.manual_finish.connect(_manual_finish)
		hud.manual_copy.connect(_manual_copy)
		Engine.max_fps = 20
		hud.show_picker(func(b: String, o: int):
			player.apply_look(b, o)
			_apply_quality_now())
		if prev_crumb != "":
			hud.show_crumb(prev_crumb)

func _manual_open() -> void:
	hud.show_manual()

func _manual_copy(t: String) -> void:
	if t != "":
		DisplayServer.clipboard_set(t)
		hud.manual_set_status("تم النسخ - ابعته لصاحبك")

func _manual_offer() -> void:
	if net == null:
		return
	hud.manual_set_status("جاري تجهيز الكود")
	var got := [false]
	net.offer_code(func(c: String) -> void:
		got[0] = true
		if c == "":
			hud.manual_set_status("تعذر تجهيز الكود")
		else:
			hud.manual_set_code(c))
	_manual_watchdog(got)

func _manual_answer(code: String) -> void:
	if net == null:
		return
	hud.manual_set_status("جاري تجهيز الرد")
	var got2 := [false]
	net.answer_code(code, func(c: String) -> void:
		got2[0] = true
		if c == "":
			hud.manual_set_status("تعذر قراءة الكود")
		else:
			hud.manual_set_code(c))
	_manual_watchdog(got2)

func _manual_watchdog(got: Array) -> void:
	await get_tree().create_timer(7.0).timeout
	if not bool(got[0]):
		hud.manual_set_status("الشبكة بطيئة - جرب تاني")

func _manual_finish(code: String) -> void:
	if net == null:
		return
	net.finish_code(code)
	hud.manual_set_status("تم - استنى كلمة متصل")

func _coop_create() -> void:
	if net != null:
		net.create_room()

func _coop_join(code: String) -> void:
	if net != null:
		net.join_room(code)

func _on_net_status(t: String) -> void:
	if hud != null:
		hud.show_coop_status(t)

# ---- co-op: the friend on the same island -------------------------------
# Snapshot from the other player at 10 Hz: {k:"p", x, y, z}. Nothing is sent
# unless he actually moved, so an idle session costs one tiny packet a second.
# What one frame actually costs, readable from the browser as window.__perf:
# draw calls and primitives are what a phone pays every frame, whatever its GPU.
func _perf_tick(delta: float) -> void:
	perf_t += delta
	if perf_t < 1.0:
		return
	perf_t = 0.0
	if not OS.has_feature("web"):
		return
	if bench_mode and not bench_done and frames >= 60:
		bench_done = true
	var dc := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var pr := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var ob := int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	var fps := int(Engine.get_frames_per_second())
	JavaScriptBridge.eval("window.__perf={dc:%d,pr:%d,obj:%d,fps:%d};" % [dc, pr, ob, fps], true)
	if player != null and is_instance_valid(player):
		var pp: Vector3 = player.global_position
		JavaScriptBridge.eval("window.__pos={x:%.2f,y:%.2f,z:%.2f,yaw:%.3f,shx:%.2f,shz:%.2f};" % [pp.x, pp.y, pp.z, float(player.get("cam_yaw")), shore_pos.x, shore_pos.z], true)
		var wd := 999.0
		for a in animals:
			if a is Dictionary and bool(a.get("predator", false)):
				var ap: Vector3 = a.get("pos", Vector3.ZERO)
				wd = minf(wd, Vector2(ap.x - pp.x, ap.z - pp.z).length())
		JavaScriptBridge.eval("window.__hunger=%.1f;window.__thirst=%.1f;" % [float(stats["hunger"]), float(stats["thirst"])], true)
		var hunt_s := ""
		for a9 in animals:
			if a9 is Dictionary and bool(a9.get("predator", false)):
				hunt_s = str(a9.get("hunt", ""))
				break
		JavaScriptBridge.eval("window.__hunt='%s';" % hunt_s, true)
		JavaScriptBridge.eval("window.__hp=%.1f;window.__wolfd=%.1f;window.__nearfire=%d;window.__lh={x:%.1f,z:%.1f};window.__down=%d;window.__rev=%d;" % [float(stats["hp"]), wd, 1 if _near_fire() else 0, lighthouse_pos.x, lighthouse_pos.z, 1 if down else 0, revives], true)
	var cg := -1.0
	var cr := 0
	for b in builds:
		if b is Dictionary and str(b.get("kind", "")) == "crop" and bool(b.get("alive", true)):
			cg = float(b.get("grow", 0.0))
			cr = 1 if bool(b.get("ready", false)) else 0
			break
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__crop={g:%.2f,r:%d};" % [cg, cr], true)
	var whp := -1.0
	var wn := 0
	for b2 in builds:
		if b2 is Dictionary and str(b2.get("kind", "")) == "wall" and bool(b2.get("alive", true)):
			wn += 1
			if whp < 0.0:
				whp = float(b2.get("hp", 100.0))
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__wall=%.1f;window.__walls=%d;" % [whp, wn], true)
	var bl := -1
	var bnear := 999.0
	if player != null and is_instance_valid(player):
		for b3 in berry_nodes:
			if not (b3 is Dictionary):
				continue
			var bp3: Vector3 = b3["pos"]
			var dd: float = Vector2(bp3.x - player.global_position.x, bp3.z - player.global_position.z).length()
			if dd < bnear:
				bnear = dd
				bl = int(b3.get("left", 0))
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__berry=%d;window.__berryd=%.1f;window.__bushes=%d;" % [bl, bnear, berry_nodes.size()], true)
	if bench_mode and bench_done:
		JavaScriptBridge.eval("window.__bench={dc:%d,pr:%d,obj:%d,lod:%s};" % [dc, pr, ob, "1" if lod_on else "0"], true)

func _net_tick(delta: float) -> void:
	if ghost != null and is_instance_valid(ghost) and ghost_have:
		var was: Vector3 = ghost.global_position
		ghost.global_position = was.lerp(ghost_target, clampf(delta * 9.0, 0.0, 1.0))
		# he turns to face the way he is walking, the way a person does
		var mv: Vector3 = ghost.global_position - was
		if Vector2(mv.x, mv.z).length() > 0.004:
			ghost.rotation.y = lerp_angle(ghost.rotation.y, atan2(-mv.x, -mv.z), clampf(delta * 10.0, 0.0, 1.0))
		# his feet stand on the island, whatever height the other side reported
		var gy: float = height_at(ghost.global_position.x, ghost.global_position.z)
		ghost.global_position = Vector3(ghost.global_position.x, gy, ghost.global_position.z)
		# two people who stand on the same spot must not share one body: slide
		# the friend's avatar sideways when he is closer than a shoulder width
		var away: Vector3 = ghost.global_position - player.global_position
		var flat: float = Vector2(away.x, away.z).length()
		if flat < 1.1:
			var side := Vector3(cos(float(player.get("cam_yaw"))), 0.0, -sin(float(player.get("cam_yaw"))))
			ghost.global_position = player.global_position + side * 1.15
			ghost.global_position.y = height_at(ghost.global_position.x, ghost.global_position.z)
	if net == null or player == null or not is_instance_valid(player):
		return
	net_send_t += delta
	if net_send_t < 0.1:
		return
	net_send_t = 0.0
	var p: Vector3 = player.global_position
	if not p.is_finite():
		return
	# also beat once every 2.5 s even when standing still: otherwise the friend
	# never shows up until somebody walks, and the island looks empty on join
	net_idle_t += delta
	if p.distance_to(net_last_pos) > 0.08 or net_idle_t > 2.5:
		net_idle_t = 0.0
		net_last_pos = p
		net.send_text(JSON.stringify({"k": "p", "x": snappedf(p.x, 0.05), "y": snappedf(p.y, 0.05), "z": snappedf(p.z, 0.05)}))

func _on_peer_message(t: String) -> void:
	var m = JSON.parse_string(t)
	if typeof(m) != TYPE_DICTIONARY:
		return
	if str(m.get("k", "")) != "p":
		return
	_make_ghost()
	ghost_target = Vector3(float(m.get("x", 0.0)), float(m.get("y", 0.0)), float(m.get("z", 0.0)))
	if not ghost_have:
		ghost_have = true
		ghost_target.y = height_at(ghost_target.x, ghost_target.z)
		ghost.global_position = ghost_target

func _debug_show_friend() -> void:
	# test hook: draws the co-op friend rig beside the player so the avatar can
	# be looked at without a second peer. Web only, and only when asked for.
	if not OS.has_feature("web"):
		return
	_make_ghost()
	if ghost == null or not is_instance_valid(ghost) or player == null or not is_instance_valid(player):
		return
	var yaw: float = float(player.get("cam_yaw"))
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	# stand him beside the player, not behind him: at 3 m straight ahead the
	# player's own body hides the friend's legs from the camera
	ghost.global_position = player.global_position + fwd * 1.6 + right * 2.4
	ghost.global_position.y = height_at(ghost.global_position.x, ghost.global_position.z)
	ghost_target = ghost.global_position
	ghost_have = true
	print("GHOST debug friend shown at ", ghost.global_position)

func _make_ghost() -> void:
	if ghost != null and is_instance_valid(ghost):
		return
	ghost = Node3D.new()
	ghost.name = "Friend"
	# the friend is a person, not a pill: same proportions as the player rig, in
	# a different shirt, so two castaways on the beach read as two people
	var shirt := Color(0.18, 0.52, 0.50)
	var skin := Color(0.86, 0.66, 0.50)
	var pants := Color(0.20, 0.24, 0.30)
	var hair := Color(0.10, 0.08, 0.07)
	# night is most of the clock on this island, and a friend you cannot see is
	# not a friend: a soft glow in the shirt keeps him readable in the dark
	var shirt_mat := StandardMaterial3D.new()
	shirt_mat.albedo_color = shirt
	shirt_mat.roughness = 0.85
	shirt_mat.emission_enabled = true
	shirt_mat.emission = Color(0.30, 0.85, 0.80)
	shirt_mat.emission_energy_multiplier = 0.30
	var hip := Node3D.new()
	hip.position.y = 0.84
	ghost.add_child(hip)
	var torso := _mk_box(Vector3(0.58, 0.66, 0.34), shirt)
	torso.material_override = shirt_mat
	torso.position.y = 0.33
	hip.add_child(torso)
	var belt := _mk_box(Vector3(0.60, 0.10, 0.36), Color(0.42, 0.29, 0.18))
	belt.position.y = 0.02
	hip.add_child(belt)
	var chest := Node3D.new()
	chest.position.y = 0.66
	hip.add_child(chest)
	var neck := _mk_box(Vector3(0.16, 0.10, 0.16), skin)
	neck.position.y = 0.04
	chest.add_child(neck)
	var head := MeshInstance3D.new()
	var hsm := SphereMesh.new()
	hsm.radius = 0.23
	hsm.height = 0.46
	head.mesh = hsm
	head.material_override = _mat_c(skin, 0.9)
	head.position.y = 0.27
	chest.add_child(head)
	var cap := MeshInstance3D.new()
	var capm := SphereMesh.new()
	capm.radius = 0.245
	capm.height = 0.49
	capm.is_hemisphere = true
	capm.radial_segments = 12
	capm.rings = 5
	cap.mesh = capm
	cap.material_override = _mat_c(hair, 0.95)
	cap.position.y = 0.29
	chest.add_child(cap)
	for sx in [-1.0, 1.0]:
		var eye := _mk_box(Vector3(0.055, 0.05, 0.03), Color(0.10, 0.09, 0.08))
		eye.position = Vector3(0.085 * sx, 0.28, -0.21)
		chest.add_child(eye)
		var upper := _mk_box(Vector3(0.15, 0.32, 0.17), shirt)
		upper.material_override = shirt_mat
		upper.position = Vector3(0.37 * sx, 1.26, 0.0)
		ghost.add_child(upper)
		var fore := _mk_box(Vector3(0.14, 0.30, 0.16), skin)
		fore.position = Vector3(0.37 * sx, 0.95, 0.0)
		ghost.add_child(fore)
		var hand := _mk_box(Vector3(0.13, 0.11, 0.15), skin)
		hand.position = Vector3(0.37 * sx, 0.76, 0.0)
		ghost.add_child(hand)
		var thigh := _mk_box(Vector3(0.19, 0.38, 0.21), pants)
		thigh.position = Vector3(0.15 * sx, 0.63, 0.0)
		ghost.add_child(thigh)
		var shin := _mk_box(Vector3(0.17, 0.34, 0.19), pants)
		shin.position = Vector3(0.15 * sx, 0.27, 0.0)
		ghost.add_child(shin)
		var foot := _mk_box(Vector3(0.18, 0.10, 0.28), Color(0.11, 0.09, 0.07))
		foot.position = Vector3(0.15 * sx, 0.06, -0.05)
		ghost.add_child(foot)
	var tag := Label3D.new()
	tag.text = "صديق"
	if ResourceLoader.exists("res://font.ttf"):
		tag.font = load("res://font.ttf")
	tag.font_size = 64
	tag.pixel_size = 0.005
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0.0, 2.1, 0.0)
	tag.modulate = Color(1.0, 0.95, 0.8)
	ghost.add_child(tag)
	add_child(ghost)
	ghost_have = false


var _tex_cache := {}

func _tex(fn: String) -> Texture2D:
	if _tex_cache.has(fn):
		return _tex_cache[fn]
	var path := "res://assets/tex/" + fn + ".jpg"
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_tex_cache[fn] = t
	return t

func _pbr(name: String, uv: Vector3, tint: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var d := _tex(name + "_diffuse")
	if d != null:
		m.albedo_texture = d
		m.albedo_color = tint
		m.uv1_scale = uv
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var n := _tex(name + "_nor_gl")
	if n != null:
		m.normal_enabled = true
		m.normal_texture = n
		m.normal_scale = 0.9
		m.uv1_scale = uv
	m.roughness = rough
	return m

func _mat_c(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _mk_box(size: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat_c(c, 0.9)
	return mi

func _make_animals() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed * 3 + 91
	# animals live in herds: three of a kind around one anchor, so a species
	# reads as a group you can watch instead of twelve loners
	var kinds4 := ["cow", "horse", "zebra", "fox"]
	var anchors := _scatter_positions(4, 1.2, 6.0)
	var spots: Array = []
	if anchors.size() >= 4:
		for hi in range(4):
			var an: Vector3 = anchors[hi]
			for j in range(3):
				var ang2: float = TAU * float(j) / 3.0 + float(hi) * 0.7
				var rr2: float = 2.6 + 2.0 * float(j)
				var px: float = an.x + cos(ang2) * rr2
				var pz: float = an.z + sin(ang2) * rr2
				if height_at(px, pz) < 0.8:
					px = an.x
					pz = an.z
				spots.append(Vector3(px, height_at(px, pz), pz))
	if spots.is_empty():
		# fallback: ring placement so the island is never empty of animals
		for k in range(12):
			var ang: float = TAU * float(k) / 12.0
			var rr: float = 18.0 + float(k % 4) * 6.0
			var fx: float = cos(ang) * rr
			var fz: float = sin(ang) * rr
			spots.append(Vector3(fx, height_at(fx, fz), fz))
	for i in range(spots.size()):
		var kind: String = kinds4[mini(int(i / 3), 3)]
		var root := _animal_rig(kind)
		var p: Vector3 = spots[i]
		root.position = p
		add_child(root)
		var legs: Array = root.get_meta("legs")
		var spw: Dictionary = ANIMAL_SPECIES.get(kind, ANIMAL_SPECIES["fox"])
		animals.append({"root": root, "legs": legs, "kind": kind, "pos": p,
			"hp": int(spw["hp"]), "alive": true, "dir": Vector3(0, 0, -1),
			"timer": rng.randf() * 2.0, "state": "graze", "die_t": 0.0, "cycle": 0.0,
			"herd": kind})
	# two prowlers: far off by day, closing at night, but they will not cross
	# into a fire's light - the fire is what makes the dark survivable
	var wrng := RandomNumberGenerator.new()
	wrng.seed = world_seed * 7 + 13
	for wi in range(2):
		var wang: float = TAU * float(wi) / 2.0 + wrng.randf_range(-0.6, 0.6)
		var wr: float = wrng.randf_range(44.0, 56.0)
		var wx: float = cos(wang) * wr
		var wz: float = sin(wang) * wr
		var guard := 0
		while height_at(wx, wz) < 0.8 and guard < 30:
			wr -= 3.0
			wx = cos(wang) * wr
			wz = sin(wang) * wr
			guard += 1
		var wroot := _animal_rig("wolf")
		if wi == 0 and pred_pin.x < 9000.0:
			wx = pred_pin.x
			wz = pred_pin.z
		var wp := Vector3(wx, height_at(wx, wz), wz)
		wroot.position = wp
		add_child(wroot)
		var wlegs: Array = wroot.get_meta("legs")
		var wspw: Dictionary = ANIMAL_SPECIES.get("wolf", ANIMAL_SPECIES["fox"])
		animals.append({"root": wroot, "legs": wlegs, "kind": "wolf", "pos": wp,
			"hp": int(wspw["hp"]), "alive": true, "dir": Vector3(0, 0, -1),
			"timer": wrng.randf() * 2.0, "state": "stalk", "die_t": 0.0, "cycle": 0.0,
			"herd": "wolf", "predator": true, "pinned": (wi == 0 and pred_pin.x < 9000.0)})
		print("PROWLERS spawned=", 2)

var _animal_scenes := {}

const ANIMAL_SPECIES := {
	"cow": {"path": "res://assets/animals/cow.glb", "tall": 1.45, "speed": 1.15, "flee": 5.0, "hp": 4, "meat": 6},
	"horse": {"path": "res://assets/animals/horse.glb", "tall": 1.65, "speed": 3.2, "flee": 9.0, "hp": 3, "meat": 5},
	"zebra": {"path": "res://assets/animals/zebra.glb", "tall": 1.35, "speed": 2.8, "flee": 7.5, "hp": 3, "meat": 5},
	"fox": {"path": "res://assets/models/Fox.glb", "tall": 0.62, "speed": 2.3, "flee": 6.0, "hp": 1, "meat": 1},
	"wolf": {"path": "res://assets/models/Fox.glb", "tall": 1.15, "speed": 2.6, "flee": 3.0, "hp": 3, "meat": 3},
}

func _rel_xf(node: Node, stop: Node) -> Transform3D:
	var t := Transform3D()
	var n: Node = node
	while n != null and n != stop:
		var n3 := n as Node3D
		if n3 != null:
			t = n3.transform * t
		n = n.get_parent()
	return t

var _animal_tex := {}

func _animal_texture(kind: String) -> ImageTexture:
	if _animal_tex.has(kind):
		return _animal_tex[kind]
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in range(n):
		for x in range(n):
			var fx := float(x)
			var fy := float(y)
			var c := Color(0.9, 0.88, 0.85)
			if kind == "cow":
				var blob: float = sin(fx * 0.09) + sin(fy * 0.11 + 1.7) + sin((fx + fy) * 0.05 + 0.4) + sin(fx * 0.03 - fy * 0.04)
				if blob > 0.55:
					c = Color(0.16, 0.11, 0.09)
				elif blob > 0.35:
					c = Color(0.55, 0.50, 0.46)
			elif kind == "zebra":
				var f: float = sin(fx * 0.30 + sin(fy * 0.07) * 2.6)
				if f > 0.15:
					c = Color(0.07, 0.07, 0.08)
				elif f > -0.1:
					c = Color(0.45, 0.44, 0.43)
			elif kind == "horse":
				var v: float = 0.5 + 0.5 * sin(fx * 0.05 + sin(fy * 0.08) * 1.5)
				c = Color(0.30 + 0.10 * v, 0.17 + 0.06 * v, 0.10 + 0.04 * v)
			else:
				var v2: float = 0.5 + 0.5 * sin(fx * 0.07) * cos(fy * 0.06)
				c = Color(0.72 + 0.10 * v2, 0.36 + 0.08 * v2, 0.16 + 0.04 * v2)
			img.set_pixel(x, y, c)
	_animal_tex[kind] = ImageTexture.create_from_image(img)
	return _animal_tex[kind]

func _texture_animal(inst: Node3D, kind: String) -> void:
	var tex := _animal_texture(kind)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var m3 := n as MeshInstance3D
		if m3 == null or m3.mesh == null:
			continue
		var any := false
		for si in range(m3.mesh.get_surface_count()):
			var old := m3.mesh.surface_get_material(si) as StandardMaterial3D
			if old == null:
				continue
			var nm := old.resource_name.to_lower()
			var use := false
			if kind == "cow" or kind == "zebra":
				use = nm.find("white") >= 0 or nm.find("body") >= 0
			else:
				use = true
			if not use:
				continue
			var mat := StandardMaterial3D.new()
			mat.albedo_texture = tex
			mat.uv1_triplanar = true
			mat.uv1_scale = Vector3(1.6, 1.6, 1.6)
			mat.roughness = 0.88
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			m3.set_surface_override_material(si, mat)
			any = true
		if not any:
			for si in range(m3.mesh.get_surface_count()):
				var mat2 := StandardMaterial3D.new()
				mat2.albedo_texture = tex
				mat2.uv1_triplanar = true
				mat2.uv1_scale = Vector3(1.6, 1.6, 1.6)
				mat2.roughness = 0.88
				m3.set_surface_override_material(si, mat2)

func _animal_rig(kind: String) -> Node3D:
	var root := Node3D.new()
	var sp: Dictionary = ANIMAL_SPECIES.get(kind, ANIMAL_SPECIES["fox"])
	var path: String = sp["path"]
	if not ResourceLoader.exists(path):
		return root
	if not _animal_scenes.has(path):
		_animal_scenes[path] = load(path) as PackedScene
	var ps: PackedScene = _animal_scenes[path]
	if ps == null:
		return root
	var inst := ps.instantiate() as Node3D
	root.add_child(inst)
	var aabb := AABB()
	var first := true
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		if m3 == null or m3.mesh == null:
			continue
		var rel := _rel_xf(m3, inst)
		var ab: AABB = rel * m3.mesh.get_aabb()
		if first:
			aabb = ab
			first = false
		else:
			aabb = aabb.merge(ab)
	var h := maxf(aabb.size.y, 0.001)
	var s: float = float(sp["tall"]) / h
	inst.scale = Vector3(s, s, s)
	inst.position.y = -aabb.position.y * s
	inst.rotation.y = PI
	# eyeshine: two small glowing points, so a dark animal in the dark still
	# catches the eye the way a real animal does at night
	var tall: float = float(sp["tall"])
	var eye_energy: float = 3.2 if kind == "wolf" else 1.6
	for sgn in [-1.0, 1.0]:
		var e := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = maxf(0.022, tall * (0.070 if kind == "wolf" else 0.022))
		em.height = em.radius * 2.0
		e.mesh = em
		var emat := StandardMaterial3D.new()
		emat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		emat.albedo_color = Color(1.0, 0.86, 0.42)
		emat.emission_enabled = true
		emat.emission = Color(1.0, 0.80, 0.35)
		emat.emission_energy_multiplier = eye_energy
		e.material_override = emat
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		e.position = Vector3(sgn * tall * 0.055, tall * 0.80, -tall * 0.40)
		root.add_child(e)
	if kind == "wolf":
		# a faint pool of eye-glow: what you meet past the firelight is a pair
		# of eyes, not a shape you cannot name
		var eye_glow := OmniLight3D.new()
		eye_glow.light_color = Color(1.0, 0.82, 0.45)
		eye_glow.light_energy = 1.1
		eye_glow.omni_range = 4.5
		eye_glow.position = Vector3(0.0, tall * 0.80, -tall * 0.42)
		root.add_child(eye_glow)
	var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap != null:
		var clips := ap.get_animation_list()
		var walk := ""
		var run := ""
		for c in clips:
			var lc := str(c).to_lower()
			if walk == "" and lc.ends_with("walkslow"):
				continue
			if walk == "" and lc.ends_with("walk"):
				walk = str(c)
			elif run == "" and lc.ends_with("run"):
				run = str(c)
		if walk == "" and clips.size() > 0:
			walk = str(clips[0])
		if run == "":
			run = walk
		var idle := ""
		for c in clips:
			var lc2 := str(c).to_lower()
			if lc2.ends_with("idle") or lc2.ends_with("eat") or lc2.ends_with("graze"):
				idle = str(c)
				break
		if idle == "":
			idle = walk
		ap.play(walk)
		root.set_meta("walk", walk)
		root.set_meta("run", run)
		root.set_meta("idle", idle)
	_texture_animal(inst, kind)
	root.set_meta("anim", ap)
	root.set_meta("legs", [])
	return root

func _herd_info() -> Dictionary:
	var sums := {}
	var counts := {}
	var fleeing := {}
	for a in animals:
		if not (a is Dictionary) or not bool(a.get("alive", false)):
			continue
		var h: String = str(a.get("herd", ""))
		var p: Vector3 = a["pos"]
		if sums.has(h):
			sums[h] = Vector3(sums[h]) + p
			counts[h] = int(counts[h]) + 1
		else:
			sums[h] = p
			counts[h] = 1
		if str(a.get("state", "")) == "flee":
			fleeing[h] = true
	var cents := {}
	for h in sums.keys():
		cents[h] = Vector3(sums[h]) / float(maxi(int(counts[h]), 1))
	return {"centroids": cents, "fleeing": fleeing}

var _pred_debug := false

func _nearest_fire(p: Vector3) -> Vector3:
	if _pred_test_fire != null:
		return Vector3(_pred_test_fire.x, 0.0, _pred_test_fire.z)
	var best := Vector3(1.0e6, 0.0, 1.0e6)
	var bd := 1.0e9
	for b in builds:
		if not (b is Dictionary):
			continue
		if str(b.get("kind", "")) != "fire":
			continue
		var f := Vector3(float(b["x"]), 0.0, float(b["z"]))
		var d2: float = Vector2(f.x - p.x, f.z - p.z).length()
		if d2 < bd:
			bd = d2
			best = f
	return best

var _pred_test_fire = null

func _update_animals(delta: float) -> void:
	if player == null:
		return
	var ppos: Vector3 = player.global_position
	var hi: Dictionary = _herd_info()
	var _herd_centroids: Dictionary = hi["centroids"]
	var _herd_fleeing: Dictionary = hi["fleeing"]
	for a in animals:
		if not (a is Dictionary) or not a.has("alive"):
			continue
		var rt_chk = a.get("root")
		if rt_chk != null and not is_instance_valid(rt_chk):
			continue
		if not a["alive"]:
			if a["die_t"] > 0.0:
				a["die_t"] -= delta
				var root = a["root"]
				if root == null or not is_instance_valid(root):
					continue
				root.rotation.z = minf(PI * 0.5, root.rotation.z + delta * 3.0)
				root.position.y = height_at(root.position.x, root.position.z) - minf(0.25, root.rotation.z * 0.3)
				if a["die_t"] <= 0.0:
					root.visible = false
					_crumb("animal_hidden_" + str(a["kind"]))
			continue
		var pos: Vector3 = a["pos"]
		var to_p: Vector3 = ppos - pos
		to_p.y = 0.0
		var d: float = to_p.length()
		var kind2: String = a["kind"]
		var spb: Dictionary = ANIMAL_SPECIES.get(kind2, ANIMAL_SPECIES["fox"])
		var base_speed: float = spb["speed"]
		var flee_d: float = spb["flee"]
		var speed := base_speed * 0.6
		if not sun_up:
			speed = base_speed * 0.6 * 1.45
		var herd: String = str(a.get("herd", kind2))
		var st: String = str(a["state"])
		if bool(a.get("predator", false)):
			# stalking, not charging: hold a ring around him, wider at night
			# near a fire, and back off if wounded
			var fpos: Vector3 = _nearest_fire(pos)
			var df: float = Vector2(pos.x - fpos.x, pos.z - fpos.z).length()
			var want_d: float = 9.0
			if sun_up:
				want_d = 44.0
			# the fire is a real safe ring, and away from it he hunts: circle,
			# telegraph with a growl, then commit. Fair warning before the bite.
			var player_safe: bool = _near_fire()
			# one number, not two: the radius the hint calls safe is the radius he
			# will not cross, so what the player reads is true
			if player_safe or df < 3.0:
				want_d = maxf(want_d, 20.0)
				a["hunt"] = "circle"
				a["hunt_t"] = 1.5
			else:
				var hs: String = str(a.get("hunt", "circle"))
				var ht: float = float(a.get("hunt_t", 0.0)) - delta
				a["hunt_t"] = ht
				if hs == "telegraph":
					want_d = d
					if ht <= 0.0:
						a["hunt"] = "charge"
						a["hunt_t"] = 3.5
				elif hs == "charge":
					want_d = 2.4
					if ht <= 0.0:
						a["hunt"] = "circle"
						a["hunt_t"] = 2.5
				else:
					want_d = 6.5
					if ht <= 0.0:
						a["hunt"] = "telegraph"
						a["hunt_t"] = 1.2
						_say("الذئب بيزوم عليك - اجري أو اضرب", 2.5)
						if audio != null:
							audio.play("hit")
			if int(a["hp"]) < int(spb["hp"]):
				want_d = maxf(want_d, 38.0)
			if d > want_d + 2.0:
				a["state"] = "stalk"
				a["dir"] = to_p.normalized()
				speed = base_speed * (0.85 if not sun_up else 1.0)
			elif d < want_d - 2.0:
				a["state"] = "stalk"
				a["dir"] = (-to_p).normalized()
				speed = base_speed * 0.55
			else:
				a["state"] = "watch"
				a["dir"] = to_p.normalized()
				speed = 0.0
			if _pred_debug:
				print("PRED d=", snappedf(d, 0.1), " want=", snappedf(want_d, 0.1),
					" fire=", snappedf(df, 0.1), " state=", a["state"])
			if str(a.get("hunt", "")) == "telegraph":
				speed = 0.0
			elif str(a.get("hunt", "")) == "charge" and d > want_d:
				# the charge is a lunge, not a stroll: he covers the gap in the beat
				# you were given, so running or swinging is a real choice
				speed = base_speed * 1.9
			if bool(a.get("pinned", false)):
				# debug photo staging: hold still where it was put
				a["state"] = "watch"
				a["dir"] = to_p.normalized()
				speed = 0.0
		elif d < flee_d:
			if st != "flee":
				a["timer"] = 2.2
			a["state"] = "flee"
			a["dir"] = (-to_p).normalized()
			speed = base_speed * 1.6
		elif st == "flee":
			a["timer"] -= delta
			if a["timer"] <= 0.0:
				if d > flee_d * 1.35:
					a["state"] = "watch"
					a["timer"] = 1.4
					a["dir"] = to_p.normalized()
					speed = 0.0
				else:
					a["dir"] = (-to_p).normalized()
					a["timer"] = 0.6
					speed = base_speed * 1.6
		elif st == "watch":
			a["timer"] -= delta
			a["dir"] = to_p.normalized()
			speed = 0.0
			if a["timer"] <= 0.0:
				a["state"] = "graze"
				a["timer"] = 2.0 + randf() * 3.0
		else:
			# the herd reacts together: if one of them is running, the rest get
			# nervous and bolt too instead of grazing beside a panicking neighbour
			var alarmed: bool = bool(_herd_fleeing.get(herd, false))
			if alarmed and d < flee_d * 3.2:
				a["state"] = "flee"
				a["dir"] = (-to_p).normalized()
				a["timer"] = 1.8
				speed = base_speed * 1.45
			else:
				a["timer"] -= delta
				if a["timer"] <= 0.0:
					if st == "graze":
						a["state"] = "walk"
						a["timer"] = 1.4 + randf() * 2.2
						var ang := randf() * TAU
						a["dir"] = Vector3(cos(ang), 0, sin(ang))
					else:
						a["state"] = "graze"
						a["timer"] = 2.2 + randf() * 3.6
						speed = 0.0
				elif st == "graze":
					speed = 0.0
				else:
					# stay with the herd: drift toward the centre when far, ease off
					# when crowded, so they move as a group instead of scattering
					var cen: Vector3 = _herd_centroids.get(herd, pos)
					var off: Vector3 = cen - pos
					off.y = 0.0
					var ol: float = off.length()
					if ol > 11.0:
						a["dir"] = (Vector3(a["dir"]) * 0.45 + off.normalized() * 0.55).normalized()
					elif ol < 3.2 and ol > 0.01:
						a["dir"] = (Vector3(a["dir"]) * 0.6 - off.normalized() * 0.4).normalized()
		var dir: Vector3 = a["dir"]
		var old_pos: Vector3 = pos
		pos += dir * speed * delta
		# animals stay on land: if the next step is water, turn inland and hold still
		if height_at(pos.x, pos.z) < 0.55:
			pos = old_pos
			var inward := Vector3(-pos.x, 0.0, -pos.z)
			if inward.length() < 0.5:
				inward = Vector3(1.0, 0.0, 0.0)
			a["dir"] = inward.normalized()
			dir = a["dir"]
			if str(a["state"]) == "flee":
				a["state"] = "watch"
				a["timer"] = 1.2
		# a wall you built stops him too: he does not walk through the camp
		if _wall_near_point(pos, 0.75):
			pos = old_pos
			if str(a["state"]) == "stalk":
				a["state"] = "watch"
				a["dir"] = to_p.normalized()
		var lim := 62.0
		pos.x = clampf(pos.x, -lim, lim)
		pos.z = clampf(pos.z, -lim, lim)
		a["pos"] = pos
		var root = a["root"]
		if root == null or not is_instance_valid(root):
			continue
		root.position = Vector3(pos.x, height_at(pos.x, pos.z), pos.z)
		root.rotation.y = atan2(-dir.x, -dir.z)
		a["cycle"] += delta * 9.0
		var rt4: Node = a.get("root")
		var anim: AnimationPlayer = null
		if rt4 != null and is_instance_valid(rt4):
			anim = rt4.get_meta("anim", null)
		if anim != null and is_instance_valid(anim):
			var want: String = str(rt4.get_meta("run", "Walk")) if a["state"] == "flee" else str(rt4.get_meta("walk", "Walk"))
			if a["state"] == "graze":
				want = str(rt4.get_meta("idle", str(rt4.get_meta("walk", "Walk"))))
			if not anim.has_animation(want):
				want = "Walk" if anim.has_animation("Walk") else ""
			if want != "" and anim.current_animation != want:
				anim.play(want, 0.18)
			anim.speed_scale = clampf(speed * 0.55, 0.8, 2.2)
		var legs: Array = a["legs"]
		for i in range(legs.size()):
			var ph: float = a["cycle"] + (0.0 if i % 2 == 0 else PI)
			legs[i].rotation.x = sin(ph) * 0.6

var lod_t := 0.0

func _update_tree_lod(delta: float) -> void:
	if player == null or tree_lod.is_empty():
		return
	lod_t += delta
	if lod_t < 0.7:
		return
	lod_t = 0.0
	var pp: Vector3 = player.global_position
	var zero := Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), Vector3.ZERO)
	for e in tree_lod:
		var mmi: MultiMeshInstance3D = e["mmi"]
		if mmi == null or mmi.multimesh == null:
			continue
		var xfs: Array = e["xfs"]
		var mm := mmi.multimesh
		for i in range(e["n"]):
			var t: Transform3D = xfs[i]
			# a chopped tree is hidden by zeroing its instance transform; never restore it
			if lod_hidden.has(str(mmi.get_instance_id()) + ":" + str(i)):
				continue
			if Vector2(t.origin.x - pp.x, t.origin.z - pp.z).length() > TREE_LOD_DIST:
				mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), t.origin))
			else:
				mm.set_instance_transform(i, t)
	# the cheap silhouette takes over between TREE_LOD_NEAR and TREE_LOD_DIST
	if not lod_on:
		return
	var tiny := Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), Vector3.ZERO)
	for f in tree_far:
		var fmi: MultiMeshInstance3D = f["mmi"]
		if fmi == null or fmi.multimesh == null:
			continue
		var fx: Array = f["xfs"]
		var fmm2 := fmi.multimesh
		for k in range(f["n"]):
			var ft: Transform3D = fx[k]
			var fd := Vector2(ft.origin.x - pp.x, ft.origin.z - pp.z).length()
			if fd > TREE_LOD_NEAR and fd <= TREE_LOD_DIST:
				fmm2.set_instance_transform(k, ft)
			else:
				fmm2.set_instance_transform(k, Transform3D(tiny.basis, ft.origin))

func _mm_hide(mm: MultiMeshInstance3D, ix: int, xf: Transform3D) -> bool:
	if mm == null or not is_instance_valid(mm) or mm.multimesh == null:
		return false
	if ix < 0 or ix >= mm.multimesh.instance_count:
		return false
	mm.multimesh.set_instance_transform(ix, xf)
	return true

func _hide_instance(node: Dictionary, kind: String) -> void:
	if not node.has("pos"):
		return
	var i: int = int(node.get("inst", -1))
	var z := Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), node["pos"])
	if kind == "tree":
		var ps: Array = node.get("parts", [])
		var done := false
		for pr in ps:
			if not (pr is Array) or pr.size() < 2:
				continue
			var mmi = pr[0]
			var ix: int = int(pr[1])
			if _mm_hide(mmi, ix, z):
				lod_hidden[str(mmi.get_instance_id()) + ":" + str(ix)] = true
				done = true
		if not done:
			_mm_hide(mm_trunk, i, z)
			_mm_hide(mm_c1, i, z)
			_mm_hide(mm_c2, i, z)
	else:
		_mm_hide(mm_rock, i, z)

func _nearest_node(list: Array, maxd: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := maxd
	var pp: Vector3 = player.global_position
	for n in list:
		if not (n is Dictionary) or not n.has("alive") or not n.has("pos"):
			continue
		if not n["alive"]:
			continue
		var np: Vector3 = n["pos"]
		var d: float = Vector2(np.x - pp.x, np.z - pp.z).length()
		if d < bd:
			bd = d
			best = n
	return best

func _nearest_animal(maxd: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := maxd
	if player == null or not is_instance_valid(player):
		return best
	var pp: Vector3 = player.global_position
	for a in animals:
		if not (a is Dictionary) or not a.has("alive") or not a.has("pos"):
			continue
		if not a["alive"]:
			continue
		var art = a.get("root")
		if art != null and not is_instance_valid(art):
			continue
		var ap: Vector3 = a["pos"]
		var d: float = Vector2(ap.x - pp.x, ap.z - pp.z).length()
		if d < bd:
			bd = d
			best = a
	return best

func on_swing() -> void:
	if down:
		return
	if player == null or not is_instance_valid(player):
		return
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__swing=(window.__swing||0)+1;window.__swingtarget='';", true)
	_crumb("swing:anim")
	player.swing_anim()
	# a bush full of berries next to you is food: take it before anything else
	var bush := _berry_near(2.6)
	if not bush.is_empty():
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.__swingtarget='berry';", true)
		pick_berries(bush)
		_crumb("swing:berry")
		return
	# a ripe crop you are standing next to is what you meant to hit: take it
	# before any other target gets a say
	var crop := _ready_crop_near(2.8)
	if not crop.is_empty():
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.__swingtarget='crop';", true)
		hit_crop(crop)
		_crumb("swing:crop")
		return
	_crumb("swing:posed")
	var pp: Vector3 = player.global_position
	var target_kind := ""
	var best_score := 1e9
	var best: Dictionary = {}
	var a := _nearest_animal(4.2)
	if not a.is_empty():
		var ap: Vector3 = a["pos"]
		best_score = Vector2(ap.x - pp.x, ap.z - pp.z).length() - 0.8
		best = a
		target_kind = "animal"
	var t := _nearest_node(tree_nodes, 3.0)
	if not t.is_empty():
		var tp: Vector3 = t["pos"]
		var sc: float = Vector2(tp.x - pp.x, tp.z - pp.z).length()
		if sc < best_score:
			best_score = sc
			best = t
			target_kind = "tree"
	var r := _nearest_node(rock_nodes, 3.0)
	if not r.is_empty():
		var rp: Vector3 = r["pos"]
		var sc2: float = Vector2(rp.x - pp.x, rp.z - pp.z).length()
		if sc2 < best_score:
			best_score = sc2
			best = r
			target_kind = "rock"
	var pb := _nearest_build(2.6)
	if not pb.is_empty():
		var sc3: float = Vector2(float(pb["x"]) - pp.x, float(pb["z"]) - pp.z).length() - 0.4
		# a ripe crop is what you walked up to: it beats the tree behind it
		if str(pb.get("kind", "")) == "crop" and bool(pb.get("ready", false)):
			sc3 -= 1.6
		if sc3 < best_score:
			best_score = sc3
			best = pb
			target_kind = "build"
	_crumb("swing:tgt_" + (target_kind if target_kind != "" else "none"))
	if best.is_empty():
		audio.play("swing")
		_crumb("swing:miss")
		return
	if target_kind == "animal":
		hit_animal(best)
	elif target_kind == "tree":
		hit_tree(best)
	elif target_kind == "build":
		if str(best.get("kind", "")) == "crop":
			hit_crop(best)
		else:
			hit_build(best)
	else:
		hit_rock(best)
	_crumb("swing:done")

func _berry_near(maxd: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := maxd
	if player == null or not is_instance_valid(player):
		return best
	var pp: Vector3 = player.global_position
	for b in berry_nodes:
		if not (b is Dictionary) or int(b.get("left", 0)) <= 0:
			continue
		var bp: Vector3 = b["pos"]
		var d: float = Vector2(bp.x - pp.x, bp.z - pp.z).length()
		if d < bd:
			bd = d
			best = b
	return best


func pick_berries(b: Dictionary) -> void:
	if not (b is Dictionary) or int(b.get("left", 0)) <= 0:
		return
	var left := int(b["left"]) - 1
	b["left"] = left
	b["cool"] = 60.0
	var list: Array = b.get("berries", [])
	if left < list.size():
		var bm = list[left]
		if bm != null and is_instance_valid(bm) and bm is Node3D:
			(bm as Node3D).visible = false
	stats["hunger"] = minf(100.0, float(stats["hunger"]) + 12.0)
	_say("قطفت توت - الجوع اتظبط شوية", 2.5)
	if audio != null:
		audio.play("pickup")
	refresh_hud()


func _berry_tick(delta: float) -> void:
	for b in berry_nodes:
		if not (b is Dictionary):
			continue
		if int(b.get("left", 0)) >= 5:
			continue
		b["cool"] = float(b.get("cool", 0.0)) - delta
		if float(b["cool"]) <= 0.0:
			b["left"] = 5
			for bm in b.get("berries", []):
				if bm != null and is_instance_valid(bm) and bm is Node3D:
					(bm as Node3D).visible = true


func _ready_crop_near(maxd: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := maxd
	if player == null or not is_instance_valid(player):
		return best
	var pp: Vector3 = player.global_position
	for b in builds:
		if not (b is Dictionary) or not bool(b.get("alive", true)):
			continue
		if str(b.get("kind", "")) != "crop" or not bool(b.get("ready", false)):
			continue
		var d: float = Vector2(float(b["x"]) - pp.x, float(b["z"]) - pp.z).length()
		if d < bd:
			bd = d
			best = b
	return best


func _nearest_build(maxd: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := maxd
	var pp: Vector3 = player.global_position
	for b in builds:
		if not (b is Dictionary) or not bool(b.get("alive", true)):
			continue
		if not b.has("x") or not b.has("z"):
			continue
		var d: float = Vector2(float(b["x"]) - pp.x, float(b["z"]) - pp.z).length()
		if d < bd:
			bd = d
			best = b
	return best

func hit_build(n: Dictionary) -> void:
	# swinging at your own build takes it back down and returns part of the wood,
	# so a shelter can never trap the player
	if not (n is Dictionary) or not n.has("x"):
		return
	_crumb("hit_build")
	n["alive"] = false
	var node: Node = n.get("node", null)
	if node != null and is_instance_valid(node):
		node.queue_free()
	builds.erase(n)
	var back: int = int(ceil(float(piece_cost(str(n.get("kind", "wall")))) * 0.5))
	inv["wood"] += back
	audio.play("chop")
	refresh_hud()
	_crumb("hit_build:down")

func hit_tree(n: Dictionary) -> void:
	if not n.has("hp") or not n.has("pos"):
		return
	_crumb("hit_tree")
	n["hp"] -= 1
	_crumb("hit_tree:snd")
	audio.play("chop")
	_crumb("hit_tree:played")
	if n["hp"] <= 0:
		n["alive"] = false
		_crumb("hit_tree:down")
		_hide_instance(n, "tree")
		_crumb("hit_tree:hidden")
		var gain := 4 if tools["axe"] else 2
		inv["wood"] += gain
		audio.play("tree_fall")
		refresh_hud()
	else:
		refresh_hud()

func hit_rock(n: Dictionary) -> void:
	if not n.has("hp") or not n.has("pos"):
		return
	n["hp"] -= 1
	audio.play("mine")
	if n["hp"] <= 0:
		n["alive"] = false
		_hide_instance(n, "rock")
		inv["stone"] += 2
		audio.play("pickup")
		refresh_hud()

func hit_animal(a: Dictionary) -> void:
	if not a.has("hp") or not a.has("kind"):
		return
	_crumb("hit_animal_" + str(a.get("kind", "?")))
	var dmg := 2 if tools["axe"] else 1
	if role == "hunter":
		dmg += 1
	a["hp"] -= dmg
	audio.play("hit")
	if a["hp"] <= 0:
		a["alive"] = false
		var rt3: Node = a.get("root")
		if rt3 != null and is_instance_valid(rt3):
			var ap3: AnimationPlayer = rt3.get_meta("anim", null)
			if ap3 != null and is_instance_valid(ap3):
				ap3.stop()
		a["die_t"] = 1.2
		_crumb("animal_dead_" + str(a["kind"]))
		audio.play("kill")
		var mks2: Dictionary = ANIMAL_SPECIES.get(a["kind"], ANIMAL_SPECIES["fox"])
		inv["meat"] += int(mks2["meat"])
		refresh_hud()

func role_name(k: String) -> String:
	for r in ROLES:
		if str(r["id"]) == k:
			return str(r["ar"])
	return ""


func role_perk(k: String) -> String:
	for r in ROLES:
		if str(r["id"]) == k:
			return str(r["perk"])
	return ""


func _apply_role() -> void:
	if player != null and is_instance_valid(player):
		player.sprint_mult = 2.15 if role == "explorer" else 1.75
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__role='%s';window.__cost=%d;" % [role, piece_cost("wall")], true)


func role_wait() -> int:
	var left := int(ceil(float(role_ready_ms - Time.get_ticks_msec()) / 1000.0))
	return maxi(0, left)


func set_role(k: String) -> void:
	var wait := role_wait()
	if wait > 0:
		_say("الدور بيتغير بعد " + str(wait) + " ث", 2.5)
		return
	if role == k:
		_say("انت " + role_name(k) + " خلاص", 2.5)
		return
	role = k
	role_ready_ms = Time.get_ticks_msec() + ROLE_COOLDOWN_MS
	_apply_role()
	_say("دورك دلوقتي: " + role_name(k) + " - " + role_perk(k), 3.5)
	refresh_hud()


func can_craft_axe() -> bool:
	return (not tools["axe"]) and inv["wood"] >= 3 and inv["stone"] >= 2

func craft_axe() -> void:
	if not can_craft_axe():
		return
	inv["wood"] -= 3
	inv["stone"] -= 2
	tools["axe"] = true
	audio.play("craft")
	refresh_hud()

var hud_dirty := false
var hud_last := 0

func refresh_hud() -> void:
	hud_dirty = true

func _night_f() -> float:
	var ang := (day_time - 0.25) * TAU
	var elev: float = sin(ang)
	return clampf(-elev * 3.2 - 0.05, 0.0, 1.0)

func _waves(delta: float) -> void:
	if water == null:
		return
	var nf := _night_f()
	tide_f = lerpf(tide_f, nf, clampf(delta * 0.6, 0.0, 1.0))
	wave_phase += delta / 6.5
	if wave_phase >= 1.0:
		wave_phase -= 1.0
	var s: float = sin(wave_phase * TAU)
	var surge: float = pow(maxf(s, 0.0), 5.0) * tide_f * 0.52
	water_y = -0.28 + sin(Time.get_ticks_msec() / 1400.0) * 0.04 + tide_f * 0.42 + surge
	water.position.y = water_y
	if water_near != null and absf(water_y - water_baked_at) > 0.20 and Time.get_ticks_msec() - water_last_bake_ms > 2500:
		_bake_water()
	if water_mat != null:
		water_mat.uv1_offset = Vector3(float(Time.get_ticks_msec()) * 0.00003, float(Time.get_ticks_msec()) * 0.00002, 0.0)
	# a crest has to be visible at night, so the surge turns the water to foam
	var wm2 := water.material_override as StandardMaterial3D
	if wm2 != null:
		var foam: float = clampf(surge / 0.30, 0.0, 1.0)
		wm2.albedo_color = wm2.albedo_color.lerp(Color(0.40, 0.56, 0.66, 0.94), foam * 0.35)
		wm2.emission = Color(0.26, 0.40, 0.52) * (tide_f * 0.12 + foam * 0.30)
	if player == null or not is_instance_valid(player):
		return
	# a crest that catches you standing in the sea costs a chunk at once
	var crest: bool = surge > tide_f * 0.40 and tide_f > 0.30
	var wet: bool = player.global_position.y < water_y + 0.06
	if wet and tide_f > 0.25:
		stats["hp"] = maxf(0.0, float(stats["hp"]) - delta * 7.0 * tide_f)
		wave_hits += 1
		if crest and not wave_crest_armed:
			wave_crest_armed = true
			stats["hp"] = maxf(0.0, float(stats["hp"]) - 5.0)
			audio.play("hit") if audio != null else null
	if not crest:
		wave_crest_armed = false
	if float(stats["hp"]) <= 0.0:
		_die()

func _survival(delta: float) -> void:
	# hunger and thirst drain over the in-game day; empty means damage, full means
	# slow healing, zero health means you wake up back on the beach
	if player == null or not is_instance_valid(player):
		return
	# a bar should last days, not one night: hunger 2.6 days, thirst 2.0, so the
	# first evening is about building and the food loop starts on day two
	stats["hunger"] = maxf(0.0, float(stats["hunger"]) - delta * (100.0 / (DAY_LEN * 2.6)))
	stats["thirst"] = maxf(0.0, float(stats["thirst"]) - delta * (100.0 / (DAY_LEN * 2.0)))
	var starve: bool = float(stats["hunger"]) <= 0.0
	var dry: bool = float(stats["thirst"]) <= 0.0
	if starve or dry:
		var dmg: float = delta * (1.6 if (starve and dry) else 0.9)
		stats["hp"] = maxf(0.0, float(stats["hp"]) - dmg)
	elif float(stats["hunger"]) > 55.0 and float(stats["thirst"]) > 55.0 and float(stats["hp"]) < 100.0:
		stats["hp"] = minf(100.0, float(stats["hp"]) + delta * 0.7)
	_prowler_pressure(delta)
	if float(stats["hp"]) <= 0.0:
		_die()
	if not testing_run:
		save_t += delta
		if save_t > 15.0:
			save_t = 0.0
			_save_game()

var bite_msg_t := 0
var bite_flash_t := 0

func _wall_near_point(p: Vector3, r: float) -> bool:
	for b in builds:
		if not (b is Dictionary) or not bool(b.get("alive", true)):
			continue
		if str(b.get("kind", "")) != "wall":
			continue
		if Vector2(float(b["x"]) - p.x, float(b["z"]) - p.z).length() < r:
			return true
	return false


func _wall_block(pp: Vector3, ap: Vector3) -> Dictionary:
	# does a standing wall sit on the line between the wolf and the player?
	# segment-to-point distance in the ground plane, walls only (a floor or a
	# planted crop does not stop a wolf)
	var best: Dictionary = {}
	var bd := 1.15
	for b in builds:
		if not (b is Dictionary) or not bool(b.get("alive", true)):
			continue
		if str(b.get("kind", "")) != "wall":
			continue
		var wx := float(b["x"])
		var wz := float(b["z"])
		var ax := ap.x
		var az := ap.z
		var bx := pp.x
		var bz := pp.z
		var dx := bx - ax
		var dz := bz - az
		var len2 := dx * dx + dz * dz
		var t := 0.0
		if len2 > 0.0001:
			t = clampf(((wx - ax) * dx + (wz - az) * dz) / len2, 0.0, 1.0)
		var cx := ax + dx * t
		var cz := az + dz * t
		var d: float = Vector2(wx - cx, wz - cz).length()
		if d < bd:
			bd = d
			best = b
	return best


func damage_wall(w: Dictionary, amount: float) -> void:
	if not (w is Dictionary) or not bool(w.get("alive", true)):
		return
	var hp: float = float(w.get("hp", 100.0)) - amount
	w["hp"] = hp
	var node = w.get("node")
	if node != null and is_instance_valid(node):
		var mi := node as MeshInstance3D
		if mi != null:
			var f: float = clampf(hp / 100.0, 0.0, 1.0)
			var m := mi.material_override as StandardMaterial3D
			if m != null:
				m.albedo_color = Color(0.30, 0.20, 0.12).lerp(Color(0.62, 0.46, 0.28), f)
			mi.rotation.z = deg_to_rad((1.0 - f) * 4.5)
	if hp <= 0.0:
		w["alive"] = false
		var n2 = w.get("node")
		if n2 != null and is_instance_valid(n2):
			(n2 as Node).queue_free()
		builds.erase(w)
		_say("الحاجز اتكسر - الذئب دخل", 3.5)
		if audio != null:
			audio.play("hit")
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.__wallbreak=(window.__wallbreak||0)+1;", true)


func _prowler_pressure(delta: float) -> void:
	# the wolf that stalks the camp can actually hurt you: standing next to it,
	# away from a fire, costs health. That is what makes "before night" mean something.
	if player == null or not is_instance_valid(player):
		return
	var pp: Vector3 = player.global_position
	var close := false
	for a in animals:
		if not (a is Dictionary) or not bool(a.get("predator", false)):
			continue
		var ap: Vector3 = a.get("pos", Vector3.ZERO)
		if Vector2(ap.x - pp.x, ap.z - pp.z).length() < 3.6:
			close = true
			break
	if not close or _near_fire():
		return
	# a wall on the line between you and the wolf takes the bite instead: that is
	# what makes building one worth the wood
	for a2 in animals:
		if not (a2 is Dictionary) or not bool(a2.get("predator", false)):
			continue
		var ap2: Vector3 = a2.get("pos", Vector3.ZERO)
		if Vector2(ap2.x - pp.x, ap2.z - pp.z).length() >= 3.6:
			continue
		var blk := _wall_block(pp, ap2)
		if not blk.is_empty():
			damage_wall(blk, delta * 13.0)
			var now_b := Time.get_ticks_msec()
			if now_b - bite_msg_t > 2500:
				bite_msg_t = now_b
				_say("الذئب بيخرب الحاجز - دافع عنه", 3.0)
			return
		break
	stats["hp"] = maxf(0.0, float(stats["hp"]) - delta * 4.5)
	var now_ms := Time.get_ticks_msec()
	if now_ms - bite_flash_t > 1100:
		bite_flash_t = now_ms
		if hud != null and is_instance_valid(hud):
			hud.hurt()
	if now_ms - bite_msg_t > 2500:
		bite_msg_t = now_ms
		_say("الذئب عضّك - ولّع نار أو ابني حاجز", 3.0)
	if float(stats["hp"]) <= 0.0:
		_die()

func _near_fire() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var pp: Vector3 = player.global_position
	for b in builds:
		if not (b is Dictionary) or not bool(b.get("alive", true)):
			continue
		if str(b.get("kind", "")) != "fire":
			continue
		if Vector2(float(b["x"]) - pp.x, float(b["z"]) - pp.z).length() < 3.0:
			return true
	return false

func eat_food() -> void:
	# one meat: cooked on a fire it fills much more than raw
	if int(inv.get("meat", 0)) <= 0:
		return
	inv["meat"] = int(inv["meat"]) - 1
	var cooked: bool = _near_fire()
	var fill := 46.0 if cooked else 32.0
	var heal := 8.0 if cooked else 4.0
	if cooked and role == "cook":
		fill = 62.0
		heal = 12.0
	stats["hunger"] = minf(100.0, float(stats["hunger"]) + fill)
	stats["hp"] = minf(100.0, float(stats["hp"]) + heal)
	_crumb("eat:cooked" if cooked else "eat:raw")
	if audio != null:
		audio.play("pickup")
	_crumb("eat")
	refresh_hud()

func _die() -> void:
	# solo he respawns exactly as before; with a friend on the island he goes
	# down and waits to be picked up
	if ghost_have and not down:
		down = true
		down_t = DOWN_SECS
		revive_acc = 0.0
		stats["hp"] = 0.0
		if player != null and is_instance_valid(player):
			player.move_in = Vector2.ZERO
			player.sprinting = false
		_say("انت واقع - صحبك لازم يوصلك", 4.0)
		if hud != null:
			hud.show_down(true, "واقع - صحبك لازم يوصلك - باقي " + str(int(DOWN_SECS)) + " ث")
		if audio != null:
			audio.play("hit")
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.__down=1;", true)
		return
	_respawn()


var fire_dist := 2.0

func _spawn_test_fire() -> void:
	# test hook: one fire N metres north of the player
	if player == null or not is_instance_valid(player):
		return
	var pp: Vector3 = player.global_position
	_spawn_build("fire", pp.x, height_at(pp.x, pp.z - fire_dist), pp.z - fire_dist, 0.0)
	print("TEST_FIRE ", fire_dist, " m from ", pp)


func _spawn_test_wall() -> void:
	# test hook: one wall two metres north of (40,-10)
	_spawn_build("wall", 40.0, height_at(40.0, -12.0), -12.0, 0.0)
	print("TEST_WALL at 40,-12")


func _spawn_test_crop() -> void:
	# test hook: one planted plot two metres north of (40,-10)
	_spawn_build("crop", 40.0, height_at(40.0, -12.0), -12.0, 0.0)
	print("TEST_CROP at 40,-12")


func _spawn_test_door() -> void:
	# test hook: one door three metres north of the open ground at (40,-10)
	var dz := -13.0
	_spawn_build("door", 40.0, height_at(40.0, dz), dz, 0.0)
	print("TEST_DOOR at 40,-13")
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__door=0;window.__doorpos=[40,-13];", true)


func _force_down() -> void:
	# test hook: drop straight into the down state so the overlay and the
	# revive path can be driven without waiting for a wolf
	down = true
	down_t = DOWN_SECS
	revive_acc = 0.0
	stats["hp"] = 0.0
	if hud != null:
		hud.show_down(true, "واقع - صحبك لازم يوصلك - باقي " + str(int(DOWN_SECS)) + " ث")
	print("FORCE_DOWN")


func _revive() -> void:
	down = false
	revive_acc = 0.0
	revives += 1
	stats["hp"] = 40.0
	stats["hunger"] = maxf(float(stats["hunger"]), 40.0)
	if hud != null:
		hud.show_down(false)
	_say("صحبك رجعك - كمّل", 3.5)
	if audio != null:
		audio.play("pickup")
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__down=0;window.__rev=%d;" % revives, true)


var crop_secs := 45.0
const CROP_SECS := 45.0

func _crop_tick(delta: float) -> void:
	for b in builds:
		if not (b is Dictionary) or not bool(b.get("alive", true)):
			continue
		if str(b.get("kind", "")) != "crop":
			continue
		var g: float = float(b.get("grow", 0.0))
		if g < 1.0:
			g = minf(1.0, g + delta / crop_secs)
			b["grow"] = g
			var node = b.get("node")
			if node != null and is_instance_valid(node):
				var bush = node.get_node_or_null("leaves")
				if bush != null and bush is Node3D:
					(bush as Node3D).scale = Vector3.ONE * (0.45 + 0.55 * g)
		if g >= 1.0 and not bool(b.get("ready", false)):
			b["ready"] = true
			var node2 = b.get("node")
			if node2 != null and is_instance_valid(node2):
				var fr = node2.get_node_or_null("fruit")
				if fr != null and fr is Node3D:
					(fr as Node3D).visible = true
			_say("الزرع كبر - اضرب جنبه تحصد", 3.5)


func hit_crop(n: Dictionary) -> void:
	if not bool(n.get("ready", false)):
		var left := int(ceil((1.0 - float(n.get("grow", 0.0))) * crop_secs))
		_say("الزرع لسه بيطلع - فاضل " + str(left) + " ث", 2.5)
		if audio != null:
			audio.play("swing")
		return
	n["ready"] = false
	n["grow"] = 0.25
	var node = n.get("node")
	if node != null and is_instance_valid(node):
		var fr = node.get_node_or_null("fruit")
		if fr != null and fr is Node3D:
			(fr as Node3D).visible = false
	stats["hunger"] = minf(100.0, float(stats["hunger"]) + 22.0)
	stats["hp"] = minf(100.0, float(stats["hp"]) + 6.0)
	_say("حصدت من الزرع - الجوع اتظبط", 3.0)
	if audio != null:
		audio.play("pickup")
	refresh_hud()


func _door_tick(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var pp: Vector3 = player.global_position
	for b in builds:
		if not (b is Dictionary) or not bool(b.get("alive", true)):
			continue
		if str(b.get("kind", "")) != "door":
			continue
		var pivot = b.get("leaf")
		if pivot == null or not is_instance_valid(pivot):
			continue
		var d: float = Vector2(float(b["x"]) - pp.x, float(b["z"]) - pp.z).length()
		var want: bool = d < 2.2
		if want != bool(b.get("open", false)):
			b["open"] = want
			var lbody = b.get("leaf_body")
			if lbody != null and is_instance_valid(lbody):
				lbody.collision_layer = 0 if want else 4
			if audio != null:
				audio.play("tap")
			if OS.has_feature("web"):
				JavaScriptBridge.eval("window.__door=%d;" % (1 if want else 0), true)
		var target: float = 1.35 if bool(b.get("open", false)) else 0.0
		pivot.rotation.y = lerp_angle(pivot.rotation.y, target, clampf(delta * 7.0, 0.0, 1.0))


func _down_tick(delta: float) -> void:
	if not down:
		return
	if player != null and is_instance_valid(player):
		player.move_in = Vector2.ZERO
		player.sprinting = false
	down_t = maxf(0.0, down_t - delta)
	var near := false
	if ghost_have and ghost != null and is_instance_valid(ghost) and player != null and is_instance_valid(player):
		var g: Vector3 = ghost.global_position
		var p: Vector3 = player.global_position
		near = Vector2(g.x - p.x, g.z - p.z).length() <= REVIVE_RANGE
	if near:
		revive_acc += delta
		if revive_acc >= REVIVE_HOLD:
			_revive()
			return
	else:
		revive_acc = 0.0
	if hud != null:
		var left := int(ceil(down_t))
		var line := "واقع - صحبك لازم يوصلك - باقي " + str(left) + " ث"
		if near:
			line = "صحبك بيعالجك - استحمل - باقي " + str(left) + " ث"
		hud.show_down(true, line)
	if down_t <= 0.0:
		down = false
		if hud != null:
			hud.show_down(false)
		_respawn()


func _respawn() -> void:
	deaths += 1
	stats["hp"] = 70.0
	stats["hunger"] = 60.0
	stats["thirst"] = 60.0
	if player != null and is_instance_valid(player):
		player.global_position = Vector3(0.0, height_at(0.0, 0.0) + 1.0, 0.0)
		player.grounded = true
	if audio != null:
		audio.play("pickup")
	_crumb("respawn:" + str(deaths))
	refresh_hud()

func _save_game() -> void:
	if testing_run and not surv_test:
		return
	var recs: Array = []
	for b in builds:
		if not (b is Dictionary) or not bool(b.get("alive", true)):
			continue
		recs.append({"k": str(b.get("kind", "wall")), "x": float(b["x"]), "y": float(b["y"]), "z": float(b["z"]), "r": float(b.get("ry", 0.0))})
	var pos: Array = [0.0, 0.0, 0.0]
	if player != null and is_instance_valid(player):
		pos = [player.global_position.x, player.global_position.y, player.global_position.z]
	var data := {"v": 1, "inv": inv, "stats": stats, "day": day_time, "pos": pos, "builds": recs, "role": role}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()

func _load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return false
	var d: Dictionary = parsed
	if d.get("inv") is Dictionary:
		var di: Dictionary = d["inv"]
		for k in inv.keys():
			inv[k] = int(di.get(k, 0))
	if d.get("stats") is Dictionary:
		var ds: Dictionary = d["stats"]
		for k in stats.keys():
			stats[k] = float(ds.get(k, 100.0))
	day_time = float(d.get("day", day_time))
	var bs = d.get("builds", [])
	if bs is Array:
		for rec in bs:
			if not (rec is Dictionary):
				continue
			_spawn_build(str(rec.get("k", "wall")), float(rec.get("x", 0.0)), float(rec.get("y", 0.0)), float(rec.get("z", 0.0)), float(rec.get("r", 0.0)))
	role = str(d.get("role", ""))
	_apply_role()
	var pp = d.get("pos", null)
	if pp is Array and pp.size() == 3 and player != null and is_instance_valid(player):
		player.global_position = Vector3(float(pp[0]), float(pp[1]) + 0.4, float(pp[2]))
	refresh_hud()
	return true

func restart_game() -> void:
	# a clean run: drop the save, then rebuild the world from scratch
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("try{window.__raft='';window.__end=0;}catch(e){}", true)
	get_tree().reload_current_scene()


func _nearest_pond_dist() -> float:
	var best := 9999.0
	if player == null or not is_instance_valid(player):
		return best
	for p in ponds:
		var d: float = Vector2(player.global_position.x - float(p["x"]), player.global_position.z - float(p["z"])).length()
		if d < best:
			best = d
	return best

func _update_fires(delta: float) -> void:
	# a fire that breathes: two out-of-step sines plus a slow wander so the light
	# never pulses like a metronome
	var t: float = float(Time.get_ticks_msec()) / 1000.0
	for b in builds:
		if not (b is Dictionary):
			continue
		if str(b.get("kind", "")) != "fire":
			continue
		var n = b.get("node", null)
		if n == null or not is_instance_valid(n) or not n.has_meta("firelight"):
			continue
		var fl = n.get_meta("firelight")
		if fl == null or not is_instance_valid(fl):
			continue
		var f: float = 0.86 + 0.10 * sin(t * 7.3 + float(b["x"])) + 0.06 * sin(t * 17.7 + float(b["z"]))
		fl.light_energy = 2.2 * f
		fl.position = Vector3(sin(t * 3.1) * 0.05, 0.55 + sin(t * 5.3) * 0.03, cos(t * 2.7) * 0.05)

func _update_hint() -> void:
	# teaching without a tutorial screen: one line that follows what he needs next
	if hud == null or player == null or not is_instance_valid(player):
		return
	if trail_msg != "" and Time.get_ticks_msec() < trail_msg_until:
		hud.hint.text = trail_msg
		hud.hint.modulate = Color(0.75, 0.92, 1.0, 0.96)
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.__toast=1;", true)
		return
	var nf := _night_f()
	var wet: bool = player.global_position.y < water_y + 0.06
	var msg := ""
	var col := Color(1, 1, 1, 0.80)
	var th: float = float(stats["thirst"])
	var hu: float = float(stats["hunger"])
	var pd: float = _nearest_pond_dist()
	if raft_done:
		msg = "الفصل الأول خلص - الطوف جاهز للبحر"
		col = Color(0.86, 0.95, 0.75, 0.95)
	elif wet and tide_f > 0.25:
		msg = "الموج بيسحبك - اطلع من الماية"
		col = Color(1.0, 0.72, 0.62, 0.95)
	elif th < 55.0:
		if pd < 6.0:
			msg = "اشرب من البركة"
		else:
			msg = "دوّر على بركة ماية - " + str(int(round(pd))) + " م"
		col = Color(0.72, 0.90, 1.0, 0.92)
	elif hu < 55.0:
		msg = "كل" if int(inv.get("meat", 0)) > 0 else "اصطاد حيوان تاكل"
		col = Color(1.0, 0.88, 0.70, 0.92)
	elif builds.is_empty():
		if int(inv.get("wood", 0)) < piece_cost("wall"):
			msg = "اضرب الشجر - الحاجز عايز خشب"
		else:
			msg = "ابني حاجز قبل الليل"
		col = Color(1.0, 0.92, 0.70, 0.90)
	elif nf > 0.35 and not _near_fire():
		msg = "ارجع جنب النار"
		col = Color(1.0, 0.85, 0.62, 0.92)
	elif act1_done and not raft_done:
		msg = "روح للطوف على الشط"
		col = Color(0.86, 0.95, 0.75, 0.92)
	elif trail_powered and not act1_done:
		msg = "روح للفنار"
		col = Color(0.72, 0.90, 1.0, 0.92)
	elif trail_found < 3:
		msg = "في حاجة بتلمع في الغابة - " + str(3 - trail_found) + " فاضلين"
		col = Color(0.72, 0.90, 1.0, 0.80)
	else:
		msg = "اسحب بإصبعك على الشاشة لتدوير الكاميرا"
		col = Color(1, 1, 1, 0.55)
	if hud.hint.text != msg:
		hud.hint.text = msg
	hud.hint.modulate = col

func _apply_hud() -> void:
	if not hud_dirty:
		return
	var now := Time.get_ticks_msec()
	if now - hud_last < 150:
		return
	hud_dirty = false
	hud_last = now
	_do_refresh_hud()

func _do_refresh_hud() -> void:
	if hud:
		hud.refresh()

func _make_preview() -> void:
	preview = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(CELL, 2.2, 0.22)
	preview.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.9, 0.4, 0.45)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	preview.material_override = m
	preview.visible = false
	add_child(preview)

func toggle_build_mode() -> void:
	build_mode = not build_mode
	preview.visible = build_mode
	if hud:
		hud.set_build_label(build_mode)

var wood_tex: ImageTexture

func _wood_texture() -> ImageTexture:
	if wood_tex:
		return wood_tex
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in range(n):
		for x in range(n):
			var plank := int(x / 11.0)
			var seam: float = 1.0 if (x % 11) == 0 else 0.0
			var grain: float = 0.55 + 0.45 * sin(float(y) * 0.35 + float(plank) * 1.7)
			var v: float = 0.72 + grain * 0.28 - seam * 0.45
			var tint: float = 0.92 + 0.08 * sin(float(plank) * 3.1)
			img.set_pixel(x, y, Color(0.52 * v * tint, 0.37 * v * tint, 0.21 * v * tint))
	wood_tex = ImageTexture.create_from_image(img)
	return wood_tex

func _wall_piece() -> MeshInstance3D:
	var g := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(CELL, 2.2, 0.22)
	g.mesh = bm
	var m: StandardMaterial3D = _pbr("wood_planks", Vector3(1.4, 1.4, 1.4), Color(1, 1, 1), 0.9)
	g.material_override = m
	return g

func piece_boxes(k: String) -> Array:
	var out: Array = []
	if k == "floor":
		out.append({"size": Vector3(CELL, 0.18, CELL), "pos": Vector3.ZERO})
	elif k == "ramp":
		out.append({"size": Vector3(CELL, 0.16, CELL * 1.15), "pos": Vector3.ZERO})
	elif k == "fire":
		out.append({"size": Vector3(0.66, 0.26, 0.66), "pos": Vector3(0.0, 0.13, 0.0)})
	elif k == "crop":
		# a planted plot: it does not block, you walk over it
		pass
	elif k == "door":
		var gw := 0.9
		var gh := 2.05
		var side: float = (CELL - gw) * 0.5
		out.append({"size": Vector3(side, 2.2, 0.22), "pos": Vector3(-(gw + side) * 0.5, 0.0, 0.0)})
		out.append({"size": Vector3(side, 2.2, 0.22), "pos": Vector3((gw + side) * 0.5, 0.0, 0.0)})
		out.append({"size": Vector3(gw, 2.2 - gh, 0.22), "pos": Vector3(0.0, 1.1 - (2.2 - gh) * 0.5, 0.0)})
	else:
		out.append({"size": Vector3(CELL, 2.2, 0.22), "pos": Vector3.ZERO})
	return out

func _piece_mesh(k: String) -> MeshInstance3D:
	var g := MeshInstance3D.new()
	var m: StandardMaterial3D = _pbr("wood_planks", Vector3(1.4, 1.4, 1.4), Color(1, 1, 1), 0.9)
	if k == "floor":
		var bm := BoxMesh.new()
		bm.size = Vector3(CELL, 0.18, CELL)
		g.mesh = bm
		g.material_override = m
		g.set_meta("yoff", 0.09)
		return g
	if k == "ramp":
		var bm := BoxMesh.new()
		bm.size = Vector3(CELL, 0.16, CELL * 1.15)
		g.mesh = bm
		g.material_override = m
		g.rotation.x = deg_to_rad(-24.0)
		g.set_meta("yoff", 0.56)
		return g
	if k == "crop":
		# a planted plot: a dark soil mound, a ring of leaves that starts as a
		# sprout and fills out as it grows, and a fruit cluster that only shows
		# when it is ripe. A ball on a square reads as a placeholder.
		var mound := MeshInstance3D.new()
		var mb := CylinderMesh.new()
		mb.top_radius = 0.32
		mb.bottom_radius = 0.62
		mb.height = 0.24
		mound.mesh = mb
		mound.material_override = _mat_c(Color(0.24, 0.16, 0.10), 1.0)
		mound.position = Vector3(0.0, 0.12, 0.0)
		g.add_child(mound)
		var leafm := _mat_c(Color(0.24, 0.55, 0.20), 0.85)
		var stem := MeshInstance3D.new()
		var stc := CylinderMesh.new()
		stc.top_radius = 0.035
		stc.bottom_radius = 0.06
		stc.height = 0.46
		stem.mesh = stc
		stem.material_override = _mat_c(Color(0.30, 0.44, 0.18), 0.9)
		stem.position = Vector3(0.0, 0.42, 0.0)
		g.add_child(stem)
		var leaves := Node3D.new()
		leaves.name = "leaves"
		leaves.position = Vector3(0.0, 0.36, 0.0)
		leaves.scale = Vector3.ONE * 0.45
		g.add_child(leaves)
		for li in range(6):
			var piv := Node3D.new()
			piv.rotation.y = float(li) * PI / 3.0 + 0.25
			leaves.add_child(piv)
			var lf := MeshInstance3D.new()
			var lb := BoxMesh.new()
			lb.size = Vector3(0.085, 0.09, 0.56)
			lf.mesh = lb
			lf.material_override = leafm
			lf.position = Vector3(0.0, 0.16, 0.24)
			lf.rotation.x = deg_to_rad(-30.0)
			piv.add_child(lf)
		var fruit := Node3D.new()
		fruit.name = "fruit"
		fruit.position = Vector3(0.0, 0.34, 0.0)
		fruit.visible = false
		g.add_child(fruit)
		var fm := _mat_c(Color(0.86, 0.20, 0.16), 0.55)
		for fi in range(3):
			var fsp := MeshInstance3D.new()
			var fs := SphereMesh.new()
			fs.radius = 0.085
			fs.height = 0.17
			fsp.mesh = fs
			fsp.material_override = fm
			var ang := float(fi) * TAU / 3.0
			fsp.position = Vector3(cos(ang) * 0.11, 0.06 + 0.02 * float(fi), sin(ang) * 0.11)
			fruit.add_child(fsp)
		g.set_meta("yoff", 0.0)
		return g
		return g
	if k == "door":
		# frame only: two posts and a lintel, with the leaf hung separately so it
		# can swing. A door that is drawn as a solid wall reads as a wall.
		var gw2 := 0.9
		var side2: float = (CELL - gw2) * 0.5
		var dm: StandardMaterial3D = _pbr("wood_planks", Vector3(1.4, 1.4, 1.4), Color(0.92, 0.92, 0.92), 0.9)
		var fparts := [
			{"s": Vector3(side2, 2.2, 0.22), "p": Vector3(-(gw2 + side2) * 0.5, 0.0, 0.0)},
			{"s": Vector3(side2, 2.2, 0.22), "p": Vector3((gw2 + side2) * 0.5, 0.0, 0.0)},
			{"s": Vector3(gw2, 0.15, 0.22), "p": Vector3(0.0, 1.025, 0.0)},
		]
		for fd in fparts:
			var fp := MeshInstance3D.new()
			var fb2 := BoxMesh.new()
			fb2.size = fd["s"]
			fp.mesh = fb2
			fp.material_override = dm
			fp.position = fd["p"]
			g.add_child(fp)
		g.set_meta("yoff", 1.1)
		return g
	if k == "fire":
		# a low ring of logs with a glowing core and a real light, so night reads
		var logm := StandardMaterial3D.new()
		logm.albedo_color = Color(0.30, 0.20, 0.12)
		logm.roughness = 1.0
		for i in range(4):
			var lg := MeshInstance3D.new()
			var lb := BoxMesh.new()
			lb.size = Vector3(0.62, 0.14, 0.14)
			lg.mesh = lb
			lg.material_override = logm
			lg.position = Vector3(0.0, 0.09, 0.0)
			lg.rotation.y = float(i) * PI * 0.25
			g.add_child(lg)
		var ember := MeshInstance3D.new()
		var eb := BoxMesh.new()
		eb.size = Vector3(0.26, 0.10, 0.26)
		ember.mesh = eb
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(1.0, 0.40, 0.06)
		em.emission_enabled = true
		em.emission = Color(1.0, 0.38, 0.05)
		em.emission_energy_multiplier = 2.2
		ember.material_override = em
		ember.position = Vector3(0.0, 0.16, 0.0)
		g.add_child(ember)
		for i in range(3):
			var fl2 := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			var hgt: float = 0.34 + 0.16 * float(i)
			cone.top_radius = 0.0
			cone.bottom_radius = 0.16 - 0.03 * float(i)
			cone.height = hgt
			cone.radial_segments = 8
			fl2.mesh = cone
			var fm := StandardMaterial3D.new()
			fm.albedo_color = Color(1.0, 0.62, 0.18)
			fm.emission_enabled = true
			fm.emission = Color(1.0, 0.55, 0.12)
			fm.emission_energy_multiplier = 3.4
			fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			fm.albedo_color.a = 0.85
			fl2.material_override = fm
			fl2.position = Vector3(-0.10 + 0.10 * float(i), 0.18 + hgt * 0.5, 0.06 * float(i) - 0.06)
			fl2.rotation.z = -0.14 + 0.14 * float(i)
			g.add_child(fl2)
		var fl := OmniLight3D.new()
		fl.light_color = Color(1.0, 0.62, 0.28)
		fl.light_energy = 2.2
		fl.omni_range = 7.0
		fl.position = Vector3(0.0, 0.55, 0.0)
		g.add_child(fl)
		g.set_meta("firelight", fl)
		g.set_meta("yoff", 0.0)
		return g
	if k == "door":
		# a real doorway: two posts and a lintel with a hole you can walk through
		for box in piece_boxes("door"):
			var part := MeshInstance3D.new()
			var pbm := BoxMesh.new()
			pbm.size = box["size"]
			part.mesh = pbm
			part.material_override = m
			part.position = box["pos"]
			g.add_child(part)
		g.set_meta("yoff", 1.1)
		return g
	var bm2 := BoxMesh.new()
	bm2.size = Vector3(CELL, 2.2, 0.22)
	g.mesh = bm2
	g.material_override = m
	g.set_meta("yoff", 1.1)
	return g

func compute_placement() -> Dictionary:
	var ry := snappedf(player.rotation.y, PI * 0.5)
	var fwd := Vector3(-sin(ry), 0.0, -cos(ry))
	var tx: float = player.global_position.x + fwd.x * 2.0
	var tz: float = player.global_position.z + fwd.z * 2.0
	var y := 0.0
	var best: Dictionary = {}
	var bd := 3.9
	for b in builds:
		var d: float = Vector2(b["x"] - tx, b["z"] - tz).length()
		if d < bd:
			bd = d
			best = b
	if not best.is_empty():
		var bry: float = best["ry"]
		var tX := cos(bry)
		var tZ := -sin(bry)
		var nX := sin(bry)
		var nZ := cos(bry)
		var par: float = absf(cos(ry - bry))
		if par > 0.72:
			var dT: float = (tx - best["x"]) * tX + (tz - best["z"]) * tZ
			var dN: float = (tx - best["x"]) * nX + (tz - best["z"]) * nZ
			if absf(dN) > absf(dT):
				var sg := 1.0 if dN >= 0.0 else -1.0
				tx = best["x"] + nX * CELL * sg
				tz = best["z"] + nZ * CELL * sg
			else:
				var sg2 := 1.0 if dT >= 0.0 else -1.0
				tx = best["x"] + tX * CELL * sg2
				tz = best["z"] + tZ * CELL * sg2
			ry = bry
			y = best["y"]
		else:
			var sg3 := 1.0 if ((tx - best["x"]) * tX + (tz - best["z"]) * tZ) >= 0.0 else -1.0
			var ex: float = best["x"] + tX * (CELL * 0.5) * sg3
			var ez: float = best["z"] + tZ * (CELL * 0.5) * sg3
			var ntX := cos(ry)
			var ntZ := -sin(ry)
			var sg4 := 1.0 if ((tx - ex) * ntX + (tz - ez) * ntZ) >= 0.0 else -1.0
			tx = ex + ntX * (CELL * 0.5) * sg4
			tz = ez + ntZ * (CELL * 0.5) * sg4
			y = best["y"]
	else:
		tx = round(tx / CELL) * CELL
		tz = round(tz / CELL) * CELL
		y = height_at(tx, tz)
	var ok := y > 0.3
	if ok:
		for b in builds:
			if Vector2(b["x"] - tx, b["z"] - tz).length() < 1.0:
				ok = false
				break
	if ok:
		for n in tree_nodes:
			if n["alive"] and Vector2(n["pos"].x - tx, n["pos"].z - tz).length() < 1.1:
				ok = false
				break
	if ok:
		for n in rock_nodes:
			if n["alive"] and Vector2(n["pos"].x - tx, n["pos"].z - tz).length() < 1.1:
				ok = false
				break
	if ok and inv["wood"] < 2:
		ok = false
	return {"x": tx, "y": y, "z": tz, "ry": ry, "ok": ok}

func _update_preview() -> void:
	if not build_mode or preview == null:
		return
	if preview_hide > 0.0:
		preview_hide -= get_process_delta_time()
		preview.visible = false
		return
	var pl := compute_placement()
	var px: float = pl["x"]
	var py: float = pl["y"]
	var pz: float = pl["z"]
	var pry: float = pl["ry"]
	preview.visible = true
	preview.position = Vector3(px, py + 1.1, pz)
	preview.rotation.y = pry
	var m := preview.material_override as StandardMaterial3D
	var pok: bool = pl["ok"]
	if pok:
		m.albedo_color = Color(0.3, 0.9, 0.4, 0.45)
	else:
		m.albedo_color = Color(0.95, 0.3, 0.3, 0.45)

func _spawn_build(k: String, px: float, py: float, pz: float, pry: float) -> Dictionary:
	var w := _piece_mesh(k)
	w.position = Vector3(px, py + float(w.get_meta("yoff", 1.1)), pz)
	w.rotation.y = pry
	add_child(w)
	var body := StaticBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	for box in piece_boxes(k):
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box["size"]
		cs.shape = shape
		cs.position = box["pos"]
		body.add_child(cs)
	w.add_child(body)
	var rec := {"x": px, "y": py, "z": pz, "ry": pry, "node": w, "kind": k, "alive": true}
	if k == "door":
		# the leaf hangs on the left post and swings out of the way when you
		# walk up to it; closed, it is what actually blocks the doorway
		var gw3 := 0.9
		var pivot := Node3D.new()
		pivot.position = Vector3(-gw3 * 0.5, 0.0, 0.0)
		w.add_child(pivot)
		var lm := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(gw3, 2.05, 0.10)
		lm.mesh = lb
		lm.material_override = _pbr("wood_planks", Vector3(1.4, 1.4, 1.4), Color(0.70, 0.56, 0.40), 0.9)
		lm.position = Vector3(gw3 * 0.5, -0.075, 0.0)
		pivot.add_child(lm)
		var knob := MeshInstance3D.new()
		var kb := BoxMesh.new()
		kb.size = Vector3(0.07, 0.07, 0.07)
		knob.mesh = kb
		knob.material_override = _mat_c(Color(0.85, 0.78, 0.45), 0.5)
		knob.position = Vector3(gw3 - 0.13, -0.05, 0.11)
		pivot.add_child(knob)
		var lbody := StaticBody3D.new()
		lbody.collision_layer = 4
		lbody.collision_mask = 0
		var lcs := CollisionShape3D.new()
		var lshape := BoxShape3D.new()
		lshape.size = Vector3(gw3, 2.05, 0.14)
		lcs.shape = lshape
		lcs.position = Vector3(gw3 * 0.5, -0.075, 0.0)
		lbody.add_child(lcs)
		pivot.add_child(lbody)
		rec["leaf"] = pivot
		rec["leaf_body"] = lbody
		rec["open"] = false
	if k == "crop":
		rec["grow"] = 0.0
		rec["ready"] = false
	if k == "wall":
		rec["hp"] = 100.0
	builds.append(rec)
	return rec

func place_piece() -> void:
	if not build_mode:
		return
	var pl := compute_placement()
	var pok: bool = pl["ok"]
	if not pok:
		return
	var cost := piece_cost(piece)
	if inv["wood"] < cost:
		var nm := piece
		for pd in PIECES:
			if str(pd["id"]) == piece:
				nm = str(pd["ar"])
		# a refused placement used to do nothing at all, which reads as a dead
		# button; say what is missing instead
		_say("محتاج %d خشب لـ%s - عندك %d" % [cost, nm, int(inv["wood"])], 2.5)
		return
	inv["wood"] -= cost
	_spawn_build(piece, float(pl["x"]), float(pl["y"]), float(pl["z"]), float(pl["ry"]))
	preview_hide = 0.8
	audio.play("build")
	refresh_hud()

func _process(delta: float) -> void:
	_auto_quality_tick(delta)
	_net_tick(delta)
	_perf_tick(delta)
	_beacon_tick(delta)
	_update_tree_lod(delta)
	_survival(delta)
	day_time += delta / DAY_LEN
	if day_time >= 1.0:
		day_time -= 1.0
	_update_sky()
	_waves(delta)
	_update_fires(delta)
	_update_hint()
	_trail_tick(delta)
	_down_tick(delta)
	_door_tick(delta)
	_crop_tick(delta)
	_berry_tick(delta)
	_update_animals(delta)
	_apply_hud()
	if Time.get_ticks_msec() - crumb_last > 2000:
		crumb_last = Time.get_ticks_msec()
		_crumb_flush()
	_update_preview()
	frames += 1
	if shot_path != "" and frames == 22:
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot_path)
		print("SHOT_SAVED ", shot_path)
		get_tree().quit()


func _demo2() -> void:
	await get_tree().create_timer(0.6).timeout
	# nature framing: no walls, animals close, camera level
	var base := Vector3(0.0, 0.0, 0.0)
	for n in tree_nodes:
		if n["pos"].distance_to(base) < 14.0 and n["alive"]:
			base = n["pos"]
			break
	player.global_position = Vector3(base.x + 7.0, height_at(base.x + 7.0, base.z + 7.0) + 1.0, base.z + 7.0)
	player.rotation.y = 0.0
	player.cam_yaw = 0.0
	player.cam_pitch = 0.10
	if animals.size() > 1:
		for k in range(2):
			var a: Dictionary = animals[k]
			var off := Vector3(-2.2 + 4.4 * k, 0, -5.0)
			a["pos"] = player.global_position + off
			a["root"].position = Vector3(a["pos"].x, height_at(a["pos"].x, a["pos"].z), a["pos"].z)
			a["root"].rotation.y = PI * 0.85 + 0.5 * k
	await get_tree().create_timer(0.4).timeout


func _skybench() -> void:
	testing_run = true
	await get_tree().create_timer(0.8).timeout
	day_time = 0.5
	await get_tree().create_timer(0.4).timeout
	# hide the world so the measurement is the sky pass alone
	for c in get_children():
		if c is Node3D and c != env_node:
			c.visible = false
	if hud != null:
		hud.visible = false
	var on_ms: Array = []
	var off_ms: Array = []
	for pass_i in range(3):
		for on in [1.0, 0.0]:
			if sky_mat != null:
				sky_mat.set_shader_parameter("clouds_on", on)
			for i in range(8):
				await get_tree().process_frame
			var t0: int = Time.get_ticks_usec()
			for i in range(20):
				await get_tree().process_frame
			var ms: float = float(Time.get_ticks_usec() - t0) / 20.0 / 1000.0
			if on > 0.5:
				on_ms.append(ms)
			else:
				off_ms.append(ms)
			print("SKYBENCH pass=", pass_i, " clouds_on=", on, " ms_per_frame=", "%.3f" % ms)
	var sa: float = 0.0
	var sb: float = 0.0
	for v in on_ms:
		sa += v
	for v in off_ms:
		sb += v
	sa /= float(max(on_ms.size(), 1))
	sb /= float(max(off_ms.size(), 1))
	print("SKYBENCH clouds_on_ms=", "%.3f" % sa, " clouds_off_ms=", "%.3f" % sb, " cloud_cost_ms=", "%.3f" % (sa - sb))
	if sky_mat != null:
		sky_mat.set_shader_parameter("clouds_on", 1.0)
	get_tree().quit()

func _firetest() -> void:
	testing_run = true
	surv_test = true
	await get_tree().create_timer(0.6).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12), Vector3(-18, 0, -14)]:
		var free := true
		for n in tree_nodes:
			if not (n is Dictionary) or not n.has("pos"):
				continue
			var np: Vector3 = n["pos"]
			if Vector2(np.x - cand.x, np.z - cand.z).length() < 7.0:
				free = false
				break
		if free:
			spot = cand
			break
	var gy: float = height_at(spot.x, spot.z)
	_spawn_build("fire", spot.x, gy, spot.z, 0.0)
	player.global_position = Vector3(spot.x + 1.6, gy + 0.6, spot.z)
	await get_tree().physics_frame
	await get_tree().physics_frame
	stats["hunger"] = 30.0
	stats["hp"] = 90.0
	inv["meat"] = 5
	var h_before: float = float(stats["hunger"])
	var near: bool = _near_fire()
	eat_food()
	print("FIRE near=", near, " hunger ", "%.1f" % h_before, " -> ", "%.1f" % float(stats["hunger"]), " meat=", inv["meat"])
	player.global_position = Vector3(spot.x + 14.0, height_at(spot.x + 14.0, spot.z) + 0.6, spot.z)
	await get_tree().physics_frame
	var near2: bool = _near_fire()
	var h2: float = float(stats["hunger"])
	eat_food()
	print("FIRE far near=", near2, " hunger ", "%.1f" % h2, " -> ", "%.1f" % float(stats["hunger"]), " meat=", inv["meat"])
	player.global_position = Vector3(spot.x + 1.9, gy + 0.6, spot.z + 0.9)
	player.rotation.y = -2.2
	day_time = 0.88
	await get_tree().create_timer(0.5).timeout
	var fcam := Camera3D.new()
	add_child(fcam)
	fcam.fov = 40.0
	var fbase := Vector3(spot.x, gy + 0.45, spot.z)
	fcam.global_position = fbase + Vector3(2.6, 1.5, 2.6)
	fcam.look_at(fbase)
	fcam.current = true
	await get_tree().create_timer(0.4).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/fire_night.png")
	print("SHOT_SAVED /downloads/fire_night.png sun_up=", sun_up)
	get_tree().quit()

func _survtest() -> void:
	testing_run = true
	surv_test = true
	await get_tree().create_timer(0.6).timeout
	stats["hunger"] = 100.0
	stats["thirst"] = 100.0
	stats["hp"] = 100.0
	var h0: float = float(stats["hunger"])
	for i in range(120):
		await get_tree().process_frame
	print("SURV hunger ", "%.1f" % h0, " -> ", "%.1f" % float(stats["hunger"]), " thirst=", "%.1f" % float(stats["thirst"]), " hp=", "%.1f" % float(stats["hp"]))
	stats["hunger"] = 0.0
	stats["thirst"] = 0.0
	stats["hp"] = 3.0
	var d0: int = deaths
	var hp_before: float = float(stats["hp"])
	for i in range(900):
		await get_tree().process_frame
		if deaths > d0:
			break
	print("SURV starve hp ", "%.1f" % hp_before, " -> ", "%.1f" % float(stats["hp"]), " deaths=", deaths, " respawned=", deaths > d0, " pos=", player.global_position)
	# save -> change -> load
	inv["wood"] = 77
	inv["meat"] = 12
	_spawn_build("floor", 3.0, height_at(3.0, 3.0), 3.0, 0.0)
	_spawn_build("wall", 5.4, height_at(5.4, 3.0), 3.0, 0.0)
	var nb: int = builds.size()
	_save_game()
	print("SAVE exists=", FileAccess.file_exists(SAVE_PATH), " builds=", nb)
	for b in builds:
		var nd: Node = b.get("node", null)
		if nd != null and is_instance_valid(nd):
			nd.queue_free()
	builds.clear()
	inv["wood"] = 0
	inv["meat"] = 0
	var loaded: bool = _load_game()
	var walls := 0
	for b in builds:
		if str(b.get("kind", "")) == "wall":
			walls += 1
	print("LOAD ok=", loaded, " wood=", inv["wood"], " meat=", inv["meat"], " builds=", builds.size(), " walls=", walls, " hp=", "%.1f" % float(stats["hp"]))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	print("SURV cleanup save_removed=", not FileAccess.file_exists(SAVE_PATH))
	get_tree().quit()

func _lhshot() -> void:
	testing_run = true
	await get_tree().create_timer(1.0).timeout
	var lp: Vector3 = lighthouse_pos
	var dir := Vector3(-lp.x, 0.0, -lp.z).normalized()
	var cam2 := Camera3D.new()
	cam2.fov = 62.0
	cam2.far = 400.0
	add_child(cam2)
	for pair in [[78.0, 26.0, "/downloads/lighthouse_far.png"], [26.0, 6.0, "/downloads/lighthouse.png"]]:
		var back: float = float(pair[0])
		var up: float = float(pair[1])
		var eye: Vector3 = lp + dir * back + Vector3(0.0, up, 0.0)
		cam2.global_position = eye
		cam2.look_at(lp + Vector3(0.0, 13.0, 0.0), Vector3.UP)
		cam2.make_current()
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png(String(pair[2]))
		print("SHOT_SAVED ", String(pair[2]), " from=", eye, " lighthouse=", lp)
	get_tree().quit()

func _watertest() -> void:
	testing_run = true
	await get_tree().create_timer(1.0).timeout
	print("WATER bake_ms=", "%.2f" % water_bake_ms, " mesh_verts=", (water_near.mesh as ArrayMesh).surface_get_array_len(0) if water_near != null and water_near.mesh != null else -1)
	# stand on the beach looking out to sea
	var spot := Vector3(0, 0, 0)
	var best := 99.0
	for ix in range(-24, 25):
		for iz in range(-24, 25):
			var x: float = float(ix) * 3.0
			var z: float = float(iz) * 3.0
			var h: float = height_at(x, z)
			var d: float = absf(h - 1.4)
			if d < best and Vector2(x, z).length() > 30.0:
				best = d
				spot = Vector3(x, h, z)
	player.global_position = Vector3(spot.x, spot.y + 0.6, spot.z)
	player.cam_yaw = atan2(-spot.x, -spot.z)
	player.cam_pitch = -0.10
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/water_view.png")
	print("SHOT_SAVED /downloads/water_view.png at ", spot)
	var t := 0.0
	var t0: int = Time.get_ticks_usec()
	var frames := 0
	while t < 3.0:
		_waves(0.016)
		t += 0.016
		frames += 1
	_bake_water()
	print("WATER warm_bake_ms=", "%.2f" % water_bake_ms)
	print("WATER rebakes_over_3s=", frames, " final_bake_ms=", "%.2f" % water_bake_ms, " water_y=", "%.3f" % water_y)
	get_tree().quit()

func _herdtest() -> void:
	testing_run = true
	await get_tree().create_timer(0.8).timeout
	player.global_position = Vector3(0.0, 60.0, 0.0)
	var t := 0.0
	while t < 20.0:
		_update_animals(0.05)
		t += 0.05
	var spread := {}
	for h in ["cow", "horse", "zebra", "fox"]:
		var c := Vector3.ZERO
		var n := 0
		var mx := 0.0
		for a in animals:
			if str(a.get("herd", "")) != h or not bool(a.get("alive", false)):
				continue
			c += Vector3(a["pos"])
			n += 1
		if n == 0:
			continue
		c = c / float(n)
		for a in animals:
			if str(a.get("herd", "")) != h or not bool(a.get("alive", false)):
				continue
			mx = maxf(mx, Vector2(Vector3(a["pos"]).x - c.x, Vector3(a["pos"]).z - c.z).length())
		spread[h] = snappedf(mx, 0.1)
	var wet_n := 0
	for a in animals:
		if bool(a.get("alive", false)) and height_at(Vector3(a["pos"]).x, Vector3(a["pos"]).z) < 0.55:
			wet_n += 1
	print("HERD spread_after_20s=", spread, " in_water=", wet_n)
	# walk the player up to the first cow and see whether its whole herd bolts
	var target = null
	for a in animals:
		if str(a.get("herd", "")) == "cow":
			target = a
			break
	if target != null:
		var tp: Vector3 = target["pos"]
		player.global_position = Vector3(tp.x + 2.5, tp.y + 1.0, tp.z + 2.5)
		t = 0.0
		while t < 1.6:
			_update_animals(0.05)
			t += 0.05
		var flee_n := 0
		var states: Array = []
		for a in animals:
			if str(a.get("herd", "")) != "cow":
				continue
			states.append(str(a["state"]))
			if str(a["state"]) == "flee":
				flee_n += 1
		print("HERD alarm_cows_fleeing=", flee_n, " states=", states)
		# run away and check they stop and watch instead of running forever
		player.global_position = Vector3(tp.x + 60.0, 2.0, tp.z + 60.0)
		t = 0.0
		while t < 6.0:
			_update_animals(0.05)
			t += 0.05
		var st2: Array = []
		for a in animals:
			if str(a.get("herd", "")) == "cow":
				st2.append(str(a["state"]))
		print("HERD after_escape_states=", st2)
		# stand back and photograph the herd
		var c0: Vector3 = Vector3(0, 0, 0)
		var n0 := 0
		for a in animals:
			if str(a.get("herd", "")) == "horse":
				c0 += Vector3(a["pos"])
				n0 += 1
		if n0 > 0:
			c0 = c0 / float(n0)
			player.global_position = Vector3(c0.x + 11.0, height_at(c0.x + 11.0, c0.z + 11.0) + 0.6, c0.z + 11.0)
			player.cam_yaw = PI * 0.25
			player.cam_pitch = -0.12
			await get_tree().create_timer(1.2).timeout
			get_viewport().get_texture().get_image().save_png("/downloads/herd.png")
			print("SHOT_SAVED /downloads/herd.png herd_centre=", c0)
	get_tree().quit()

func _drinktest() -> void:
	testing_run = true
	await get_tree().create_timer(0.8).timeout
	print("DRINK ponds=", ponds.size())
	if ponds.is_empty():
		get_tree().quit()
		return
	var p: Dictionary = ponds[0]
	player.global_position = Vector3(float(p["x"]) + 1.0, float(p["y"]) + 0.4, float(p["z"]))
	stats["thirst"] = 20.0
	await get_tree().physics_frame
	print("DRINK near_pond=", _near_pond())
	drink_water()
	print("DRINK thirst_after=", "%.1f" % float(stats["thirst"]))
	player.global_position = Vector3(float(p["x"]) + 40.0, 3.0, float(p["z"]) + 40.0)
	await get_tree().physics_frame
	var before: float = float(stats["thirst"])
	drink_water()
	print("DRINK far_near_pond=", _near_pond(), " thirst ", "%.1f" % before, " -> ", "%.1f" % float(stats["thirst"]))
	get_tree().quit()

func _walktest() -> void:
	testing_run = true
	await get_tree().create_timer(0.8).timeout
	var start: Vector3 = player.global_position
	player.move_in = Vector2(0.0, -1.0)
	var marks: Array = []
	var prev: Vector3 = start
	for i in range(10):
		await get_tree().physics_frame
		await get_tree().physics_frame
		var d: float = Vector2(player.global_position.x - prev.x, player.global_position.z - prev.z).length()
		marks.append(snappedf(d / (2.0 / 60.0), 0.01))
		prev = player.global_position
	print("WALK per_0.033s_speeds=", marks)
	player.move_in = Vector2.ZERO
	var stop_from: Vector3 = player.global_position
	var glide := 0.0
	for i in range(12):
		await get_tree().physics_frame
		glide = Vector2(player.global_position.x - stop_from.x, player.global_position.z - stop_from.z).length()
	print("WALK stop_glide_m=", "%.3f" % glide, " total_moved=", "%.2f" % Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length())
	get_tree().quit()

func _wavetest() -> void:
	testing_run = true
	await get_tree().create_timer(0.6).timeout
	day_time = 0.92
	var spot := Vector3.ZERO
	var lowest := 999.0
	var best_d := 999.0
	for ix in range(-20, 21):
		for iz in range(-20, 21):
			var x: float = float(ix) * 4.0
			var z: float = float(iz) * 4.0
			var h: float = height_at(x, z)
			var d: float = absf(h - 0.10)
			if d < best_d:
				best_d = d
				lowest = h
				spot = Vector3(x, h, z)
	print("WAVE beach_h=", "%.3f" % lowest, " at ", spot)
	player.global_position = Vector3(spot.x, lowest + 0.05, spot.z)
	stats["hp"] = 100.0
	var t := 0.0
	while t < 13.0:
		_waves(0.05)
		t += 0.05
	player.cam_pitch = -0.05
	await get_tree().create_timer(0.7).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/wave_night.png")
	print("SHOT_SAVED /downloads/wave_night.png")
	print("WAVE night_wet hp=", "%.1f" % float(stats["hp"]), " water_y=", "%.3f" % water_y, " tide_f=", "%.2f" % tide_f, " hits=", wave_hits)
	# now stand on a built floor well above the water and repeat
	var fy: float = water_y + 0.9
	_spawn_build("floor", spot.x, fy, spot.z, 0.0)
	player.global_position = Vector3(spot.x, fy + 0.05, spot.z)
	stats["hp"] = 100.0
	var hits_before: int = wave_hits
	t = 0.0
	while t < 13.0:
		_waves(0.05)
		t += 0.05
	print("WAVE on_floor hp=", "%.1f" % float(stats["hp"]), " water_y=", "%.3f" % water_y, " new_hits=", wave_hits - hits_before)
	# daytime must be calm
	day_time = 0.5
	t = 0.0
	while t < 20.0:
		_waves(0.05)
		t += 0.05
	player.global_position = Vector3(spot.x, lowest + 0.05, spot.z)
	stats["hp"] = 100.0
	t = 0.0
	while t < 13.0:
		_waves(0.05)
		t += 0.05
	print("WAVE day_wet hp=", "%.1f" % float(stats["hp"]), " water_y=", "%.3f" % water_y, " tide_f=", "%.2f" % tide_f)
	get_tree().quit()

func _dragtest() -> void:
	await get_tree().create_timer(0.9).timeout
	var pos := Vector2(900, 400)
	var before: float = player.cam_yaw
	print("DRAGTEST vp=", get_viewport().get_visible_rect().size, " win=", DisplayServer.window_get_size(),
		" stick=", hud.stick_center, " instick=", hud._in_stick(pos), " over=", hud._over_button(pos),
		" btn_count=", hud.buttons.size())
	var t := InputEventScreenTouch.new()
	t.index = 1
	t.pressed = true
	t.position = pos
	Input.parse_input_event(t)
	for i in range(6):
		var d := InputEventScreenDrag.new()
		d.index = 1
		d.position = pos + Vector2(i * 20, 0)
		d.relative = Vector2(20, 0)
		Input.parse_input_event(d)
	var u := InputEventScreenTouch.new()
	u.index = 1
	u.pressed = false
	u.position = pos + Vector2(120, 0)
	Input.parse_input_event(u)
	await get_tree().process_frame
	await get_tree().process_frame
	print("DRAGTEST cam_id=", hud.cam_id, " before=", "%.4f" % before, " after=", "%.4f" % player.cam_yaw,
		" delta=", "%.4f" % (player.cam_yaw - before))
	var mid: float = player.cam_yaw
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.relative = Vector2(120, 0)
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)
	await get_tree().process_frame
	print("DRAGTEST mouse delta=", "%.4f" % (player.cam_yaw - mid))
	# stick phase: a drag that starts on the joystick must move the player, not the camera
	var cam_before_stick: float = player.cam_yaw
	var sc := Vector2(DisplayServer.window_get_size()) / get_viewport().get_visible_rect().size
	var p0: Vector2 = hud.stick_center * sc
	var st := InputEventScreenTouch.new()
	st.index = 2
	st.pressed = true
	st.position = p0
	Input.parse_input_event(st)
	for i in range(4):
		var sd := InputEventScreenDrag.new()
		sd.index = 2
		sd.position = p0 + Vector2(0, -18 * (i + 1))
		sd.relative = Vector2(0, -18)
		Input.parse_input_event(sd)
	# while a finger owns the stick, a mouse-move (Chrome sends one with every touch)
	# must not touch the camera
	var cam_before_mouse: float = player.cam_yaw
	var mm2 := InputEventMouseMotion.new()
	mm2.position = p0
	mm2.relative = Vector2(60, 40)
	mm2.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm2)
	await get_tree().process_frame
	print("MIXTEST cam_moved_while_walking=", "%.4f" % (player.cam_yaw - cam_before_mouse))
	var pos_before: Vector3 = player.global_position
	var tc0: int = hud.touch_count
	for i in range(40):
		await get_tree().physics_frame
	print("STICKTEST instick=", hud._in_stick(p0 / sc), " touches=", tc0, "->", hud.touch_count, " stick_id=", hud.stick_id,
		" cam_id=", hud.cam_id, " move_in=", player.move_in,
		" moved=", "%.2f" % (player.global_position - pos_before).length(),
		" cam_moved=", "%.4f" % (player.cam_yaw - cam_before_stick))
	get_tree().quit()

func _pickershot() -> void:
	await get_tree().create_timer(0.8).timeout
	hud.build_tag = BUILD_TAG
	hud.coop_create.connect(_coop_create)
	hud.coop_join.connect(_coop_join)
	hud.show_picker(func(b: String, o: int): player.apply_look(b, o))
	hud.show_coop_status("الرمز: 1234")
	await get_tree().create_timer(1.0).timeout
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png("/downloads/picker_coop.png")
	print("SHOT_SAVED picker_coop")
	get_tree().quit()

func _skyshot() -> void:
	await get_tree().create_timer(1.2).timeout
	for pair in [[0.365, -0.62, "/downloads/skyz_a_morning.png"], [0.5, -0.62, "/downloads/skyz_b_noon.png"], [0.741, -0.28, "/downloads/skyz_c_dusk.png"], [0.875, -0.55, "/downloads/skyz_d_night.png"]]:
		day_time = float(pair[0])
		player.cam_pitch = float(pair[1])
		await get_tree().create_timer(0.9).timeout
		var img: Image = get_viewport().get_texture().get_image()
		img.save_png(String(pair[2]))
		print("SHOT_SAVED ", String(pair[2]), " t=", "%.3f" % float(pair[0]), " cloud_cover=", "%.2f" % (sky_mat.get_shader_parameter("cloud_cover") if sky_mat != null else -1.0))
	get_tree().quit()

func _walltest() -> void:
	await get_tree().create_timer(0.6).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12), Vector3(-18, 0, -14)]:
		var free := true
		for n in tree_nodes:
			if not (n is Dictionary) or not n.has("pos"):
				continue
			var np: Vector3 = n["pos"]
			if Vector2(np.x - cand.x, np.z - cand.z).length() < 7.0:
				free = false
				break
		if free:
			spot = cand
			break
	var gy: float = height_at(spot.x, spot.z)
	_spawn_build("floor", spot.x, gy, spot.z, 0.0)
	_spawn_build("wall", spot.x, gy, spot.z + 2.6, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	player.global_position = Vector3(spot.x, gy + 0.2, spot.z - 1.0)
	player.cam_yaw = PI
	player.rotation.y = PI
	player.move_in = Vector2(0.0, -1.0)
	for i in range(90):
		await get_tree().physics_frame
	var stopped_z: float = player.global_position.z - spot.z
	print("WALL stopped_at_z=", "%.3f" % stopped_z, " wall_center_z=2.600", " gap=", "%.3f" % (2.6 - stopped_z), " (wall half 0.11 + body 0.36 = 0.47 expected)")
	player.move_in = Vector2.ZERO
	var wood_before: int = inv["wood"]
	var n_before: int = builds.size()
	on_swing()
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("WALL after_swing builds=", builds.size(), " of ", n_before, " wood ", wood_before, " -> ", inv["wood"])
	var still := 0
	for b in builds:
		if str(b.get("kind", "")) == "wall" and bool(b.get("alive", true)):
			still += 1
	print("WALL walls_left=", still)
	# door must stay passable: swap in a door and walk the same line
	_spawn_build("door", spot.x, gy, spot.z + 2.6, 0.0)
	await get_tree().physics_frame
	player.global_position = Vector3(spot.x, gy + 0.2, spot.z - 1.0)
	player.move_in = Vector2(0.0, -1.0)
	for i in range(70):
		await get_tree().physics_frame
	print("DOOR passed_to_z=", "%.3f" % (player.global_position.z - spot.z), " x_drift=", "%.3f" % (player.global_position.x - spot.x), " builds=", builds.size(), " (through 2.6 means passable)")
	for b in builds:
		var nn: Node = b.get("node", null)
		var nshapes := 0
		if nn != null and is_instance_valid(nn):
			for ch in nn.get_children():
				if ch is StaticBody3D:
					nshapes = ch.get_child_count()
		print("DOOR piece kind=", str(b.get("kind", "?")), " alive=", bool(b.get("alive", true)), " shapes=", nshapes, " at z=", "%.2f" % (float(b["z"]) - spot.z))
	player.move_in = Vector2.ZERO
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 45.0
	var base := Vector3(spot.x, gy + 1.2, spot.z + 1.0)
	cam.global_position = base + Vector3(4.6, 1.4, -1.0)
	cam.look_at(base)
	cam.current = true
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/wall_test.png")
	print("SHOT_SAVED /downloads/wall_test.png")
	get_tree().quit()

func _surf(x: float, z: float, from_y: float) -> float:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return -1.0e9
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, from_y - 8.0, z), 4)
	var res: Dictionary = space.intersect_ray(q)
	if res.is_empty() or not res.has("position"):
		return -1.0e9
	var p: Vector3 = res["position"]
	return p.y

func _ramptest() -> void:
	await get_tree().create_timer(0.6).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12), Vector3(-18, 0, -14), Vector3(6, 0, 16)]:
		var free := true
		for n in tree_nodes:
			if not (n is Dictionary) or not n.has("pos"):
				continue
			var np: Vector3 = n["pos"]
			if Vector2(np.x - cand.x, np.z - cand.z).length() < 7.0:
				free = false
				break
		if free:
			spot = cand
			break
	var gy: float = height_at(spot.x, spot.z)
	_spawn_build("floor", spot.x, gy, spot.z, 0.0)
	_spawn_build("ramp", spot.x, gy, spot.z + CELL, 0.0)
	_spawn_build("floor", spot.x, gy + 1.12, spot.z + CELL * 2.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var z0: float = spot.z - 1.2
	var zz: float = z0
	while zz <= spot.z + CELL * 3.0:
		var h := _surf(spot.x, zz, gy + 3.5)
		print("RAMP z=", "%.2f" % (zz - spot.z), " surface_above_base=", "%.3f" % (h - gy), " terrain=", "%.3f" % height_at(spot.x, zz))
		zz += 0.4
	player.global_position = Vector3(spot.x, gy + 0.05, z0)
	player.cam_yaw = PI
	player.rotation.y = PI
	player.move_in = Vector2(0.0, -1.0)
	var peak := -1.0e9
	for i in range(160):
		await get_tree().physics_frame
		peak = maxf(peak, player.global_position.y - gy)
		if i % 20 == 0:
			var surf := _surf(spot.x, player.global_position.z, gy + 3.5)
			print("WALK i=", i, " z=", "%.2f" % (player.global_position.z - spot.z), " y_above_base=", "%.3f" % (player.global_position.y - gy), " surface=", "%.3f" % (surf - gy), " feet_minus_surface=", "%.3f" % (player.global_position.y - surf), " grounded=", player.grounded)
	print("WALK end z=", "%.2f" % (player.global_position.z - spot.z), " y_above_base=", "%.3f" % (player.global_position.y - gy), " peak=", "%.3f" % peak, " grounded=", player.grounded)
	player.move_in = Vector2.ZERO
	player.global_position = Vector3(spot.x, gy + 1.0, spot.z + CELL * 1.45)
	for i in range(6):
		await get_tree().physics_frame
	print("POSE mid_ramp y_above_base=", "%.3f" % (player.global_position.y - gy), " surface=", "%.3f" % (_surf(spot.x, player.global_position.z, gy + 3.5) - gy), " grounded=", player.grounded)
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 42.0
	var base := Vector3(spot.x, gy + 1.1, spot.z + CELL * 1.45)
	cam.global_position = base + Vector3(5.2, 1.6, 1.6)
	cam.look_at(base)
	cam.current = true
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/ramp_test.png")
	print("SHOT_SAVED /downloads/ramp_test.png")
	get_tree().quit()

func _swingshot() -> void:
	await get_tree().create_timer(1.0).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12)]:
		var free := true
		for n in tree_nodes:
			if Vector2(n["pos"].x - cand.x, n["pos"].z - cand.z).length() < 8.0:
				free = false
				break
		if free:
			spot = cand
			break
	player.global_position = Vector3(spot.x, height_at(spot.x, spot.z), spot.z)
	player.rotation.y = 0.0
	player.cam_yaw = 0.0
	player.move_in = Vector2(0.0, -1.0)
	await get_tree().create_timer(0.5).timeout
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 42.0
	var base: Vector3 = player.global_position + Vector3(0, 1.0, 0)
	cam.global_position = base + Vector3(2.4, 0.6, 2.8)
	cam.look_at(base)
	cam.current = true
	on_swing()
	await get_tree().create_timer(0.12).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/swing_run.png")
	print("SHOT_SAVED /downloads/swing_run.png moving=", player.move_in)
	player.move_in = Vector2.ZERO
	get_tree().quit()

func _faulttest() -> void:
	await get_tree().create_timer(1.0).timeout
	var saved_player = player
	player = null
	on_swing()
	player = saved_player
	print("FAULT null_player ok")
	var ap_saved = player.char_ap
	player.char_ap = null
	on_swing()
	player.char_ap = ap_saved
	print("FAULT null_anim ok")
	hit_tree({})
	hit_rock({})
	hit_animal({})
	print("FAULT empty_targets ok")
	hit_tree({"hp": 1, "pos": Vector3.ZERO, "inst": 99999, "alive": true, "parts": []})
	print("FAULT bad_index ok")
	_hide_instance({"pos": Vector3.ZERO, "inst": -5, "parts": ["x", 3]}, "tree")
	print("FAULT bad_parts ok")
	audio.play("does_not_exist")
	print("FAULT missing_sound ok")
	if animals.size() > 0:
		var rt = animals[0].get("root")
		if rt != null and is_instance_valid(rt):
			rt.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		on_swing()
		print("FAULT freed_animal ok")
	animals.clear()
	for i in range(6):
		on_swing()
		await get_tree().process_frame
	print("FAULT empty_animals ok frames=", frames)
	await get_tree().create_timer(0.5).timeout
	print("FAULT alive frames=", frames, " fps=", Engine.get_frames_per_second())
	get_tree().quit()

func _gridcheck() -> void:
	var worst := 0.0
	var worst_at := Vector3.ZERO
	var worst_low := 0.0
	for i in range(4000):
		var x := randf_range(-HALF, HALF)
		var z := randf_range(-HALF, HALF)
		var d: float = height_raw(x, z) - height_at(x, z)
		if absf(d) > absf(worst):
			worst = d
			worst_at = Vector3(x, 0, z)
		if d < worst_low:
			worst_low = d
	print("GRID worst_abs=", "%.3f" % worst, " at ", worst_at, " worst_below=", "%.3f" % worst_low)
	# sample the shoreline band
	var max_shore := 0.0
	for i in range(2000):
		var x := randf_range(-HALF, HALF)
		var z := randf_range(-HALF, HALF)
		var hr: float = height_raw(x, z)
		if absf(hr) < 0.6:
			max_shore = maxf(max_shore, absf(hr - height_at(x, z)))
	print("GRID shore_max_delta=", "%.3f" % max_shore)
	get_tree().quit()

func _feettest() -> void:
	await get_tree().create_timer(1.0).timeout
	# find a steep spot and a flat spot
	var steep := Vector3.ZERO
	var best := 0.0
	for i in range(120):
		var x := randf_range(-30.0, 30.0)
		var z := randf_range(-30.0, 30.0)
		var h0 := height_at(x, z)
		var h1 := height_at(x + 1.0, z)
		var h2 := height_at(x, z + 1.0)
		var grad := Vector2(h1 - h0, h2 - h0).length()
		if grad > best:
			best = grad
			steep = Vector3(x, 0, z)
	for spot in [steep, Vector3(0, 0, 0)]:
		player.global_position = Vector3(spot.x, height_at(spot.x, spot.z), spot.z)
		player.move_in = Vector2.ZERO
		await get_tree().create_timer(1.2).timeout
		var h := height_at(player.global_position.x, player.global_position.z)
		var cr: Node3D = player.get("char_root")
		var feet := 1e9
		var sk := cr.find_child("Skeleton3D", true, false) as Skeleton3D
		if sk != null:
			for i in range(sk.get_bone_count()):
				var bn := sk.get_bone_name(i).to_lower()
				if bn.begins_with("foot") or bn.begins_with("ball") or bn.begins_with("toe"):
					var gp: Vector3 = sk.global_transform * sk.get_bone_global_pose(i).origin
					feet = minf(feet, gp.y)
		print("TEST spot=", spot, " grad=", "%.2f" % best, " terrain_grid=", "%.3f" % h, " terrain_raw=", "%.3f" % height_raw(player.global_position.x, player.global_position.z), " delta_raw_vs_mesh=", "%.3f" % (height_raw(player.global_position.x, player.global_position.z) - h), " player_y=", "%.3f" % player.global_position.y, " char_root_y=", "%.3f" % cr.position.y, " scale=", "%.3f" % cr.scale.y, " feet_world_y=", "%.3f" % feet, " feet_minus_terrain=", "%.3f" % (feet - h), " fixed=", player.get("foot_fixed"))
	# now reproduce a body swap, the path the picker uses
	player.global_position = Vector3(0, height_at(0, 0), 0)
	await get_tree().create_timer(0.8).timeout
	player.apply_look("f", 2)
	await get_tree().create_timer(1.2).timeout
	var h2 := height_at(player.global_position.x, player.global_position.z)
	var cr2: Node3D = player.get("char_root")
	var feet2 := 1e9
	var sk2 := cr2.find_child("Skeleton3D", true, false) as Skeleton3D
	for i in range(sk2.get_bone_count()):
		var bn := sk2.get_bone_name(i).to_lower()
		if bn.begins_with("foot") or bn.begins_with("ball") or bn.begins_with("toe"):
			var gp: Vector3 = sk2.global_transform * sk2.get_bone_global_pose(i).origin
			feet2 = minf(feet2, gp.y)
	player.move_in = Vector2(0.0, -1.0)
	await get_tree().create_timer(1.0).timeout
	player.move_in = Vector2.ZERO
	await get_tree().create_timer(0.3).timeout
	h2 = height_at(player.global_position.x, player.global_position.z)
	feet2 = 1e9
	for i in range(sk2.get_bone_count()):
		var bn3 := sk2.get_bone_name(i).to_lower()
		if bn3.begins_with("foot") or bn3.begins_with("ball") or bn3.begins_with("toe"):
			var gp3: Vector3 = sk2.global_transform * sk2.get_bone_global_pose(i).origin
			feet2 = minf(feet2, gp3.y)
	print("TEST after_walk terrain=", "%.3f" % h2, " player_y=", "%.3f" % player.global_position.y, " char_root_y=", "%.3f" % cr2.position.y, " feet_minus_terrain=", "%.3f" % (feet2 - h2))
	var camx := Camera3D.new()
	add_child(camx)
	camx.fov = 45.0
	var basex: Vector3 = player.global_position + Vector3(0, 1.0, 0)
	camx.global_position = basex + Vector3(2.6, 0.7, 3.0)
	camx.look_at(basex)
	camx.current = true
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/feet_check.png")
	print("SHOT_SAVED /downloads/feet_check.png")
	print("TEST after_swap terrain=", "%.3f" % h2, " player_y=", "%.3f" % player.global_position.y, " char_root_y=", "%.3f" % cr2.position.y, " scale=", "%.3f" % cr2.scale.y, " feet=", "%.3f" % feet2, " feet_minus_terrain=", "%.3f" % (feet2 - h2))
	await get_tree().create_timer(0.2).timeout
	get_tree().quit()

func _floortest() -> void:
	await get_tree().create_timer(0.9).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12)]:
		var free := true
		for n in tree_nodes:
			if Vector2(n["pos"].x - cand.x, n["pos"].z - cand.z).length() < 8.0:
				free = false
				break
		if free:
			spot = cand
			break
	var gy: float = height_at(spot.x, spot.z)
	piece = "floor"
	var w := _piece_mesh("floor")
	w.position = Vector3(spot.x, gy + float(w.get_meta("yoff", 0.09)), spot.z)
	add_child(w)
	builds.append({"x": spot.x, "y": gy, "z": spot.z, "ry": 0.0, "node": w, "kind": "floor"})
	player.global_position = Vector3(spot.x, gy, spot.z + 2.6)
	player.cam_yaw = 0.0
	await get_tree().create_timer(0.3).timeout
	player.move_in = Vector2(0.0, -1.0)
	await get_tree().create_timer(0.55).timeout
	player.move_in = Vector2.ZERO
	await get_tree().create_timer(0.4).timeout
	var py: float = player.global_position.y
	print("TEST floor_terrain=", gy, " floor_top=", gy + 0.18, " player_y=", py, " standing_on_floor=", py > gy + 0.12)
	get_viewport().get_texture().get_image().save_png("/downloads/floor_test.png")
	print("SHOT_SAVED /downloads/floor_test.png")
	get_tree().quit()

func _longsoak() -> void:
	print("SOAK long start")
	await get_tree().create_timer(1.2).timeout
	var t0 := Time.get_ticks_msec()
	for cyc in range(10):
		player.move_in = Vector2(0.0, -1.0)
		player.sprinting = cyc % 2 == 0
		for k in range(6):
			on_swing()
			await get_tree().create_timer(0.55).timeout
		if cyc < 5:
			inv["wood"] = 500
			if not build_mode:
				toggle_build_mode()
			for b in range(4):
				place_piece()
				await get_tree().create_timer(0.05).timeout
		var fps := Engine.get_frames_per_second()
		var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var orph := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
		var mem := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
		print("SOAK cyc=", cyc, " t=", int((Time.get_ticks_msec() - t0) / 1000), "s frames=", frames, " fps=", fps, " nodes=", nodes, " orphans=", orph, " mem_mb=", "%.1f" % mem, " builds=", builds.size(), " animals=", animals.size())
	player.move_in = Vector2.ZERO
	player.sprinting = false
	await get_tree().create_timer(0.5).timeout
	print("SOAK long done frames=", frames, " crumb=", crumb_buf.size() if crumb_buf is Array else -1)
	get_tree().quit()

func _soak() -> void:
	print("SOAK start")
	player.move_in = Vector2(0.0, 1.0)
	player.sprinting = true
	for i in range(60):
		on_swing()
		await get_tree().create_timer(0.05).timeout
	print("SOAK stress1 ok")
	await get_tree().create_timer(1.0).timeout
	player.move_in = Vector2(0.0, 1.0)
	await get_tree().create_timer(2.0).timeout
	player.sprinting = true
	await get_tree().create_timer(2.0).timeout
	print("SOAK walked")
	player.sprinting = false
	for i in range(6):
		on_swing()
		await get_tree().create_timer(0.35).timeout
	print("SOAK swung")
	player.move_in = Vector2.ZERO
	await get_tree().create_timer(0.4).timeout
	toggle_build_mode()
	await get_tree().create_timer(0.8).timeout
	on_swing()
	await get_tree().create_timer(0.6).timeout
	toggle_build_mode()
	print("SOAK build")
	# kill the nearest animal
	var near := _nearest_animal(400.0)
	if not near.is_empty():
		for i in range(6):
			hit_animal(near)
			await get_tree().create_timer(0.1).timeout
	print("SOAK animal dead=", not near.get("alive", true))
	# both bodies through the picker path
	player.apply_look("f", 2)
	await get_tree().create_timer(1.2).timeout
	print("SOAK female clip=", player.get("char_state"))
	player.apply_look("m", 1)
	await get_tree().create_timer(1.2).timeout
	print("SOAK male clip=", player.get("char_state"))
	player.move_in = Vector2(0.0, -1.0)
	await get_tree().create_timer(2.0).timeout
	on_swing()
	await get_tree().create_timer(1.0).timeout
	player.move_in = Vector2.ZERO
	print("SOAK done frames=", frames)
	get_tree().quit()

func _animalshot() -> void:
	await get_tree().create_timer(0.9).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12), Vector3(-6, 0, -14), Vector3(20, 0, 0)]:
		var free := true
		for n in tree_nodes:
			if Vector2(n["pos"].x - cand.x, n["pos"].z - cand.z).length() < 9.0:
				free = false
				break
		if free:
			spot = cand
			break
	player.global_position = Vector3(spot.x, height_at(spot.x, spot.z), spot.z)
	player.cam_yaw = 0.0
	player.cam_pitch = 0.12
	var seen := {}
	var k := 0
	for a in animals:
		var kd: String = a["kind"]
		if seen.has(kd):
			continue
		seen[kd] = true
		var off := Vector3(-3.6 + 2.6 * k, 0, -6.2)
		a["pos"] = player.global_position + off
		a["dir"] = Vector3(0, 0, 1)
		a["timer"] = 9.0
		var rt: Node3D = a["root"]
		rt.position = Vector3(a["pos"].x, height_at(a["pos"].x, a["pos"].z), a["pos"].z)
		rt.rotation.y = 0.0
		k += 1
	await get_tree().create_timer(1.1).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("/downloads/animals.png")
	print("TEST species=", seen.keys(), " animals=", animals.size())
	player.move_in = Vector2(0.0, 1.0)
	await get_tree().create_timer(0.6).timeout
	var l1: float = _char_bone(player)
	player.swing_anim()
	await get_tree().create_timer(0.18).timeout
	var l2: float = _char_bone(player)
	await get_tree().create_timer(0.18).timeout
	var l3: float = _char_bone(player)
	print("TEST swing_walk leg=", l1, " -> ", l2, " -> ", l3, " loco=", player.get("char_state"), " swinging=", float(player.get("swing_t")) > 0.0)
	player.move_in = Vector2.ZERO
	print("SHOT_SAVED /downloads/animals.png")
	get_tree().quit()

func _pickshot() -> void:
	await get_tree().create_timer(1.4).timeout
	var i1 := get_viewport().get_texture().get_image()
	i1.save_png("/downloads/pick_menu.png")
	print("SHOT_SAVED /downloads/pick_menu.png")
	if hud != null and hud.picker != null:
		hud._pick_body("f")
		hud._pick_outfit(1)
		hud._pick_confirm()
	await get_tree().create_timer(1.0).timeout
	var i2 := get_viewport().get_texture().get_image()
	i2.save_png("/downloads/pick_girl.png")
	print("TEST pick body=", player.get("char_body"), " outfit=", player.get("char_outfit"), " clip=", player.get("char_state"))
	print("SHOT_SAVED /downloads/pick_girl.png")
	get_tree().quit()

func _char_bone(p: Node) -> float:
	var cr: Node = p.get("char_root")
	if cr == null:
		return 0.0
	var sk := cr.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null:
		return 0.0
	var idx := -1
	for i in range(sk.get_bone_count()):
		var bn := sk.get_bone_name(i).to_lower()
		if bn.contains("thigh_l") or bn.contains("upperleg_l") or bn.contains("calf_l"):
			idx = i
			break
	if idx < 0:
		idx = mini(20, sk.get_bone_count() - 1)
	return sk.get_bone_pose_rotation(idx).get_euler().x

func _charshot() -> void:
	await get_tree().create_timer(0.9).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12), Vector3(-6, 0, -14), Vector3(20, 0, 0)]:
		var free := true
		for n in tree_nodes:
			if Vector2(n["pos"].x - cand.x, n["pos"].z - cand.z).length() < 9.0:
				free = false
				break
		if free:
			spot = cand
			break
	player.global_position = Vector3(spot.x, height_at(spot.x, spot.z), spot.z)
	player.cam_yaw = 0.0
	player.cam_pitch = 0.02
	player.move_in = Vector2(0.0, 1.0)
	await get_tree().create_timer(1.3).timeout
	var b1: float = _char_bone(player)
	var i1 := get_viewport().get_texture().get_image()
	i1.save_png("/downloads/char_walk.png")
	await get_tree().create_timer(0.4).timeout
	var b2: float = _char_bone(player)
	print("TEST char_walk bone=", b1, " -> ", b2, " clip=", player.get("char_state"))
	player.move_in = Vector2.ZERO
	await get_tree().create_timer(0.3).timeout
	player.rotation.y = PI
	player.swing_anim()
	await get_tree().create_timer(0.18).timeout
	var i2 := get_viewport().get_texture().get_image()
	i2.save_png("/downloads/char_swing.png")
	print("TEST char_swing clip=", player.get("char_state"))
	var i3 := get_viewport().get_texture().get_image()
	i3.save_png("/downloads/char_swing2.png")
	print("SHOT_SAVED /downloads/char_walk.png /downloads/char_swing.png")
	get_tree().quit()

func _pieceshot() -> void:
	await get_tree().create_timer(1.0).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12), Vector3(-6, 0, -14)]:
		var free := true
		for n in tree_nodes:
			if Vector2(n["pos"].x - cand.x, n["pos"].z - cand.z).length() < 9.0:
				free = false
				break
		if free:
			spot = cand
			break
	player.global_position = Vector3(spot.x, height_at(spot.x, spot.z), spot.z + 5.0)
	player.rotation.y = 0.0
	var kinds := ["wall", "door", "crop", "fire"]
	for i in range(kinds.size()):
		var w := _piece_mesh(kinds[i])
		w.position = Vector3(spot.x - 3.6 + float(i) * 2.4, height_at(spot.x, spot.z) + float(w.get_meta("yoff", 1.1)), spot.z)
		add_child(w)
		print("PIECE ", kinds[i], " at ", w.position)
	# a ripe crop beside the sprout, so both states are in one frame
	var rc := _spawn_build("crop", spot.x - 6.2, height_at(spot.x - 6.2, spot.z), spot.z, 0.0)
	rc["grow"] = 1.0
	rc["ready"] = true
	var rn = rc.get("node")
	if rn != null and is_instance_valid(rn):
		var lv = rn.get_node_or_null("leaves")
		if lv != null and lv is Node3D:
			(lv as Node3D).scale = Vector3.ONE
		var fr2 = rn.get_node_or_null("fruit")
		if fr2 != null and fr2 is Node3D:
			(fr2 as Node3D).visible = true
	await get_tree().create_timer(0.6).timeout
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 46.0
	var base := Vector3(spot.x, height_at(spot.x, spot.z) + 1.2, spot.z)
	cam.global_position = base + Vector3(0.0, 1.4, 7.4)
	cam.look_at(base)
	cam.current = true
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/pieces.png")
	print("SHOT_SAVED /downloads/pieces.png")
	get_tree().quit()

func _catshot() -> void:
	await get_tree().create_timer(1.0).timeout
	hud.show_catalogue()
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/cat_menu.png")
	print("SHOT_SAVED /downloads/cat_menu.png")
	get_tree().quit()

func _colltest() -> void:
	await get_tree().create_timer(0.9).timeout
	var t: Dictionary = tree_nodes[0]
	var tp: Vector3 = t["pos"]
	var rad: float = float(t["rad"])
	# stand 2.4 m south of the trunk and walk straight into it
	player.global_position = Vector3(tp.x, height_at(tp.x, tp.z + 2.4), tp.z + 2.4)
	player.cam_yaw = 0.0
	await get_tree().create_timer(0.3).timeout
	var start_d: float = Vector2(player.global_position.x - tp.x, player.global_position.z - tp.z).length()
	player.move_in = Vector2(0.0, -1.0)
	for k in range(6):
		await get_tree().create_timer(0.4).timeout
		var dk: float = Vector2(player.global_position.x - tp.x, player.global_position.z - tp.z).length()
		print("  step ", k, " d=", dk)
	var d: float = Vector2(player.global_position.x - tp.x, player.global_position.z - tp.z).length()
	print("TEST trunk_radius=", rad, " start_d=", start_d, " end_d=", d, " blocked=", d > rad)
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 42.0
	var base: Vector3 = player.global_position + Vector3(0, 1.0, 0)
	cam.global_position = base + Vector3(2.2, 0.9, 2.6)
	cam.look_at(base)
	cam.current = true
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/coll_test.png")
	print("SHOT_SAVED /downloads/coll_test.png")
	get_tree().quit()

func _clothshot() -> void:
	await get_tree().create_timer(0.9).timeout
	var spot := Vector3(0, 0, 0)
	for cand in [Vector3(0, 0, 0), Vector3(9, 0, -9), Vector3(-12, 0, 6), Vector3(14, 0, 12), Vector3(-6, 0, -14), Vector3(20, 0, 0)]:
		var free := true
		for n in tree_nodes:
			if Vector2(n["pos"].x - cand.x, n["pos"].z - cand.z).length() < 9.0:
				free = false
				break
		if free:
			spot = cand
			break
	player.global_position = Vector3(spot.x, height_at(spot.x, spot.z), spot.z)
	player.rotation.y = 0.0
	player.move_in = Vector2.ZERO
	await get_tree().create_timer(0.8).timeout
	for c in player.get("cloth"):
		var mi: Node3D = c["mi"]
		print("CLOTH ", mi.mesh.get_class(), " at ", mi.global_transform.origin, " size=", (mi.mesh as Mesh).get_aabb().size)
	print("PLAYER at ", player.global_position)
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 38.0
	var base: Vector3 = player.global_position + Vector3(0, 0.95, 0)
	cam.global_position = base + Vector3(0, 0.1, 3.2)
	cam.look_at(base)
	cam.current = true
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/cloth_front.png")
	cam.global_position = base + Vector3(3.2, 0.1, 0)
	cam.look_at(base)
	await get_tree().create_timer(0.25).timeout
	get_viewport().get_texture().get_image().save_png("/downloads/cloth_side.png")
	print("SHOT_SAVED /downloads/cloth_front.png /downloads/cloth_side.png")
	get_tree().quit()

func _chopshot() -> void:
	await get_tree().create_timer(0.5).timeout
	var t: Dictionary = tree_nodes[0]
	var tp: Vector3 = t["pos"]
	player.global_position = Vector3(tp.x, height_at(tp.x, tp.z + 2.3), tp.z + 2.3)
	player.rotation.y = 0.0
	player.cam_yaw = 0.0
	player.cam_pitch = 0.06
	await get_tree().create_timer(0.4).timeout
	var img_a := get_viewport().get_texture().get_image()
	img_a.save_png("/downloads/chopA.png")
	for i in range(6):
		on_swing()
		await get_tree().create_timer(0.45).timeout
	# let the LOD pass tick several times over the felled tree
	await get_tree().create_timer(2.4).timeout
	var img_b := get_viewport().get_texture().get_image()
	img_b.save_png("/downloads/chopB.png")
	print("TEST chop alive=", t["alive"], " hp=", t["hp"], " wood=", inv["wood"], " dead=", tree_nodes.filter(func(n): return not n["alive"]).size())
	print("SHOT_SAVED /downloads/chopA.png /downloads/chopB.png")
	get_tree().quit()

func _perf() -> void:
	await get_tree().create_timer(1.5).timeout
	var prim := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var dc := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var obj := Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	print("PERF primitives=", prim, " draw_calls=", dc, " objects=", obj)
	await get_tree().create_timer(0.5).timeout
	print("PERF2 primitives=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), " draw_calls=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
