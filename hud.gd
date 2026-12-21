extends CanvasLayer

class PieceIcon extends Control:
	var kind := "wall"
	func _draw() -> void:
		var w := size.x
		var h := size.y
		var wood := Color(0.76, 0.58, 0.35)
		var dark := Color(0.34, 0.23, 0.13)
		if kind == "wall":
			draw_rect(Rect2(8, 8, w - 16, h - 16), wood, true)
			for i in range(1, 4):
				var y: float = 8.0 + (h - 16.0) * float(i) / 4.0
				draw_line(Vector2(8, y), Vector2(w - 8, y), dark, 2.0)
			draw_rect(Rect2(8, 8, w - 16, h - 16), dark, false, 2.0)
		elif kind == "floor":
			var pts := PackedVector2Array([Vector2(w * 0.5, 10), Vector2(w - 10, h * 0.44), Vector2(w * 0.5, h - 10), Vector2(10, h * 0.44)])
			draw_colored_polygon(pts, wood)
			draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), dark, 2.0)
			draw_line(pts[0], pts[2], dark, 1.5)
			draw_line(pts[1], pts[3], dark, 1.5)
		elif kind == "ramp":
			var tri := PackedVector2Array([Vector2(10, h - 12), Vector2(w - 10, h - 12), Vector2(w - 10, 12)])
			draw_colored_polygon(tri, wood)
			draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), dark, 2.0)
		elif kind == "crop":
			draw_rect(Rect2(14, h - 26, w - 28, 18), Color(0.34, 0.24, 0.14), true)
			draw_line(Vector2(w * 0.5, h - 26), Vector2(w * 0.5, 20), Color(0.28, 0.55, 0.24), 4.0)
			draw_circle(Vector2(w * 0.5, 26), 13.0, Color(0.24, 0.58, 0.22))
			draw_circle(Vector2(w * 0.5 + 11, 36), 5.0, Color(0.86, 0.20, 0.16))
		elif kind == "fire":
			# logs under a flame, so نار does not look like another door
			draw_rect(Rect2(10, h - 26, w - 20, 14), dark, true)
			draw_line(Vector2(16, h - 19), Vector2(w - 16, h - 19), wood, 3.0)
			var flame := PackedVector2Array([Vector2(w * 0.5, 8), Vector2(w * 0.74, h * 0.46),
				Vector2(w * 0.62, h * 0.62), Vector2(w * 0.5, h * 0.40),
				Vector2(w * 0.38, h * 0.62), Vector2(w * 0.26, h * 0.46)])
			draw_colored_polygon(flame, Color(1.0, 0.55, 0.18))
			draw_polyline(PackedVector2Array([flame[0], flame[1], flame[2], flame[3], flame[4], flame[5], flame[0]]), Color(0.95, 0.35, 0.10), 2.0)
		else:
			draw_rect(Rect2(12, 8, w - 24, h - 16), wood, true)
			draw_rect(Rect2(w * 0.30, h * 0.30, w * 0.40, h * 0.70 - 8), Color(0.07, 0.09, 0.13), true)
			draw_rect(Rect2(12, 8, w - 24, h - 16), dark, false, 2.0)

var player
var main
var stick_center := Vector2(150.0, 560.0)
var stick_radius := 59.0
var stick_id := -1
var cam_id := -1
var knob: Control
var fps_label: Label
# live touch readout: proof of whether a finger is reaching the game at all
var touch_label: Label
var touch_count := 0
var cam_gestures := 0
var stick_gestures := 0
var clock_label: Label
var hint: Label
var bars := {}
var buttons: Array = []
var acc := 0.0
var font: Font
var chips := {}
var craft_panel: Panel
var craft_btn: Button
var build_btn: Button
var craft_lbl: Label
var end_panel: Panel
var end_title: Label
var end_sub: Label
var end_btn: Button
var role_panel: Panel
var role_btn: Button
var role_lbl: Label
var role_btns: Array = []
var down_bg: ColorRect
var down_lbl: Label

func _ready() -> void:
	main = get_parent()
	player = main.player
	font = load("res://font.ttf")
	_build()

func _sb(col: Color, radius: int, border: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = Color(1.0, 1.0, 1.0, 0.22)
	sb.set_border_width_all(int(border))
	sb.set_corner_radius_all(radius)
	return sb

func _label(parent: Node, text: String, pos: Vector2, size: Vector2, fsize: int, align: int) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = size
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", fsize)
	l.horizontal_alignment = align
	l.text_direction = Control.TEXT_DIRECTION_RTL
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	parent.add_child(l)
	return l

func _bar(parent: Node, y: float, name_ar: String, col: Color) -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.04, 0.09, 0.55)
	bg.position = Vector2(1030.0, y)
	bg.size = Vector2(230.0, 18.0)
	parent.add_child(bg)
	var fill := ColorRect.new()
	fill.color = col
	fill.position = bg.position + Vector2(0, 0)
	fill.size = Vector2(230.0, 18.0)
	parent.add_child(fill)
	_label(parent, name_ar, Vector2(940.0, y - 6.0), Vector2(84.0, 26.0), 18, HORIZONTAL_ALIGNMENT_RIGHT)
	bars[name_ar] = fill

func _button(parent: Node, text: String, pos: Vector2, size: Vector2, rtl: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_stylebox_override("normal", _sb(Color(0.06, 0.10, 0.20, 0.72), int(size.y / 2.0), 2.0))
	b.add_theme_stylebox_override("hover", _sb(Color(0.06, 0.10, 0.20, 0.72), int(size.y / 2.0), 2.0))
	b.add_theme_stylebox_override("pressed", _sb(Color(0.30, 0.50, 1.0, 0.80), int(size.y / 2.0), 2.0))
	parent.add_child(b)
	buttons.append(b)
	return b

func _set_bar(k: String, v: float) -> void:
	var f = bars.get(k, null)
	if f is ColorRect:
		f.size.x = 230.0 * clampf(v / 100.0, 0.0, 1.0)

func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hurt_rect = ColorRect.new()
	hurt_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	hurt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hurt_rect.color = Color(0.75, 0.06, 0.06, 0.0)
	add_child(hurt_rect)
	add_child(root)
	_bar(root, 18.0, "صحة", Color(0.85, 0.25, 0.25))
	_bar(root, 44.0, "جوع", Color(0.95, 0.65, 0.20))
	_bar(root, 70.0, "عطش", Color(0.25, 0.60, 0.95))
	for k in ["wood", "stone", "meat"]:
		chips[k] = _label(root, "", Vector2(1000.0, 104.0 + 30.0 * chips.size()), Vector2(250.0, 28.0), 20, HORIZONTAL_ALIGNMENT_RIGHT)
	clock_label = _label(root, "يوم 1 - 08:00", Vector2(20.0, 16.0), Vector2(300.0, 30.0), 22, HORIZONTAL_ALIGNMENT_LEFT)
	fps_label = _label(root, "FPS --", Vector2(20.0, 48.0), Vector2(300.0, 30.0), 22, HORIZONTAL_ALIGNMENT_LEFT)
	touch_label = _label(root, "لمس 0 - كام 0 - عصا 0", Vector2(430.0, 18.0), Vector2(440.0, 26.0), 18, HORIZONTAL_ALIGNMENT_LEFT)
	# debug readouts stay off in a shipped build; the editor keeps them for selftests
	var dbg_hud := OS.has_feature("debug")
	fps_label.visible = dbg_hud
	touch_label.visible = dbg_hud
	var base := Panel.new()
	base.position = stick_center - Vector2(stick_radius + 34.0, stick_radius + 34.0)
	base.size = Vector2((stick_radius + 34.0) * 2.0, (stick_radius + 34.0) * 2.0)
	base.add_theme_stylebox_override("panel", _sb(Color(1, 1, 1, 0.10), 120, 3.0))
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(base)
	knob = Panel.new()
	knob.size = Vector2(56.0, 56.0)
	knob.position = stick_center - Vector2(28.0, 28.0)
	knob.add_theme_stylebox_override("panel", _sb(Color(1, 1, 1, 0.38), 40, 2.0))
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(knob)
	var swing_b := _button(root, "اضرب", Vector2(1150.0, 596.0), Vector2(104.0, 104.0), true)
	swing_b.pressed.connect(func(): main.on_swing())
	var place_b := _button(root, "ابنِ", Vector2(1034.0, 596.0), Vector2(104.0, 104.0), true)
	place_b.pressed.connect(func(): main.place_piece())
	var craft_open := _button(root, "صناعة", Vector2(1150.0, 480.0), Vector2(104.0, 104.0), true)
	craft_open.pressed.connect(func(): toggle_craft())
	build_btn = _button(root, "مود البناء", Vector2(1034.0, 480.0), Vector2(104.0, 104.0), true)
	build_btn.add_theme_font_size_override("font_size", 15)
	build_btn.pressed.connect(func(): main.toggle_build_mode())
	var mute_b := _button(root, "صوت", Vector2(20.0, 84.0), Vector2(92.0, 62.0), false)
	mute_b.pressed.connect(func():
		var m: bool = main.audio.toggle_mute()
		mute_b.text = "صامت" if m else "صوت"
		main.audio.play("tap"))
	var eat_b := _button(root, "أكل", Vector2(918.0, 480.0), Vector2(104.0, 104.0), true)
	eat_b.pressed.connect(func(): main.eat_food())
	var drink_b := _button(root, "اشرب", Vector2(918.0, 364.0), Vector2(104.0, 104.0), true)
	drink_b.pressed.connect(func(): main.drink_water())
	var cat_btn := _button(root, "القطع", Vector2(918.0, 596.0), Vector2(104.0, 104.0), true)
	cat_btn.pressed.connect(func(): show_catalogue())
	var sb := _button(root, "جري", Vector2(1150.0, 364.0), Vector2(104.0, 104.0), true)
	sb.button_down.connect(func(): player.sprinting = true)
	sb.button_up.connect(func(): player.sprinting = false)
	var jb := _button(root, "نط", Vector2(1034.0, 364.0), Vector2(104.0, 104.0), true)
	jb.pressed.connect(func(): player.jump())
	craft_panel = Panel.new()
	craft_panel.position = Vector2(700.0, 300.0)
	craft_panel.size = Vector2(420.0, 150.0)
	craft_panel.add_theme_stylebox_override("panel", _sb(Color(0.03, 0.05, 0.10, 0.92), 14, 2.0))
	craft_panel.visible = false
	root.add_child(craft_panel)
	craft_lbl = _label(craft_panel, "فأس حجري — 3 خشب + 2 حجر", Vector2(16.0, 14.0), Vector2(388.0, 30.0), 20, HORIZONTAL_ALIGNMENT_RIGHT)
	craft_btn = Button.new()
	craft_btn.text = "اصنع"
	craft_btn.position = Vector2(120.0, 62.0)
	craft_btn.size = Vector2(180.0, 56.0)
	craft_btn.focus_mode = Control.FOCUS_NONE
	craft_btn.add_theme_font_override("font", font)
	craft_btn.add_theme_font_size_override("font_size", 20)
	craft_btn.add_theme_stylebox_override("normal", _sb(Color(0.25, 0.42, 0.85, 0.9), 12, 0.0))
	craft_btn.add_theme_stylebox_override("pressed", _sb(Color(0.45, 0.62, 1.0, 0.95), 12, 0.0))
	craft_btn.add_theme_stylebox_override("disabled", _sb(Color(0.16, 0.20, 0.30, 0.9), 12, 0.0))
	craft_btn.pressed.connect(func(): main.craft_axe(); refresh())
	craft_panel.add_child(craft_btn)
	# camp roles: one button under the mute control, a small board of four
	role_btn = _button(root, "الدور", Vector2(20.0, 156.0), Vector2(92.0, 62.0), false)
	role_btn.add_theme_font_size_override("font_size", 16)
	role_btn.pressed.connect(func(): toggle_roles())
	role_panel = Panel.new()
	role_panel.position = Vector2(360.0, 150.0)
	role_panel.size = Vector2(560.0, 340.0)
	role_panel.add_theme_stylebox_override("panel", _sb(Color(0.03, 0.05, 0.10, 0.94), 16, 2.0))
	role_panel.visible = false
	role_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(role_panel)
	_label(role_panel, "دورك في المخيم", Vector2(20.0, 16.0), Vector2(520.0, 40.0), 26, HORIZONTAL_ALIGNMENT_CENTER)
	var spots := [Vector2(290.0, 66.0), Vector2(20.0, 66.0), Vector2(290.0, 146.0), Vector2(20.0, 146.0)]
	for i in range(4):
		var rb := Button.new()
		rb.text = ""
		rb.position = spots[i]
		rb.size = Vector2(250.0, 66.0)
		rb.focus_mode = Control.FOCUS_NONE
		rb.add_theme_font_override("font", font)
		rb.add_theme_font_size_override("font_size", 22)
		rb.add_theme_stylebox_override("normal", _sb(Color(0.08, 0.13, 0.26, 0.92), 12, 2.0))
		rb.add_theme_stylebox_override("hover", _sb(Color(0.08, 0.13, 0.26, 0.92), 12, 2.0))
		rb.add_theme_stylebox_override("pressed", _sb(Color(0.30, 0.50, 1.0, 0.85), 12, 2.0))
		rb.add_theme_stylebox_override("disabled", _sb(Color(0.14, 0.16, 0.22, 0.9), 12, 2.0))
		role_panel.add_child(rb)
		role_btns.append(rb)
	for i in range(4):
		var rid := str(main.ROLES[i]["id"])
		role_btns[i].pressed.connect(func(): main.set_role(rid); refresh())
	role_lbl = _label(role_panel, "", Vector2(20.0, 226.0), Vector2(520.0, 90.0), 20, HORIZONTAL_ALIGNMENT_CENTER)
	role_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# end of Act I: a real card, not a hint line that scrolls away
	end_panel = Panel.new()
	end_panel.position = Vector2(280.0, 168.0)
	end_panel.size = Vector2(720.0, 360.0)
	end_panel.add_theme_stylebox_override("panel", _sb(Color(0.02, 0.04, 0.09, 0.93), 18, 3.0))
	end_panel.visible = false
	end_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(end_panel)
	end_title = _label(end_panel, "الفصل الأول خلص", Vector2(20.0, 28.0), Vector2(680.0, 60.0), 40, HORIZONTAL_ALIGNMENT_CENTER)
	end_title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.62, 1.0))
	end_sub = _label(end_panel, "", Vector2(40.0, 104.0), Vector2(640.0, 110.0), 22, HORIZONTAL_ALIGNMENT_CENTER)
	end_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	end_btn = Button.new()
	end_btn.text = "من الأول"
	end_btn.position = Vector2(240.0, 250.0)
	end_btn.size = Vector2(240.0, 74.0)
	end_btn.focus_mode = Control.FOCUS_NONE
	end_btn.add_theme_font_override("font", font)
	end_btn.add_theme_font_size_override("font_size", 26)
	end_btn.add_theme_stylebox_override("normal", _sb(Color(0.25, 0.42, 0.85, 0.92), 16, 0.0))
	end_btn.add_theme_stylebox_override("hover", _sb(Color(0.25, 0.42, 0.85, 0.92), 16, 0.0))
	end_btn.add_theme_stylebox_override("pressed", _sb(Color(0.45, 0.62, 1.0, 0.95), 16, 0.0))
	end_btn.pressed.connect(func(): main.restart_game())
	end_panel.add_child(end_btn)
	refresh()
	hint = _label(root, "اسحب بإصبعك على الشاشة لتدوير الكاميرا", Vector2(340.0, 660.0), Vector2(600.0, 30.0), 20, HORIZONTAL_ALIGNMENT_CENTER)
	hint.modulate = Color(1, 1, 1, 0.75)
	# down state: a red wash and one line, so a dead friend knows he is not out
	down_bg = ColorRect.new()
	down_bg.color = Color(0.45, 0.05, 0.05, 0.30)
	down_bg.position = Vector2(0.0, 0.0)
	down_bg.size = Vector2(1280.0, 720.0)
	down_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	down_bg.visible = false
	root.add_child(down_bg)
	down_lbl = _label(root, "", Vector2(240.0, 300.0), Vector2(800.0, 60.0), 32, HORIZONTAL_ALIGNMENT_CENTER)
	down_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.90, 1.0))
	down_lbl.visible = false

func show_down(on: bool, text: String = "") -> void:
	if down_lbl == null:
		return
	down_bg.visible = on
	down_lbl.visible = on
	if text != "":
		down_lbl.text = text


func toggle_roles() -> void:
	role_panel.visible = not role_panel.visible
	if role_panel.visible:
		craft_panel.visible = false
	refresh()


func show_end(sub: String) -> void:
	if end_panel == null:
		return
	end_sub.text = sub
	end_panel.visible = true
	craft_panel.visible = false


func toggle_craft() -> void:
	craft_panel.visible = not craft_panel.visible
	refresh()

func refresh() -> void:
	if main == null:
		return
	var names := {"wood": "خشب", "stone": "حجر", "meat": "لحم"}
	for k in chips.keys():
		chips[k].text = "%s  %d" % [names[k], main.inv[k]]
	if craft_btn:
		craft_btn.disabled = not main.can_craft_axe()
		if main.tools["axe"]:
			craft_lbl.text = "الفأس معاك — الشجر بقى أسرع"
			craft_btn.text = "مصنوع"
		else:
			craft_lbl.text = "فأس حجري — 3 خشب + 2 حجر"
	if role_btn:
		var rn: String = main.role_name(main.role)
		role_btn.text = rn if rn != "" else "الدور"
		for i in range(role_btns.size()):
			role_btns[i].text = str(main.ROLES[i]["ar"])
		var wait: int = main.role_wait()
		if main.role == "":
			role_lbl.text = "اختار دور - كل دور له ميزة واحدة"
		elif wait > 0:
			role_lbl.text = "%s: %s - تغيير بعد %d ث" % [rn, main.role_perk(main.role), wait]
		else:
			role_lbl.text = "%s: %s" % [rn, main.role_perk(main.role)]

func set_build_label(on: bool) -> void:
	if build_btn:
		build_btn.text = "خروج" if on else "مود البناء"

func _in_stick(p: Vector2) -> bool:
	return p.distance_to(stick_center) < stick_radius + 46.0

func _over_button(p: Vector2) -> bool:
	for b in buttons:
		if b.get_global_rect().has_point(p):
			return true
	if craft_panel and craft_panel.visible and craft_panel.get_global_rect().has_point(p):
		return true
	if role_panel and role_panel.visible and role_panel.get_global_rect().has_point(p):
		return true
	if end_panel and end_panel.visible and end_panel.get_global_rect().has_point(p):
		return true
	return false

func _stick_to(p: Vector2) -> void:
	var d := p - stick_center
	var maxr := stick_radius
	if d.length() > maxr:
		d = d.normalized() * maxr
	knob.position = stick_center + d - Vector2(28.0, 28.0)
	player.move_in = d / maxr

# touches arrive in window pixels, the HUD lays itself out in viewport space, so
# every hit test goes through the screen transform or the stick and the buttons
# sit in the wrong place on any screen that is not exactly 1280x720
func _hud_pos(p: Vector2) -> Vector2:
	# touches already arrive in the space the HUD lays itself out in: the stick
	# worked with raw positions for months, and pushing them through the screen
	# transform put the stick out of reach and turned joystick drags into camera
	# drags. Kept as a seam so the space can be changed in one place.
	return p

func _input(e: InputEvent) -> void:
	if player == null:
		return
	if e is InputEventScreenTouch:
		var p := _hud_pos(e.position)
		if e.pressed:
			touch_count += 1
			if _in_stick(p):
				stick_id = e.index
				stick_gestures += 1
				_stick_to(p)
			elif _over_button(p):
				pass
			else:
				cam_id = e.index
				cam_gestures += 1
		else:
			if e.index == stick_id:
				stick_id = -1
				player.move_in = Vector2.ZERO
				knob.position = stick_center - Vector2(28.0, 28.0)
			if e.index == cam_id:
				cam_id = -1
	elif e is InputEventScreenDrag:
		var p2 := _hud_pos(e.position)
		if e.index == stick_id:
			_stick_to(p2)
		elif e.index == cam_id:
			player.drag(e.relative)
		elif cam_id == -1 and not _in_stick(p2) and not _over_button(p2):
			# a browser that never sent the press for this finger: take the drag
			cam_id = e.index
			player.drag(e.relative)
	elif e is InputEventMouseMotion:
		# Chrome on a phone sends a mouse event alongside every touch, so on a
		# touchscreen this path turned the camera while the joystick was walking
		# him - the two controls fought and the pitch sank to top-down. Only a
		# real mouse drives the camera now, and only when no finger owns a control.
		if OS.has_feature("web") or DisplayServer.is_touchscreen_available() or stick_id != -1 or cam_id != -1:
			return
		if (e.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			var p3 := _hud_pos(e.position)
			if not _in_stick(p3) and not _over_button(p3):
				player.drag(e.relative)

func _process(delta: float) -> void:
	if hurt_rect != null and hurt_t > 0.0:
		hurt_t = maxf(0.0, hurt_t - delta)
		hurt_rect.color.a = 0.26 * (hurt_t / 0.22)
	acc += delta
	if acc < 0.25:
		return
	acc = 0.0
	fps_label.text = "FPS %d" % Engine.get_frames_per_second()
	if touch_label != null and is_instance_valid(touch_label):
		touch_label.text = "لمس %d - كام %d - عصا %d" % [touch_count, cam_gestures, stick_gestures]
	if role_panel and role_panel.visible:
		refresh()
	if main:
		var dt: float = main.day_time
		var h := int(dt * 24.0)
		var m := int(fmod(dt * 24.0, 1.0) * 60.0)
		var night: bool = not bool(main.get("sun_up"))
		clock_label.text = "يوم 1 - %02d:%02d - %s" % [h, m, "ليل" if night else "نهار"]
	var st = main.get("stats")
	if st is Dictionary:
		_set_bar("صحة", float(st.get("hp", 100.0)))
		_set_bar("جوع", float(st.get("hunger", 100.0)))
		_set_bar("عطش", float(st.get("thirst", 100.0)))

# --- character picker (start menu) ---
# must match player.gd OUTFITS: no skin-like tone, the whole body takes the colour
const PICK_OUTFITS := [Color(0.22, 0.31, 0.20), Color(0.16, 0.24, 0.42), Color(0.42, 0.18, 0.14), Color(0.20, 0.20, 0.22)]
var picker: Control = null
var pick_body := "m"
var pick_outfit := 0
var pick_cb: Callable
var pick_body_btns: Array = []
var pick_swatches: Array = []

var build_tag := ""
signal coop_create
signal coop_join(code: String)
signal quality_pick(q: String)
signal manual_open
signal manual_offer
signal manual_answer(code: String)
signal manual_finish(code: String)
signal manual_copy(text: String)
var coop_status: Label = null
var coop_code_label: Label = null
var coop_code: LineEdit = null
var quality := "high"
var hurt_rect: ColorRect = null
var hurt_t := 0.0
var quality_btns: Array = []
var manual_panel: Control = null
var manual_mine: LineEdit = null
var manual_theirs: LineEdit = null
var manual_status: Label = null

func show_picker(cb: Callable) -> void:
	pick_cb = cb
	picker = Control.new()
	picker.set_anchors_preset(Control.PRESET_FULL_RECT)
	picker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(picker)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.06, 0.90)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	picker.add_child(bg)
	_label(picker, "اختر شخصيتك", Vector2(0, 62), Vector2(800, 46), 34, HORIZONTAL_ALIGNMENT_CENTER)
	if build_tag != "":
		var bl := _label(picker, build_tag, Vector2(0, 108), Vector2(800, 24), 17, HORIZONTAL_ALIGNMENT_CENTER)
		# the project font is Arabic-only, so the Latin build tag would draw as
		# empty boxes; this one label uses the engine font so a photo is readable
		bl.add_theme_font_override("font", ThemeDB.fallback_font)
		bl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35, 0.95))
	var bb := _button(picker, "ولد", Vector2(238, 140), Vector2(150, 66), false)
	bb.pressed.connect(func(): _pick_body("m"))
	var gb := _button(picker, "بنت", Vector2(412, 140), Vector2(150, 66), false)
	gb.pressed.connect(func(): _pick_body("f"))
	pick_body_btns = [bb, gb]
	# outfit colours are hidden while the body is a textured realistic model: a flat colour on a real body reads as skin
	for i in range(0):
		var b := Button.new()
		b.position = Vector2(322 + i * 44, 282)
		b.size = Vector2(34, 34)
		b.focus_mode = Control.FOCUS_NONE
		var sbx := _sb(PICK_OUTFITS[i], 8, 2.0)
		b.add_theme_stylebox_override("normal", sbx)
		b.add_theme_stylebox_override("hover", sbx)
		b.add_theme_stylebox_override("pressed", sbx)
		b.pressed.connect(func(): _pick_outfit(i))
		picker.add_child(b)
		pick_swatches.append(b)
	# co-op: a room code on one phone, the same code typed on the other
	coop_status = _label(picker, "الصق رمز صاحبك في المربع ثم اضغط انضم", Vector2(0, 208), Vector2(800, 24), 18, HORIZONTAL_ALIGNMENT_CENTER)
	# the room code is Latin letters and digits, and the embedded Arabic font has
	# neither, so the code gets its own label in the engine font (it used to come
	# out as empty boxes)
	coop_code_label = _label(picker, "", Vector2(0, 206), Vector2(800, 28), 21, HORIZONTAL_ALIGNMENT_CENTER)
	coop_code_label.add_theme_font_override("font", ThemeDB.fallback_font)
	coop_code_label.visible = false
	var cb2 := _button(picker, "لعب مع صديق", Vector2(238, 236), Vector2(150, 46), false)
	cb2.pressed.connect(func(): coop_create.emit())
	var jb := _button(picker, "انضم", Vector2(412, 236), Vector2(150, 46), false)
	jb.pressed.connect(func(): coop_join.emit(coop_code.text if coop_code != null else ""))
	coop_code = LineEdit.new()
	coop_code.position = Vector2(300, 290)
	coop_code.size = Vector2(200, 40)
	# the code he types is Latin letters and digits, so this field needs the
	# engine font; the Arabic hint lives in coop_status above it, which uses
	# the embedded Arabic font
	coop_code.add_theme_font_override("font", ThemeDB.fallback_font)
	coop_code.add_theme_font_size_override("font_size", 20)
	coop_code.placeholder_text = ""
	coop_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	coop_code.max_length = 24
	picker.add_child(coop_code)
	var ok := _button(picker, "ابدأ", Vector2(325, 348), Vector2(150, 58), false)
	ok.pressed.connect(_pick_confirm)
	var mb := _button(picker, "اتصال يدوي", Vector2(120, 348), Vector2(150, 58), false)
	mb.pressed.connect(func(): manual_open.emit())
	# quality ladder: reachable before play, applies without a reload
	_label(picker, "جودة الرسم", Vector2(0, 424), Vector2(800, 22), 17, HORIZONTAL_ALIGNMENT_CENTER)
	quality_btns = []
	var qnames := [["auto", "تلقائي"], ["high", "عالي"], ["medium", "متوسط"], ["low", "منخفض"]]
	for i in range(qnames.size()):
		var qb := _button(picker, str(qnames[i][1]), Vector2(120 + i * 142, 450), Vector2(130, 44), false)
		var qid := str(qnames[i][0])
		qb.pressed.connect(func(): quality_pick.emit(qid))
		quality_btns.append([qid, qb])
	_pick_highlight()

func _pick_body(k: String) -> void:
	pick_body = k
	_pick_highlight()

func _pick_outfit(i: int) -> void:
	pick_outfit = i
	_pick_highlight()

func set_quality(q: String) -> void:
	quality = q
	for pair in quality_btns:
		var b: Button = pair[1]
		if b != null and is_instance_valid(b):
			b.modulate = Color(1, 1, 1, 1) if str(pair[0]) == q else Color(1, 1, 1, 0.5)

func _pick_highlight() -> void:
	for i in range(pick_body_btns.size()):
		var b: Button = pick_body_btns[i]
		var on := (i == 0 and pick_body == "m") or (i == 1 and pick_body == "f")
		b.modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.5)
	for i in range(pick_swatches.size()):
		var sb2: Button = pick_swatches[i]
		sb2.modulate = Color(1, 1, 1, 1) if i == pick_outfit else Color(1, 1, 1, 0.45)

func _pick_confirm() -> void:
	if pick_cb.is_valid():
		pick_cb.call(pick_body, pick_outfit)
	if picker != null and is_instance_valid(picker):
		picker.queue_free()
	picker = null

var cat_panel: Panel
var cat_tiles: Array = []

func show_catalogue() -> void:
	if cat_panel == null:
		_build_catalogue()
	cat_panel.visible = not cat_panel.visible
	if cat_panel.visible:
		_highlight_piece()

func _build_catalogue() -> void:
	cat_panel = Panel.new()
	cat_panel.position = Vector2(556.0, 196.0)
	cat_panel.size = Vector2(430.0, 470.0)
	cat_panel.add_theme_stylebox_override("panel", _sb(Color(0.03, 0.05, 0.10, 0.94), 16, 2.0))
	cat_panel.visible = false
	add_child(cat_panel)
	var title := _label(cat_panel, "قطع البناء", Vector2(20.0, 10.0), Vector2(390.0, 30.0), 22, HORIZONTAL_ALIGNMENT_RIGHT)
	title.modulate = Color(1, 1, 1, 0.9)
	var pieces: Array = main.PIECES
	for i in range(pieces.size()):
		var pd: Dictionary = pieces[i]
		var col := i % 2
		var row := int(i / 2)
		var b := Button.new()
		b.position = Vector2(16.0 + col * 200.0, 48.0 + row * 136.0)
		b.size = Vector2(186.0, 124.0)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_stylebox_override("normal", _sb(Color(0.10, 0.14, 0.22, 0.95), 12, 2.0))
		b.add_theme_stylebox_override("pressed", _sb(Color(0.20, 0.30, 0.50, 0.95), 12, 2.0))
		cat_panel.add_child(b)
		var icon := PieceIcon.new()
		icon.kind = str(pd["id"])
		icon.position = Vector2(52.0, 8.0)
		icon.size = Vector2(80.0, 72.0)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(icon)
		var nm := _label(b, str(pd["ar"]) + " - " + str(pd["wood"]), Vector2(6.0, 84.0), Vector2(174.0, 30.0), 19, HORIZONTAL_ALIGNMENT_CENTER)
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var kid := str(pd["id"])
		b.pressed.connect(func():
			main.set_piece(kid)
			_highlight_piece()
			if not main.build_mode:
				main.toggle_build_mode()
			cat_panel.visible = false)
		cat_tiles.append({"btn": b, "id": kid})

func _highlight_piece() -> void:
	for t in cat_tiles:
		var b: Button = t["btn"]
		var on: bool = str(t["id"]) == str(main.piece)
		b.add_theme_stylebox_override("normal", _sb(Color(0.22, 0.34, 0.55, 0.96) if on else Color(0.10, 0.14, 0.22, 0.95), 12, 2.0))

func hurt() -> void:
	# red flash when the wolf bites
	hurt_t = 0.22

func show_crumb(text: String) -> void:
	var l := _label(self, "step: " + text, Vector2(12, 46), Vector2(520, 26), 14, HORIZONTAL_ALIGNMENT_LEFT)
	l.add_theme_font_override("font", ThemeDB.fallback_font)
	l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4, 0.95))
	var t := get_tree().create_timer(9.0)
	t.timeout.connect(func():
		if is_instance_valid(l):
			l.queue_free())

func show_coop_status(t: String) -> void:
	var prefix := "الرمز: "
	if t.begins_with(prefix):
		if coop_code_label != null and is_instance_valid(coop_code_label):
			coop_code_label.text = t.substr(prefix.length())
			coop_code_label.visible = true
		if coop_status != null and is_instance_valid(coop_status):
			# the code label sits on this same line, so the Arabic line steps aside
			coop_status.text = ""
		return
	if coop_code_label != null and is_instance_valid(coop_code_label):
		coop_code_label.visible = false
	if coop_status != null and is_instance_valid(coop_status):
		coop_status.text = t

# --- manual co-op: two codes, no server -------------------------------------
func show_manual() -> void:
	if manual_panel != null and is_instance_valid(manual_panel):
		manual_panel.queue_free()
	manual_panel = Control.new()
	manual_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	manual_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(manual_panel)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.06, 0.96)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	manual_panel.add_child(bg)
	_label(manual_panel, "اللعب مع صديق بكودين", Vector2(0, 40), Vector2(800, 40), 28, HORIZONTAL_ALIGNMENT_CENTER)
	_label(manual_panel, "١) صاحب الغرفة: اضغط إنشاء كود وابعته لصاحبك على واتساب", Vector2(0, 96), Vector2(800, 26), 18, HORIZONTAL_ALIGNMENT_CENTER)
	var b1 := _button(manual_panel, "إنشاء كود", Vector2(120, 132), Vector2(150, 50), false)
	b1.pressed.connect(func(): manual_offer.emit())
	manual_mine = LineEdit.new()
	manual_mine.position = Vector2(290, 132)
	manual_mine.size = Vector2(360, 50)
	manual_mine.editable = false
	manual_mine.add_theme_font_override("font", ThemeDB.fallback_font)
	manual_mine.placeholder_text = "كودك هيظهر هنا"
	manual_panel.add_child(manual_mine)
	var b1c := _button(manual_panel, "نسخ", Vector2(664, 132), Vector2(90, 50), false)
	b1c.pressed.connect(func(): manual_copy.emit(manual_mine.text if manual_mine != null else ""))
	_label(manual_panel, "٢) صاحبك: الصق الكود اللي وصلك هنا واضغط إنشاء رد", Vector2(0, 200), Vector2(800, 26), 18, HORIZONTAL_ALIGNMENT_CENTER)
	manual_theirs = LineEdit.new()
	manual_theirs.position = Vector2(120, 236)
	manual_theirs.size = Vector2(360, 50)
	manual_theirs.add_theme_font_override("font", ThemeDB.fallback_font)
	manual_theirs.placeholder_text = "الصق الكود هنا"
	manual_panel.add_child(manual_theirs)
	var b2 := _button(manual_panel, "إنشاء رد", Vector2(500, 236), Vector2(150, 50), false)
	b2.pressed.connect(func(): manual_answer.emit(manual_theirs.text if manual_theirs != null else ""))
	_label(manual_panel, "٣) أول واحد ياخد الرد يلصقه هنا ويضغط تم، وبكده الاتصال يتم", Vector2(0, 304), Vector2(800, 26), 18, HORIZONTAL_ALIGNMENT_CENTER)
	var b3 := _button(manual_panel, "تم", Vector2(500, 340), Vector2(150, 50), false)
	b3.pressed.connect(func(): manual_finish.emit(manual_theirs.text if manual_theirs != null else ""))
	manual_status = _label(manual_panel, "", Vector2(0, 410), Vector2(800, 30), 20, HORIZONTAL_ALIGNMENT_CENTER)
	var close := _button(manual_panel, "رجوع", Vector2(120, 340), Vector2(150, 50), false)
	close.pressed.connect(func():
		if manual_panel != null and is_instance_valid(manual_panel):
			manual_panel.queue_free())

func manual_set_code(c: String) -> void:
	if manual_mine != null and is_instance_valid(manual_mine):
		manual_mine.text = c
		if manual_status != null:
			manual_status.text = "الكود جاهز - اضغط نسخ وابعته"

func manual_set_status(t: String) -> void:
	if manual_status != null and is_instance_valid(manual_status):
		manual_status.text = t
