extends CharacterBody3D

const WALK := 4.4
var sprint_mult := 1.75
const JUMP_V := 7.4
const GRAV := 26.0
const LIMIT := 66.5

var main: Node3D
var cam: Camera3D
var cam_yaw := 0.0
var cam_pitch := 0.07
var cam_pos := Vector3.ZERO
var move_in := Vector2.ZERO
var step_t := 0.0
var sprinting := false
var cycle := 0.0
var last_drag_ms := -9999
var grounded := true
var rig := {}
var vis_meshes: Array = []
var char_ap: AnimationPlayer = null
var char_root: Node3D = null
var vy := 0.0
var swing_t := 0.0
var swing_started := false

func _ready() -> void:
	process_priority = 100
	_build_rig()
	swing_ap = null
	foot_fixed = false
	for c in cloth:
		var m0: Node = c.get("mi")
		if m0 != null and is_instance_valid(m0):
			m0.queue_free()
	cloth.clear()
	_try_model_body()
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.far = 420.0
	cam.near = 0.3
	add_child(cam)
	cam_pos = global_position + Vector3(0.0, 3.0, 6.0)

func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _box(size: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	vis_meshes.append(mi)
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c, 0.9)
	return mi

func _sphere(r: float, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	vis_meshes.append(mi)
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	mi.mesh = sm
	mi.material_override = _mat(c, 0.85)
	return mi

func _build_rig() -> void:
	var shirt := Color(0.16, 0.42, 0.78)
	var skin := Color(0.88, 0.70, 0.54)
	var pants := Color(0.16, 0.22, 0.34)
	var hair := Color(0.13, 0.10, 0.08)
	var body := Node3D.new()
	add_child(body)
	rig["body"] = body
	var hip := Node3D.new()
	hip.position.y = 0.84
	body.add_child(hip)
	var torso := _box(Vector3(0.58, 0.66, 0.34), shirt)
	torso.position.y = 0.33
	hip.add_child(torso)
	var belt := _box(Vector3(0.60, 0.10, 0.36), Color(0.42, 0.29, 0.18))
	belt.position.y = 0.02
	hip.add_child(belt)
	var chest := Node3D.new()
	chest.position.y = 0.66
	hip.add_child(chest)
	var neck := _box(Vector3(0.16, 0.10, 0.16), skin)
	neck.position.y = 0.04
	chest.add_child(neck)
	var head := _sphere(0.23, skin)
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
	cap.material_override = _mat(hair, 0.95)
	cap.position.y = 0.29
	chest.add_child(cap)
	for sx in [-1.0, 1.0]:
		var eye := _box(Vector3(0.055, 0.05, 0.03), Color(0.10, 0.09, 0.08))
		eye.position = Vector3(0.085 * sx, 0.28, -0.21)
		chest.add_child(eye)
	var arms := {}
	for sx in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(0.37 * sx, 0.58, 0.0)
		hip.add_child(shoulder)
		var upper := _box(Vector3(0.15, 0.32, 0.17), shirt)
		upper.position.y = -0.16
		shoulder.add_child(upper)
		var elbow := Node3D.new()
		elbow.position.y = -0.32
		shoulder.add_child(elbow)
		var fore := _box(Vector3(0.14, 0.30, 0.16), skin)
		fore.position.y = -0.15
		elbow.add_child(fore)
		var hand := _box(Vector3(0.13, 0.11, 0.15), skin)
		hand.position.y = -0.34
		elbow.add_child(hand)
		arms["L" if sx < 0.0 else "R"] = [shoulder, elbow]
	var legs := {}
	for sx in [-1.0, 1.0]:
		var hipj := Node3D.new()
		hipj.position = Vector3(0.15 * sx, -0.02, 0.0)
		hip.add_child(hipj)
		var thigh := _box(Vector3(0.19, 0.38, 0.21), pants)
		thigh.position.y = -0.19
		hipj.add_child(thigh)
		var knee := Node3D.new()
		knee.position.y = -0.38
		hipj.add_child(knee)
		var shin := _box(Vector3(0.17, 0.34, 0.19), pants)
		shin.position.y = -0.17
		knee.add_child(shin)
		var foot := _box(Vector3(0.18, 0.10, 0.28), Color(0.11, 0.09, 0.07))
		foot.position = Vector3(0.0, -0.38, -0.05)
		knee.add_child(foot)
		legs["L" if sx < 0.0 else "R"] = [hipj, knee]
	rig = {"body": body, "hip": hip, "chest": chest, "head": head, "arms": arms, "legs": legs}

const PIECE_LAYER := 4

func _piece_surface(x: float, z: float, from_y: float, to_y: float) -> float:
	# highest built-piece surface in this column, straight down. This is the same
	# geometry the player sees: the collision box under every placed piece.
	if main == null or not is_inside_tree():
		return -1.0e9
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return -1.0e9
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, to_y, z), PIECE_LAYER)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	var res: Dictionary = space.intersect_ray(q)
	if res.is_empty():
		return -1.0e9
	if not res.has("position"):
		return -1.0e9
	var p: Vector3 = res["position"]
	return p.y

func _push_out_solids() -> void:
	# walls and door posts are solid: the player cannot walk through his own
	# shelter, a door gap stays passable, and a swing takes any piece back down
	if main == null:
		return
	var r := 0.36
	for b in main.builds:
		if not (b is Dictionary):
			continue
		var k: String = str(b.get("kind", ""))
		if k != "wall":
			continue
		if not bool(b.get("alive", true)):
			continue
		if not b.has("x") or not b.has("y") or not b.has("z"):
			continue
		var bx: float = float(b["x"])
		var by: float = float(b["y"])
		var bz: float = float(b["z"])
		var a: float = float(b.get("ry", 0.0))
		var c: float = cos(a)
		var sn: float = sin(a)
		var boxes: Array = main.piece_boxes(k)
		for box in boxes:
			if not (box is Dictionary):
				continue
			var sz: Vector3 = box["size"]
			var lp: Vector3 = box.get("pos", Vector3.ZERO)
			var cy: float = by + 1.1 + lp.y
			var box_top: float = cy + sz.y * 0.5
			var box_bot: float = cy - sz.y * 0.5
			if box_top <= global_position.y + 0.05:
				continue
			if box_bot > global_position.y + 1.35:
				continue
			var wcx: float = bx + lp.x * c + lp.z * sn
			var wcz: float = bz - lp.x * sn + lp.z * c
			var wx: float = global_position.x - wcx
			var wz: float = global_position.z - wcz
			var lx: float = wx * c - wz * sn
			var lz: float = wx * sn + wz * c
			var hx: float = sz.x * 0.5
			var hz: float = sz.z * 0.5
			var qx: float = clampf(lx, -hx, hx)
			var qz: float = clampf(lz, -hz, hz)
			var dx: float = lx - qx
			var dz: float = lz - qz
			var d2: float = dx * dx + dz * dz
			var px := 0.0
			var pz := 0.0
			if d2 > 0.000001:
				if d2 >= r * r:
					continue
				var d: float = sqrt(d2)
				var push: float = (r - d) / d
				px = dx * push
				pz = dz * push
			else:
				var pen_n: float = hz - absf(lz)
				var pen_t: float = hx - absf(lx)
				if pen_n <= pen_t:
					pz = (r + pen_n) * (1.0 if lz >= 0.0 else -1.0)
				else:
					px = (r + pen_t) * (1.0 if lx >= 0.0 else -1.0)
			global_position.x += px * c + pz * sn
			global_position.z += -px * sn + pz * c

var move_vel := Vector3.ZERO
var last_mspeed := 0.0
var crumb_watch := 0

func _physics_process(delta: float) -> void:
	if main == null:
		return
	var g: float = main.height_at(global_position.x, global_position.z)
	var piece_top: float = _piece_surface(global_position.x, global_position.z, global_position.y + 1.3, g - 0.6)
	if piece_top > -1.0e8 and piece_top > g and piece_top <= global_position.y + 0.62:
		g = piece_top
	var fwd := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var dir := Vector3.ZERO
	if move_in.length() > 0.12:
		dir = (fwd * (-move_in.y) + right * move_in.x).normalized()
	var in_water := g < 0.2
	var speed := WALK
	if sprinting and not in_water:
		speed *= sprint_mult
	if in_water:
		speed *= 0.45
	# weight: he leans into a start and settles into a stop instead of snapping
	var target: Vector3 = dir * speed
	var rate: float = 16.0 if dir.length() > 0.0 else 20.0
	if in_water:
		rate *= 0.6
	move_vel = move_vel.move_toward(target, rate * delta)
	var mspeed: float = move_vel.length()
	if mspeed > 0.35 and last_mspeed <= 0.35 and main != null and main.has_method("_crumb"):
		main._crumb("move_start")
		crumb_watch = 30
	if crumb_watch > 0:
		crumb_watch -= 1
		if main != null and main.has_method("_crumb"):
			main._crumb("M1_input")
	last_mspeed = mspeed
	if mspeed > 0.05:
		global_position += move_vel * delta
	if dir.length() > 0.0:
		rotation.y = atan2(-dir.x, -dir.z)
	if mspeed > 0.6 and grounded:
		step_t += delta
		var stride: float = (0.32 if sprinting else 0.46) * clampf(WALK / maxf(mspeed, 0.1), 0.55, 1.6)
		if step_t > stride:
			step_t = 0.0
			if main != null and main.audio != null:
				main.audio.play("step_water" if in_water else "step_grass")
				if main.has_method("spawn_dust"):
					main.spawn_dust(global_position, in_water)
	else:
		step_t = 0.0
	global_position.x = clampf(global_position.x, -LIMIT, LIMIT)
	global_position.z = clampf(global_position.z, -LIMIT, LIMIT)
	if main != null:
		for n in main.tree_nodes:
			var tp: Vector3 = n["pos"]
			var r: float = float(n.get("rad", 0.3)) + 0.36
			var dx: float = global_position.x - tp.x
			var dz: float = global_position.z - tp.z
			var d2: float = dx * dx + dz * dz
			if d2 < r * r and d2 > 0.0001:
				var dd: float = sqrt(d2)
				var push: float = (r - dd) / dd
				global_position.x += dx * push
				global_position.z += dz * push
	if crumb_watch > 0 and main != null and main.has_method("_crumb"):
		main._crumb("M2_solids")
	_push_out_solids()
	# re-resolve the standing surface at the position we actually ended up at, so a
	# frame of movement up a ramp does not leave the feet a few centimetres inside it
	if crumb_watch > 0 and main != null and main.has_method("_crumb"):
		main._crumb("M3_ground")
	var g2: float = main.height_at(global_position.x, global_position.z)
	var top2: float = _piece_surface(global_position.x, global_position.z, global_position.y + 1.3, g2 - 0.6)
	if top2 > -1.0e8 and top2 > g2 and top2 <= global_position.y + 0.62:
		g2 = top2
	g = g2
	if crumb_watch > 0 and main != null and main.has_method("_crumb"):
		main._crumb("M4_snap")
	if grounded:
		global_position.y = g
		if global_position.y - g > 0.55:
			grounded = false
	else:
		vy -= GRAV * delta
		global_position.y += vy * delta
		if global_position.y <= g:
			global_position.y = g
			vy = 0.0
			grounded = true
	if global_position.y < -0.6:
		global_position.y = -0.6

func swing_anim() -> void:
	swing_t = 0.32
	swing_started = false

func jump() -> void:
	if grounded:
		grounded = false
		vy = JUMP_V

func drag(rel: Vector2) -> void:
	cam_yaw -= rel.x * 0.0062
	cam_pitch = clampf(cam_pitch + rel.y * 0.0038, -0.62, 0.92)
	last_drag_ms = Time.get_ticks_msec()

func _fix_feet() -> void:
	# keep the lowest foot bone on the player origin, every frame, so a body swap
	# or a clip change cannot leave the model hanging above the ground
	pf += 1
	if pf < 4 or char_root == null or not is_instance_valid(char_root):
		return
	var sk := char_root.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null:
		return
	# during locomotion the walk clip owns the body's vertical motion. Chasing
	# the lowest foot every frame used to drag the whole body up and down with
	# the swinging legs, which read as the character shaking while he walked.
	if move_vel.length() > 0.35 and not legacy_feet:
		char_root.position.y = clampf(foot_off, -0.45, 0.45)
		return
	var lowest := 1e9
	for i in range(sk.get_bone_count()):
		var bn := sk.get_bone_name(i).to_lower()
		if bn.begins_with("foot") or bn.begins_with("ball") or bn.begins_with("toe"):
			var gp: Vector3 = sk.global_transform * sk.get_bone_global_pose(i).origin
			var rel_y: float = gp.y - global_position.y
			if rel_y < lowest:
				lowest = rel_y
	if lowest > 1e8:
		return
	dbg_lowest = lowest
	if legacy_feet:
		if absf(lowest) > 0.03:
			char_root.position.y -= lowest
			foot_fixed = true
		return
	# ease toward the offset that puts the standing foot on the origin instead
	# of snapping to it, so a single odd frame cannot move the body
	var base_low: float = lowest - char_root.position.y
	var target: float = -base_low
	foot_off = clampf(lerpf(foot_off, target, 1.0 - exp(-6.0 * get_process_delta_time())), -0.45, 0.45)
	if absf(foot_off) > 0.002:
		char_root.position.y = foot_off
		foot_fixed = true

func _upper_swing_override() -> void:
	# additive arm swing on top of the running clip: no second AnimationPlayer,
	# the bone pose the animation just wrote is rotated a bit further each frame
	if char_root == null or not is_instance_valid(char_root):
		return
	var sk := char_root.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null:
		return
	var pr: float = 1.0 - clampf(swing_t / 0.32, 0.0, 1.0)
	var arc: float = sin(pr * PI)
	if arc <= 0.002:
		return
	var plan := [["upperarm_r", -1.75], ["lowerarm_r", -0.85], ["clavicle_r", -0.30], ["spine_02", 0.16], ["upperarm_l", 0.22]]
	for e in plan:
		var bi := sk.find_bone(str(e[0]))
		if bi < 0:
			continue
		var q: Quaternion = sk.get_bone_pose_rotation(bi)
		sk.set_bone_pose_rotation(bi, q * Quaternion(Vector3(1, 0, 0), float(e[1]) * arc))

func _process(delta: float) -> void:
	if crumb_watch > 0 and main != null and main.has_method("_crumb"):
		main._crumb("M5_feet")
	_fix_feet()
	if crumb_watch > 0 and main != null and main.has_method("_crumb"):
		main._crumb("M6_cloth")
	_update_clothing()
	if swing_t > 0.0:
		swing_t -= delta
	var moving := move_vel.length() > 0.35
	var running := sprinting and move_vel.length() > WALK * 1.05
	cycle += delta * (13.5 if running else 9.0) * clampf(move_vel.length() / WALK, 0.0, 2.0)
	_animate(moving, running, delta)
	var fwd := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
	var aspect := 16.0 / 9.0
	var vp := get_viewport()
	if vp:
		var sz := vp.get_visible_rect().size
		if sz.y > 1.0:
			aspect = sz.x / sz.y
	var dist := 5.4
	var hgt := 2.9
	if aspect < 0.85:
		dist = 7.6
		hgt = 3.9
	elif aspect < 1.2:
		dist = 6.4
		hgt = 3.3
	var horiz := dist * cos(cam_pitch)
	var vert := hgt + dist * sin(cam_pitch)
	var pivot := global_position + Vector3(0.0, 1.35, 0.0)
	var want := pivot - fwd * horiz + Vector3(0.0, vert - 1.35, 0.0)
	var gy: float = main.height_at(want.x, want.z) + 0.7
	if want.y < gy:
		want.y = gy
	if main != null and main.has_method("canopy_lift"):
		# a tree between the camera and the player hides the player, so lift the
		# camera over that canopy instead of looking through leaves
		var lift_y: float = main.canopy_lift(pivot, want)
		if lift_y > want.y and lift_y < want.y + 14.0:
			# over the canopy AND closer in, so the lens is not under its edge
			var flat := Vector3(want.x - pivot.x, 0.0, want.z - pivot.z) * 0.6
			want = Vector3(pivot.x + flat.x, lift_y + 1.7, pivot.z + flat.z)
	if crumb_watch > 0 and main != null and main.has_method("_crumb"):
		main._crumb("M7_camera")
	cam_pos = cam_pos.lerp(want, 1.0 - exp(-9.0 * delta))
	cam.global_position = cam_pos
	cam.look_at(pivot, Vector3.UP)
	if moving and not running and Time.get_ticks_msec() - last_drag_ms > 1400:
		var target_yaw := atan2(-sin(rotation.y) * -1.0, 0.0)
		var d := wrapf(rotation.y - cam_yaw, -PI, PI)
		cam_yaw += d * minf(1.0, delta * 1.5)

func _animate(moving: bool, running: bool, delta: float) -> void:
	var amp := 1.0 if moving else 0.0
	var sw := sin(cycle)
	var sw2 := sin(cycle + PI)
	var hip: Node3D = rig["hip"]
	var chest: Node3D = rig["chest"]
	var legs: Dictionary = rig["legs"]
	var arms: Dictionary = rig["arms"]
	if grounded:
		legs["L"][0].rotation.x = sw * 0.75 * amp
		legs["R"][0].rotation.x = sw2 * 0.75 * amp
		legs["L"][1].rotation.x = maxf(0.0, -sw) * 0.9 * amp
		legs["R"][1].rotation.x = maxf(0.0, -sw2) * 0.9 * amp
		arms["L"][0].rotation.x = sw2 * 0.6 * amp
		arms["R"][0].rotation.x = sw * 0.6 * amp
		if swing_t > 0.0:
			arms["R"][0].rotation.x = -1.9 * (swing_t / 0.32)
		arms["L"][1].rotation.x = -0.25 * amp
		arms["R"][1].rotation.x = -0.25 * amp
		hip.position.y = 0.84 + absf(sw) * 0.04 * amp
		chest.rotation.x = 0.14 if running else 0.0
	else:
		legs["L"][0].rotation.x = lerp(legs["L"][0].rotation.x, -0.55, 0.2)
		legs["R"][0].rotation.x = lerp(legs["R"][0].rotation.x, 0.35, 0.2)
		legs["L"][1].rotation.x = lerp(legs["L"][1].rotation.x, 0.7, 0.2)
		legs["R"][1].rotation.x = lerp(legs["R"][1].rotation.x, 0.5, 0.2)
		arms["L"][0].rotation.x = lerp(arms["L"][0].rotation.x, -0.9, 0.2)
		arms["R"][0].rotation.x = lerp(arms["R"][0].rotation.x, -0.9, 0.2)
	if char_ap != null:
		var in_water3: bool = main.height_at(global_position.x, global_position.z) < 0.2
		var swinging_now: bool = swing_t > 0.0 and not moving
		if swinging_now:
			var sp3: float = 1.0
			if char_clips.has("swing"):
				var an3: Animation = char_ap.get_animation(char_clips["swing"])
				if an3 != null and an3.length > 0.05:
					sp3 = clampf(an3.length / 0.55, 0.8, 2.2)
			_char_play("swing", 0.06, sp3)
			return
		if swing_t <= 0.0:
			swing_started = false
		if swing_t > 0.0 and moving:
			_upper_swing_override()
		if in_water3:
			_char_play("swim", 0.2, 1.0)
		elif not grounded:
			_char_play("air", 0.12, 1.0)
		elif moving:
			if running:
				_char_play("sprint", 0.18, 1.0)
			else:
				_char_play("run", 0.18, 1.0)
		else:
			_char_play("idle", 0.2, 1.0)
	if not moving:
		var br := sin(Time.get_ticks_msec() / 900.0) * 0.02
		chest.rotation.x = br
		hip.position.y = 0.84 + br * 0.5


const CHAR_PATH := "res://assets/models/char/mp_man_v2.glb"
const CHAR_F_PATH := "res://assets/models/char/mp_woman_v2.glb"
const CLIP_SOURCE := "res://assets/models/char/ual1.glb"
var char_state := ""
var foot_fixed := false
var pf := 0
var foot_off := 0.0
var dbg_lowest := 0.0
var legacy_feet := false
var char_clips := {}
var char_body := "m"
var swing_ap: AnimationPlayer = null
var char_outfit := 0
# no skin-like tones: the whole body takes the colour, so a tan swatch reads as a naked body
const OUTFITS := [Color(0.22, 0.31, 0.20), Color(0.16, 0.24, 0.42), Color(0.42, 0.18, 0.14), Color(0.20, 0.20, 0.22)]

func apply_look(body: String, outfit: int) -> void:
	char_body = body
	char_outfit = clampi(outfit, 0, OUTFITS.size() - 1)
	if char_root != null and is_instance_valid(char_root):
		char_root.queue_free()
	char_root = null
	char_ap = null
	char_state = ""
	char_clips = {}
	_try_model_body()

func _try_model_body() -> void:
	var path4: String = CHAR_F_PATH if char_body == "f" else CHAR_PATH
	if not ResourceLoader.exists(path4):
		return
	var ps := load(path4) as PackedScene
	if ps == null:
		return
	var inst := ps.instantiate() as Node3D
	if inst == null:
		return
	var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap == null:
		# the female body ships without clips: give it the male pack's animation library
		ap = AnimationPlayer.new()
		inst.add_child(ap)
		var lib := _lib_for(inst)
		if lib != null:
			var cur := ap.get_animation_library("")
			if cur != null:
				for k in lib.get_animation_list():
					cur.add_animation(k, lib.get_animation(k))
			else:
				ap.add_animation_library("", lib)
	ap.root_node = ap.get_path_to(inst)
	inst.rotation.y = PI
	var aabb := AABB()
	var first := true
	for mi2 in inst.find_children("*", "MeshInstance3D", true, false):
		var m4 := mi2 as MeshInstance3D
		if m4 == null or m4.mesh == null:
			continue
		var ab2: AABB = _rel_xf_player(m4, inst) * m4.mesh.get_aabb()
		if first:
			aabb = ab2
			first = false
		else:
			aabb = aabb.merge(ab2)
	if aabb.size.y > 0.2:
		var s4: float = 1.80 / aabb.size.y
		inst.scale = Vector3(s4, s4, s4)
		inst.position.y = -aabb.position.y * s4
	add_child(inst)
	char_root = inst
	char_ap = ap
	# the glTF importer drops the "_Loop" suffix from clip names
	var pick := {
		"idle": ["Idle", "Idle_LookAround"],
		"run": ["Jog_Fwd", "Walk"],
		"sprint": ["Sprint", "Jog_Fwd"],
		"swing": ["Sword_Attack", "Sword_Attack_Standing"],
		"swim": ["Swim_Idle", "Swim_Fwd"],
		"air": ["Jump", "Jump_Start"],
	}
	for k in pick.keys():
		for nm in pick[k]:
			if ap.has_animation(nm):
				char_clips[k] = nm
				break
	if char_lib == null:
		var l2 := ap.get_animation_library("")
		if l2 != null:
			char_lib = l2
	_add_clothing(inst)
	# single player only: two AnimationPlayers on one skeleton is the suspected crash source
	for nm2 in ["Sword_Attack", "Sword_Attack_Standing"]:
		if ap.has_animation(nm2):
			ap.get_animation(nm2).loop_mode = Animation.LOOP_NONE
	for m in vis_meshes:
		if is_instance_valid(m):
			m.visible = false
	if rig.has("body"):
		var br2: Node3D = rig["body"]
		if is_instance_valid(br2):
			br2.visible = false
	print("TEST char_clips=", char_clips)
	_char_play("idle", 0.0, 1.0)

func _build_swing_layer(inst: Node3D) -> void:
	if char_ap == null or not char_clips.has("swing"):
		return
	var src_anim: Animation = char_ap.get_animation(char_clips["swing"])
	if src_anim == null:
		return
	var ua := Animation.new()
	ua.length = src_anim.length
	ua.loop_mode = Animation.LOOP_NONE
	var keep := ["spine_", "spine", "neck_", "head", "clavicle_", "upperarm_", "lowerarm_", "hand_", "thumb_", "index_", "middle_", "ring_", "pinky_", "weapon_"]
	for ti in range(src_anim.get_track_count()):
		var tp3: String = str(src_anim.track_get_path(ti)).to_lower()
		var bone3: String = tp3.split(":")[-1]
		var okp := false
		for kk in keep:
			if bone3.begins_with(kk):
				okp = true
				break
		if not okp:
			continue
		var nt := ua.add_track(src_anim.track_get_type(ti))
		ua.track_set_path(nt, src_anim.track_get_path(ti))
		ua.track_set_interpolation_type(nt, src_anim.track_get_interpolation_type(ti))
		for ki in range(src_anim.track_get_key_count(ti)):
			ua.track_insert_key(nt, src_anim.track_get_key_time(ti, ki), src_anim.track_get_key_value(ti, ki))
	swing_ap = AnimationPlayer.new()
	inst.add_child(swing_ap)
	swing_ap.root_node = swing_ap.get_path_to(inst)
	var slib := AnimationLibrary.new()
	slib.add_animation("swing_upper", ua)
	swing_ap.add_animation_library("", slib)
	print("TEST swing_layer tracks=", ua.get_track_count(), " of ", src_anim.get_track_count(), " len=", ua.length)

var char_lib: AnimationLibrary = null

func _cloth_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m

func _cloth_box(parent: Node3D, size: Vector3, pos: Vector3, c: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _cloth_mat(c)
	mi.position = pos
	parent.add_child(mi)

var cloth: Array = []

func _add_clothing(inst: Node3D) -> void:
	cloth.clear()
	var body: MeshInstance3D = null
	var best := 0
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if mi.skin == null or mi.mesh == null:
			continue
		var cnt := 0
		for si in range(mi.mesh.get_surface_count()):
			var a: Array = mi.mesh.surface_get_arrays(si)
			if a[Mesh.ARRAY_BONES] == null:
				continue
			cnt += (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		if cnt > best:
			best = cnt
			body = mi
	if body == null:
		return
	var shirt := Color(0.26, 0.34, 0.47)
	var pants := Color(0.27, 0.24, 0.20)
	_make_garment(body, 0.02, 0.90, 0.0, 0.47, 0.018, shirt, 0.095, 0.74, 0.05)
	_make_garment(body, -0.86, 0.10, 0.0, 0.47, 0.022, pants, 0.0, 99.0, 0.05)

func _make_garment(body: MeshInstance3D, ymin: float, ymax: float, xmin: float, xmax: float, inflate: float, col: Color, hole_x: float = 0.0, hole_y: float = 99.0, snap: float = 0.0) -> void:
	var mat := _cloth_mat(col)
	for si in range(body.mesh.get_surface_count()):
		var arr: Array = body.mesh.surface_get_arrays(si)
		var bones_v = arr[Mesh.ARRAY_BONES]
		if bones_v == null:
			continue
		var v := arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var nrm := arr[Mesh.ARRAY_NORMAL] as PackedVector3Array
		var uvs = arr[Mesh.ARRAY_TEX_UV]
		var idx = arr[Mesh.ARRAY_INDEX]
		var bl = bones_v as PackedInt32Array
		var wl := arr[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
		if v.size() == 0 or idx == null:
			continue
		var stride: int = bl.size() / v.size() if v.size() > 0 else 4
		if stride <= 0:
			stride = 4
		var o_v := PackedVector3Array()
		var o_n := PackedVector3Array()
		var o_uv := PackedVector2Array()
		var o_b := PackedInt32Array()
		var o_w := PackedFloat32Array()
		var o_i := PackedInt32Array()
		var remap: Dictionary = {}
		var tris: PackedInt32Array = idx as PackedInt32Array
		for t in range(0, tris.size(), 3):
			var tri := [tris[t], tris[t + 1], tris[t + 2]]
			var ok := true
			for k in tri:
				var p: Vector3 = v[k]
				if p.y < ymin or p.y > ymax:
					ok = false
					break
				var ax := absf(p.x)
				if ax < xmin or ax > xmax:
					ok = false
					break
				if hole_x > 0.0 and ax < hole_x and p.y > hole_y:
					ok = false
					break
			if not ok:
				continue
			for k in tri:
				var key: int = k
				if not remap.has(key):
					var p2: Vector3 = v[k]
					var nn: Vector3 = nrm[k]
					remap[key] = o_v.size()
					var out: Vector3 = p2 + nn * inflate
					if snap > 0.0 and out.y < ymin + snap:
						out.y = ymin
						out += Vector3(nn.x, 0.0, nn.z) * inflate * 0.8
					o_v.append(out)
					o_n.append(nn)
					if uvs != null:
						o_uv.append((uvs as PackedVector2Array)[k])
					for j in range(stride):
						o_b.append(bl[k * stride + j])
						o_w.append(wl[k * stride + j])
				o_i.append(int(remap[key]))
		if o_i.size() < 3:
			continue
		var narr: Array = []
		narr.resize(Mesh.ARRAY_MAX)
		narr[Mesh.ARRAY_VERTEX] = o_v
		narr[Mesh.ARRAY_NORMAL] = o_n
		if uvs != null:
			narr[Mesh.ARRAY_TEX_UV] = o_uv
		narr[Mesh.ARRAY_BONES] = o_b
		narr[Mesh.ARRAY_WEIGHTS] = o_w
		narr[Mesh.ARRAY_INDEX] = o_i
		var nm := ArrayMesh.new()
		nm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, narr)
		nm.surface_set_material(0, mat)
		var gmi := MeshInstance3D.new()
		gmi.mesh = nm
		gmi.skin = body.skin
		gmi.skeleton = body.skeleton
		body.get_parent().add_child(gmi)
		cloth.append({"mi": gmi})

func _update_clothing() -> void:
	pass

func _rel_xf_player(node: Node, stop: Node) -> Transform3D:
	var t := Transform3D()
	var n: Node = node
	while n != null and n != stop:
		var n3 := n as Node3D
		if n3 != null:
			t = n3.transform * t
		n = n.get_parent()
	return t

func _lib_for(inst: Node3D) -> AnimationLibrary:
	var sk := inst.find_child("Skeleton3D", true, false) as Skeleton3D
	var skpath := ""
	if sk != null:
		skpath = str(inst.get_path_to(sk))
	var src := _char_library()
	if src == null:
		return null
	if skpath == "" or skpath == "Skeleton3D":
		return src
	var out := AnimationLibrary.new()
	for k in src.get_animation_list():
		var an: Animation = src.get_animation(k)
		if an == null:
			continue
		var cp := an.duplicate() as Animation
		for ti in range(cp.get_track_count()):
			var tp: String = str(cp.track_get_path(ti))
			var bone := tp.split(":")[-1]
			cp.track_set_path(ti, NodePath(skpath + ":" + bone))
		out.add_animation(k, cp)
	return out

func _char_library() -> AnimationLibrary:
	# share the library from an existing body when we have one (no second copy of the pack in memory)
	if char_lib != null:
		return char_lib
	if char_ap != null:
		var l0 := char_ap.get_animation_library("")
		if l0 != null:
			char_lib = l0
			return char_lib
	var ps := load(CLIP_SOURCE) as PackedScene
	if ps == null:
		return null
	var inst := ps.instantiate()
	var ap := inst as AnimationPlayer
	if ap == null:
		ap = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap != null:
		var l1 := ap.get_animation_library("")
		if l1 != null:
			char_lib = l1
		else:
			char_lib = AnimationLibrary.new()
			for k in ap.get_animation_list():
				char_lib.add_animation(k, ap.get_animation(k))
	inst.free()
	return char_lib

func _char_play(state: String, fade: float, spd: float = 1.0) -> void:
	if char_ap == null or not char_clips.has(state):
		return
	var nm: String = char_clips[state]
	if char_state == nm and char_ap.is_playing():
		char_ap.speed_scale = spd
		return
	char_state = nm
	char_ap.play(nm, fade)
	char_ap.speed_scale = spd

func _char_clip(nm: String, spd: float) -> void:
	if char_ap == null or not char_ap.has_animation(nm):
		return
	if char_ap.current_animation != nm:
		char_ap.play(nm, 0.12)
	char_ap.speed_scale = spd
