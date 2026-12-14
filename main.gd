extends Node2D
## Rice Terraces - create and maintain an Asian rice terrace on a mountainside.
##
## The mountain runs left (high) to right (low) in 36 columns:
##   cols  0- 7  FOREST   - plant trees; the forest feeds the spring
##   cols  8-12  VILLAGE  - build houses; villagers give you labour
##   cols 13-30  TERRACES - dig stepped paddies down the slope
##   cols 31-35  POND     - where the canal ends up
## A canal carries spring water from the forest, past the village, down
## every terrace step to the pond. Each terrace has a sluice gate you can
## open or close to hold water back for the rice or let it flow down.

const COLS := 36
const FOREST_END := 8
const VILLAGE_END := 13
const TERRACE_END := 31
const SAVE_PATH := "user://rice_terrace_save.json"
const DAY_SECONDS := 5.0
const DAYS_PER_SEASON := 30

const TOOLS := [
	["tree", "Plant Tree", "1 labour"],
	["cut", "Cut Tree", "1 labour"],
	["house", "Build House", "10 wood, 2 labour"],
	["dig", "Dig Terrace", "3 labour"],
	["rice", "Plant Rice", "2 rice, 1 labour"],
	["harvest", "Harvest", "1 labour"],
	["repair", "Repair Wall", "1 wood, 1 labour"],
	["gate", "Sluice Gate", "free"],
]

var cols: Array = [] # one Dictionary per column
var rice_store := 80.0
var wood := 24.0
var population := 7
var labour := 7.0
var day := 1
var year := 1
var season := 0 # 0 spring, 1 summer, 2 autumn, 3 winter
var day_timer := 0.0
var speed := 1.0 # 0 pause, 1, 3
var raining := false
var pond_level := 0.5
var flow_rate := 0.0 # canal flow, for animation
var tool := "tree"
var msg := "Plant trees up top, build the village, dig terraces, and let the canal do the watering."
var msg_t := 8.0
var confirm_reset := false
var confirm_t := 0.0
var total_harvested := 0.0
var objectives_done: Array[bool] = []

var rng := RandomNumberGenerator.new()
var selftest := false
var anim_t := 0.0
var hover_col := -1

# UI
var ui_layer: CanvasLayer
var res_label: Label
var date_label: Label
var msg_label: Label
var obj_label: Label
var tool_buttons: Array[Button] = []
var new_button: Button
var speed_buttons: Array[Button] = []

const OBJECTIVES := [
	["Plant 6 trees in the forest", 10, 0],
	["Build 3 houses in the village", 0, 10],
	["Dig 6 terrace steps", 10, 0],
	["Bring in your first rice harvest", 0, 10],
	["Store 150 rice", 0, 15],
	["Grow the village to 16 people", 20, 0],
	["Dig 12 terrace steps", 20, 10],
	["See in Year 2 with the village fed", 30, 20],
]

func _ready() -> void:
	rng.randomize()
	objectives_done.resize(OBJECTIVES.size())
	reset_state(false)
	build_ui()
	if not load_game():
		save_game()
	get_viewport().size_changed.connect(layout_ui)
	layout_ui()
	if "--selftest" in OS.get_cmdline_args() or "--selftest" in OS.get_cmdline_user_args():
		run_selftest()

func zone_of(c: int) -> String:
	if c < FOREST_END:
		return "forest"
	if c < VILLAGE_END:
		return "village"
	if c < TERRACE_END:
		return "terrace"
	return "pond"

## Ground surface Y (pixels, at 720p) for a column.
func surface_y(c: int) -> float:
	if c < FOREST_END:
		return 168.0 + c * 6.0
	if c < VILLAGE_END:
		return 228.0 + (c - FOREST_END) * 10.0
	if c < TERRACE_END:
		return 292.0 + (c - VILLAGE_END) * 18.0
	return 648.0

func new_column() -> Dictionary:
	return {
		"tree": 0.0, # 0 none, 0-1 sapling, 1-2 young, 2+ mature
		"house": false,
		"dug": false,
		"water": 0.0, # 0..1 paddy water level
		"rice": -1.0, # -1 none, 0..1 growth, 1 = ripe
		"stress": 0.0,
		"ripe_days": 0,
		"wall": 1.0, # retaining wall health 0..1
		"gate": true, # sluice gate open?
	}

func reset_state(announce: bool) -> void:
	cols.clear()
	for c in COLS:
		cols.append(new_column())
	# a starter homestead: some forest, two houses, four dug terraces
	cols[1]["tree"] = 2.5
	cols[3]["tree"] = 2.2
	cols[5]["tree"] = 2.8
	cols[6]["tree"] = 1.2
	cols[9]["house"] = true
	cols[11]["house"] = true
	for c in range(13, 17):
		cols[c]["dug"] = true
		cols[c]["water"] = 0.8
	cols[14]["rice"] = 0.35
	cols[15]["rice"] = 0.2
	rice_store = 80.0
	wood = 24.0
	population = 7
	labour = 7.0
	day = 1
	year = 1
	season = 0
	day_timer = 0.0
	pond_level = 0.5
	total_harvested = 0.0
	for i in objectives_done.size():
		objectives_done[i] = false
	if announce:
		msg = "A fresh mountainside. The spring is running - make it a home."
		msg_t = 6.0
		save_game()

# ---------------------------------------------------------------- save / load

func save_game() -> void:
	if selftest:
		return
	var data := {
		"cols": cols, "rice": rice_store, "wood": wood, "pop": population,
		"labour": labour, "day": day, "year": year, "season": season,
		"pond": pond_level, "harvested": total_harvested,
		"objectives": objectives_done,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))

func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var saved_cols: Array = parsed.get("cols", [])
	if saved_cols.size() != COLS:
		return false
	cols = saved_cols
	rice_store = float(parsed.get("rice", 60))
	wood = float(parsed.get("wood", 24))
	population = int(parsed.get("pop", 7))
	labour = float(parsed.get("labour", 7))
	day = int(parsed.get("day", 1))
	year = int(parsed.get("year", 1))
	season = int(parsed.get("season", 0))
	pond_level = float(parsed.get("pond", 0.5))
	total_harvested = float(parsed.get("harvested", 0))
	var saved_obj: Array = parsed.get("objectives", [])
	for i in mini(objectives_done.size(), saved_obj.size()):
		objectives_done[i] = bool(saved_obj[i])
	msg = "Welcome back to the mountain."
	msg_t = 4.0
	return true

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
		get_tree().quit()

func say(text: String, seconds: float = 4.0) -> void:
	msg = text
	msg_t = seconds

func spend_labour(n: float) -> bool:
	if labour < n:
		say("No labour left today - the village is spent. Wait for tomorrow.")
		return false
	labour -= n
	return true

# ---------------------------------------------------------------- actions

func apply_tool(c: int) -> void:
	var col: Dictionary = cols[c]
	var zone := zone_of(c)
	match tool:
		"tree":
			if zone != "forest":
				say("Trees go in the forest at the top of the mountain.")
			elif col["tree"] > 0:
				say("A tree is already growing there.")
			elif spend_labour(1):
				col["tree"] = 0.1
				say("Sapling planted. A bigger forest means a stronger spring.")
		"cut":
			if col["tree"] <= 0:
				say("No tree there to cut.")
			elif spend_labour(1):
				var gain := 7.0 if col["tree"] >= 2 else 2.0
				wood += gain
				col["tree"] = 0.0
				say("Felled for %d wood. Mind the spring - it needs the forest." % int(gain))
		"house":
			if zone != "village":
				say("Houses go in the village, below the forest.")
			elif col["house"]:
				say("A house already stands there.")
			elif wood < 10:
				say("Need 10 wood for a house - cut a mature tree or two.")
			elif spend_labour(2):
				wood -= 10
				col["house"] = true
				say("House built. Families will move in if there's rice to eat.")
		"dig":
			if zone != "terrace":
				say("Terraces are dug on the slope below the village.")
			elif col["dug"]:
				say("That step is already dug.")
			elif spend_labour(3):
				col["dug"] = true
				col["wall"] = 1.0
				say("Terrace dug and walled. The canal will fill it - then plant rice.")
		"rice":
			if not col["dug"]:
				say("Dig the terrace first, then plant rice in it.")
			elif col["rice"] >= 0:
				say("Rice is already growing there.")
			elif season == 3:
				say("Too cold - rice won't take in winter. Wait for spring.")
			elif col["water"] < 0.2:
				say("The paddy is too dry. Open the gates above and let the canal fill it.")
			elif rice_store < 2:
				say("Need 2 rice for seed.")
			elif spend_labour(1):
				rice_store -= 2
				col["rice"] = 0.0
				col["stress"] = 0.0
				col["ripe_days"] = 0
				say("Rice planted. Keep it flooded and it'll be golden in about 12 days.")
		"harvest":
			if col["rice"] < 0:
				say("No rice growing there.")
			elif col["rice"] < 1.0:
				say("Not ripe yet - wait for the heads to turn gold.")
			elif spend_labour(1):
				var yield_rice: float = 18.0 * (1.0 - float(col["stress"]) * 0.6)
				if season == 2:
					yield_rice *= 1.25
				yield_rice = maxf(3.0, yield_rice - col["ripe_days"] * 0.8)
				rice_store += yield_rice
				total_harvested += yield_rice
				col["rice"] = -1.0
				say("Harvested %d rice!" % int(yield_rice))
		"repair":
			if not col["dug"]:
				say("No terrace wall there to repair.")
			elif col["wall"] > 0.85:
				say("That wall is sound.")
			elif wood < 1:
				say("Need 1 wood to shore up the wall.")
			elif spend_labour(1):
				wood -= 1
				col["wall"] = 1.0
				say("Wall rebuilt, good as new.")
		"gate":
			if not col["dug"]:
				say("Sluice gates sit on dug terraces.")
			else:
				col["gate"] = not col["gate"]
				say("Gate %s - water will %s." % ["opened" if col["gate"] else "closed",
					"flow down to the next step" if col["gate"] else "be held in this paddy"])

# ---------------------------------------------------------------- simulation

func tree_counts() -> Vector3:
	var mature := 0
	var young := 0
	var total := 0
	for c in FOREST_END:
		var t: float = cols[c]["tree"]
		if t >= 2:
			mature += 1
		elif t > 0:
			young += 1
		if t > 0:
			total += 1
	return Vector3(mature, young, total)

func house_count() -> int:
	var n := 0
	for c in range(FOREST_END, VILLAGE_END):
		if cols[c]["house"]:
			n += 1
	return n

func dug_count() -> int:
	var n := 0
	for c in range(VILLAGE_END, TERRACE_END):
		if cols[c]["dug"]:
			n += 1
	return n

func advance_day() -> void:
	day += 1
	if day > DAYS_PER_SEASON:
		day = 1
		season += 1
		if season > 3:
			season = 0
			year += 1
			say("Year %d begins. The mountain endures." % year, 6)
		else:
			say("%s arrives on the mountain." % season_name(), 5)

	# weather
	var rain_chance: float = [0.45, 0.25, 0.2, 0.15][season]
	raining = rng.randf() < rain_chance

	# trees grow (dormant in winter)
	if season != 3:
		for c in FOREST_END:
			if cols[c]["tree"] > 0 and cols[c]["tree"] < 3:
				cols[c]["tree"] += 0.09

	# ---- water: spring -> canal -> every terrace step -> pond
	var trees := tree_counts()
	var inflow := 1.1 + trees.x * 0.55 + trees.y * 0.2
	if season == 3:
		inflow *= 0.6
	if raining:
		inflow += 1.6
	flow_rate = inflow
	var flow := inflow
	var evap: float = [0.05, 0.09, 0.05, 0.03][season]
	for c in range(VILLAGE_END, TERRACE_END):
		var col: Dictionary = cols[c]
		if not col["dug"]:
			continue # canal runs past undug slope
		col["water"] += flow * 0.5
		if raining:
			col["water"] += 0.12
		col["water"] -= evap + (0.04 if col["rice"] >= 0 else 0.0)
		if col["wall"] <= 0:
			col["water"] = 0.0 # broken wall: everything drains away
		var excess := 0.0
		if col["water"] > 1.0:
			excess = col["water"] - 1.0
			col["water"] = 1.0
		if col["gate"]:
			# open gate lets a steady stream through to the next step
			var through := minf(col["water"], 0.18)
			col["water"] -= through
			flow = excess + through + flow * 0.4
		else:
			flow = excess * 0.3 # closed gate: only overtopping trickles down
			if excess > 0.25:
				col["wall"] -= 0.12
				if col["wall"] <= 0:
					break_wall(c)
		col["water"] = clampf(col["water"], 0.0, 1.0)
	pond_level = clampf(pond_level + flow * 0.08 - 0.03 + (0.05 if raining else 0.0), 0.15, 1.0)

	# ---- erosion: heavy rain + thin forest damages walls
	if raining and trees.z < 4 and rng.randf() < 0.4:
		var dug: Array[int] = []
		for c in range(VILLAGE_END, TERRACE_END):
			if cols[c]["dug"]:
				dug.append(c)
		if not dug.is_empty():
			var c: int = dug[rng.randi_range(0, dug.size() - 1)]
			cols[c]["wall"] -= 0.3
			say("Rain washed at a terrace wall - a thicker forest would hold the slope.", 5)
			if cols[c]["wall"] <= 0:
				break_wall(c)

	# ---- rice growth
	for c in range(VILLAGE_END, TERRACE_END):
		var col: Dictionary = cols[c]
		if col["rice"] < 0:
			continue
		if col["rice"] >= 1.0:
			col["ripe_days"] += 1
			continue
		if season == 3:
			col["stress"] = minf(1.0, col["stress"] + 0.05)
			continue
		var growth := 1.0 / 12.0
		if season == 1:
			growth *= 1.25
		if col["water"] >= 0.25:
			col["rice"] = minf(1.0, col["rice"] + growth)
			if col["rice"] >= 1.0:
				say("A terrace of rice has turned gold - harvest it!", 5)
		else:
			col["stress"] = minf(1.0, col["stress"] + 0.09)

	# ---- village: eat, grow, labour
	var eaten := population * 0.22
	rice_store -= eaten
	if rice_store < 0:
		rice_store = 0
		if population > 2 and rng.randf() < 0.5:
			population -= 1
			say("The rice store is empty. A family has left the mountain.", 6)
		else:
			say("The rice store is empty! Harvest soon or people will leave.", 6)
	elif population < house_count() * 4 and rice_store > 15 and rng.randf() < 0.35:
		population += 1
		say("A new family has moved into the village.", 4)
	labour = population

	check_objectives()
	save_game()

func break_wall(c: int) -> void:
	cols[c]["wall"] = 0.0
	cols[c]["water"] = 0.0
	if cols[c]["rice"] >= 0:
		cols[c]["rice"] = -1.0
		say("A terrace wall gave way and the rice was lost! Repair it.", 6)
	else:
		say("A terrace wall gave way! Repair it before planting.", 6)

func season_name() -> String:
	return ["Spring", "Summer", "Autumn", "Winter"][season]

func check_objectives() -> void:
	var trees := tree_counts()
	var met := [
		trees.z >= 6,
		house_count() >= 3,
		dug_count() >= 6,
		total_harvested > 0,
		rice_store >= 150,
		population >= 16,
		dug_count() >= 12,
		year >= 2 and population >= 4,
	]
	for i in OBJECTIVES.size():
		if met[i] and not objectives_done[i]:
			objectives_done[i] = true
			rice_store += OBJECTIVES[i][1]
			wood += OBJECTIVES[i][2]
			say("Goal complete: %s (+%d rice, +%d wood)" % [OBJECTIVES[i][0], OBJECTIVES[i][1], OBJECTIVES[i][2]], 6)

func run_selftest() -> void:
	# Headless smoke test: play like a diligent farmer for 150 days.
	selftest = true
	reset_state(false)
	tool = "tree"
	for c in [0, 2, 4, 7]:
		labour = 99
		apply_tool(c)
	for d in 150:
		labour = 99
		tool = "harvest"
		for c in range(VILLAGE_END, TERRACE_END):
			if cols[c]["rice"] >= 1.0:
				apply_tool(c)
		tool = "rice"
		for c in range(VILLAGE_END, TERRACE_END):
			if cols[c]["dug"] and cols[c]["rice"] < 0:
				apply_tool(c)
		tool = "dig"
		for c in range(VILLAGE_END, TERRACE_END):
			if not cols[c]["dug"]:
				apply_tool(c)
				break
		if wood >= 20 and house_count() < 5:
			tool = "house"
			for c in range(FOREST_END, VILLAGE_END):
				if not cols[c]["house"]:
					apply_tool(c)
					break
		advance_day()
	print("SELFTEST OK year=", year, " season=", season_name(), " pop=", population,
		" rice=", int(rice_store), " wood=", int(wood), " harvested=", int(total_harvested),
		" dug=", dug_count(), " houses=", house_count(), " trees=", int(tree_counts().z))
	get_tree().quit()

# ---------------------------------------------------------------- UI

func make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b

func build_ui() -> void:
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)

	var top_panel := Panel.new()
	top_panel.name = "TopPanel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.1, 0.08, 0.78)
	top_panel.add_theme_stylebox_override("panel", sb)
	ui_layer.add_child(top_panel)

	res_label = Label.new()
	res_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	res_label.add_theme_font_size_override("font_size", 22)
	ui_layer.add_child(res_label)

	date_label = Label.new()
	date_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	date_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	date_label.add_theme_font_size_override("font_size", 22)
	ui_layer.add_child(date_label)

	# tool bar
	var tool_box := HBoxContainer.new()
	tool_box.name = "ToolBar"
	tool_box.add_theme_constant_override("separation", 6)
	ui_layer.add_child(tool_box)
	for i in TOOLS.size():
		var b := make_button("%s\n%s" % [TOOLS[i][1], TOOLS[i][2]])
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(118, 52)
		var id: String = TOOLS[i][0]
		b.pressed.connect(func() -> void: tool = id)
		tool_box.add_child(b)
		tool_buttons.append(b)

	# speed controls + new game
	var speed_box := HBoxContainer.new()
	speed_box.name = "SpeedBar"
	speed_box.add_theme_constant_override("separation", 6)
	ui_layer.add_child(speed_box)
	for i in 3:
		var labels := ["Pause", "Play", "Fast"]
		var speeds := [0.0, 1.0, 3.0]
		var b := make_button(labels[i])
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(76, 52)
		var s: float = speeds[i]
		b.pressed.connect(func() -> void: speed = s)
		speed_box.add_child(b)
		speed_buttons.append(b)
	new_button = make_button("NEW")
	new_button.custom_minimum_size = Vector2(76, 52)
	new_button.pressed.connect(on_new_pressed)
	speed_box.add_child(new_button)

	msg_label = Label.new()
	msg_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_label.add_theme_font_size_override("font_size", 22)
	msg_label.add_theme_color_override("font_color", Color(1, 0.95, 0.75))
	msg_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	msg_label.add_theme_constant_override("shadow_offset_x", 2)
	msg_label.add_theme_constant_override("shadow_offset_y", 2)
	ui_layer.add_child(msg_label)

	obj_label = Label.new()
	obj_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_label.add_theme_font_size_override("font_size", 16)
	obj_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	obj_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	obj_label.add_theme_constant_override("shadow_offset_x", 2)
	obj_label.add_theme_constant_override("shadow_offset_y", 2)
	ui_layer.add_child(obj_label)

func layout_ui() -> void:
	var view := get_viewport_rect().size
	var top_panel := ui_layer.get_node("TopPanel") as Panel
	top_panel.position = Vector2.ZERO
	top_panel.size = Vector2(view.x, 108)
	res_label.position = Vector2(14, 8)
	date_label.position = Vector2(view.x - 414, 8)
	date_label.size = Vector2(400, 30)
	var tool_box := ui_layer.get_node("ToolBar") as HBoxContainer
	tool_box.position = Vector2(14, 44)
	var speed_box := ui_layer.get_node("SpeedBar") as HBoxContainer
	speed_box.position = Vector2(view.x - 14 - 4 * 76 - 3 * 6, 44)
	msg_label.position = Vector2(0, view.y - 44)
	msg_label.size = Vector2(view.x, 34)
	obj_label.position = Vector2(14, 118)

func on_new_pressed() -> void:
	if confirm_reset:
		confirm_reset = false
		new_button.text = "NEW"
		reset_state(true)
	else:
		confirm_reset = true
		confirm_t = 3.0
		new_button.text = "SURE?"
		say("Press NEW again to abandon this mountain and start over.", 3)

func update_hud() -> void:
	res_label.text = "Rice %d   Wood %d   People %d   Labour %d/%d" % [
		int(rice_store), int(wood), population, int(labour), population]
	date_label.text = "%s, Day %d - Year %d%s" % [
		season_name(), day, year, "   (rain)" if raining else ""]
	msg_label.visible = msg_t > 0
	msg_label.text = msg
	for i in TOOLS.size():
		tool_buttons[i].set_pressed_no_signal(TOOLS[i][0] == tool)
	var speeds := [0.0, 1.0, 3.0]
	for i in 3:
		speed_buttons[i].set_pressed_no_signal(speeds[i] == speed)
	var lines: Array[String] = ["Goals:"]
	for i in OBJECTIVES.size():
		lines.append("%s %s" % ["[x]" if objectives_done[i] else "[ ]", OBJECTIVES[i][0]])
	obj_label.text = "\n".join(lines)

func _process(delta: float) -> void:
	anim_t += delta
	if msg_t > 0:
		msg_t -= delta
	if confirm_t > 0:
		confirm_t -= delta
		if confirm_t <= 0:
			confirm_reset = false
			new_button.text = "NEW"
	if speed > 0:
		day_timer += delta * speed
		if day_timer >= DAY_SECONDS:
			day_timer = 0.0
			advance_day()
	var view := get_viewport_rect().size
	var mouse := get_global_mouse_position()
	hover_col = clampi(int(mouse.x / (view.x / COLS)), 0, COLS - 1) if mouse.y > 108 else -1
	update_hud()
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var view := get_viewport_rect().size
			if mb.position.y > 108:
				var c := clampi(int(mb.position.x / (view.x / COLS)), 0, COLS - 1)
				apply_tool(c)
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode >= KEY_1 and k.keycode <= KEY_8:
				tool = TOOLS[int(k.keycode - KEY_1)][0]
			elif k.keycode == KEY_SPACE:
				speed = 0.0 if speed > 0 else 1.0

# ---------------------------------------------------------------- drawing

func col_w() -> float:
	return get_viewport_rect().size.x / COLS

func ys(y: float) -> float:
	return y * get_viewport_rect().size.y / 720.0

func sky_colors() -> Array[Color]:
	match season:
		0:
			return [Color8(135, 196, 235), Color8(205, 238, 245)]
		1:
			return [Color8(95, 175, 240), Color8(190, 232, 250)]
		2:
			return [Color8(150, 185, 225), Color8(245, 220, 180)]
	return [Color8(165, 185, 210), Color8(225, 235, 245)]

func canopy_color() -> Color:
	match season:
		0:
			return Color8(56, 142, 60)
		1:
			return Color8(38, 120, 52)
		2:
			return Color8(190, 110, 40)
	return Color8(90, 115, 105)

func _draw() -> void:
	var view := get_viewport_rect().size
	var cw := col_w()
	# sky bands
	var sky := sky_colors()
	for i in 8:
		draw_rect(Rect2(0, view.y * i / 8, view.x, view.y / 8 + 1),
			sky[0].lerp(sky[1], i / 7.0))
	# sun + clouds
	draw_circle(Vector2(view.x * 0.86, ys(80)), 30, Color8(255, 226, 110))
	for i in 6:
		var cx := fmod(i * 280.0 + anim_t * 9.0, view.x + 240.0) - 120.0
		var cy := ys(46.0 + (i * 53) % 90)
		var cc := Color(1, 1, 1, 0.55 if raining else 0.8)
		draw_circle(Vector2(cx, cy), 22, cc)
		draw_circle(Vector2(cx + 26, cy + 4), 17, cc)
		draw_circle(Vector2(cx - 26, cy + 5), 15, cc)
	# distant ridges
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, ys(300)), Vector2(view.x * 0.22, ys(150)), Vector2(view.x * 0.45, ys(280)),
		Vector2(view.x * 0.68, ys(170)), Vector2(view.x * 0.9, ys(300)), Vector2(view.x, ys(240)),
		Vector2(view.x, view.y), Vector2(0, view.y)]), Color(0.45, 0.62, 0.66, 0.55))
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, ys(380)), Vector2(view.x * 0.3, ys(240)), Vector2(view.x * 0.58, ys(370)),
		Vector2(view.x * 0.82, ys(260)), Vector2(view.x, ys(350)),
		Vector2(view.x, view.y), Vector2(0, view.y)]), Color(0.36, 0.55, 0.5, 0.6))

	# the mountain itself
	var mtn := PackedVector2Array()
	for c in COLS:
		mtn.append(Vector2(c * cw, ys(surface_y(c))))
	mtn.append(Vector2(view.x, ys(surface_y(COLS - 1))))
	mtn.append(Vector2(view.x, view.y))
	mtn.append(Vector2(0, view.y))
	draw_colored_polygon(mtn, Color8(122, 92, 62))
	# surface band per zone
	for c in COLS:
		var zone := zone_of(c)
		var band := Color8(74, 128, 66)
		if zone == "forest":
			band = Color8(52, 110, 58)
		elif zone == "village":
			band = Color8(150, 138, 92)
		elif zone == "pond":
			band = Color8(110, 120, 80)
		if season == 3:
			band = band.lerp(Color(0.9, 0.93, 0.97), 0.55)
		var y0 := ys(surface_y(c))
		var y1 := ys(surface_y(mini(c + 1, COLS - 1)))
		draw_colored_polygon(PackedVector2Array([
			Vector2(c * cw, y0), Vector2((c + 1) * cw, y1),
			Vector2((c + 1) * cw, y1 + ys(16)), Vector2(c * cw, y0 + ys(16))]), band)

	draw_terraces(cw)
	draw_canal(cw)
	draw_forest_and_village(cw)
	draw_pond(cw)
	draw_villagers(cw)

	if raining:
		for i in 90:
			var rx := fmod(i * 137.0 + anim_t * 60.0, view.x)
			var ry := fmod(i * 89.0 + anim_t * 520.0, view.y)
			draw_line(Vector2(rx, ry), Vector2(rx - 4, ry + 14), Color(0.75, 0.85, 1, 0.5), 2.0)

	# zone labels
	var font := ThemeDB.fallback_font
	var label_color := Color(1, 1, 1, 0.85)
	draw_string(font, Vector2(1.5 * cw, ys(140)), "FOREST", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, label_color)
	draw_string(font, Vector2(8.6 * cw, ys(200)), "VILLAGE", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, label_color)
	draw_string(font, Vector2(17.0 * cw, ys(330)), "TERRACES", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, label_color)
	draw_string(font, Vector2(32.0 * cw, ys(590)), "POND", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, label_color)

	# hover highlight
	if hover_col >= 0:
		var hx := hover_col * cw
		draw_rect(Rect2(hx, ys(surface_y(hover_col)) - ys(46), cw, ys(46) + 4),
			Color(1, 1, 1, 0.16))
		draw_rect(Rect2(hx, ys(surface_y(hover_col)) - ys(46), cw, ys(46) + 4),
			Color(1, 1, 1, 0.5), false, 2.0)

func draw_terraces(cw: float) -> void:
	for c in range(VILLAGE_END, TERRACE_END):
		var col: Dictionary = cols[c]
		var x := c * cw
		var y := ys(surface_y(c))
		var next_y := ys(surface_y(c + 1))
		if not col["dug"]:
			# scrubby undug slope
			draw_circle(Vector2(x + cw * 0.5, y - 4), 7, Color8(90, 140, 70))
			continue
		# paddy bed + water
		draw_rect(Rect2(x, y - ys(4), cw, ys(6)), Color8(96, 74, 50))
		if col["water"] > 0.02:
			var wh := ys(3 + col["water"] * 9)
			var shimmer := 0.75 + 0.2 * sin(anim_t * 2.4 + c)
			draw_rect(Rect2(x + 1, y - wh, cw - 2, wh),
				Color(0.35, 0.65, 0.9, shimmer))
		# rice
		if col["rice"] >= 0:
			var stage: float = col["rice"]
			var rice_col := Color8(90, 190, 80).lerp(Color8(235, 190, 60), stage)
			var h := ys(6 + stage * 20)
			for i in 5:
				var rx := x + 4 + i * (cw - 8) / 4.0
				draw_line(Vector2(rx, y - ys(3)), Vector2(rx + sin(anim_t * 1.6 + c + i) * 2.0, y - ys(3) - h),
					rice_col, 2.5)
				if stage > 0.75:
					draw_circle(Vector2(rx, y - ys(3) - h), 3.2, Color8(245, 205, 80))
		# retaining wall on the downhill edge
		var wall_col := Color8(128, 122, 112)
		if col["wall"] <= 0:
			wall_col = Color8(105, 88, 70)
		draw_rect(Rect2(x + cw - 7, y, 7, next_y - y + ys(6)), wall_col)
		for i in 3:
			draw_line(Vector2(x + cw - 7, y + (next_y - y) * i / 3.0),
				Vector2(x + cw, y + (next_y - y) * i / 3.0), Color(0, 0, 0, 0.25), 1.5)
		if col["wall"] > 0 and col["wall"] < 0.6:
			draw_line(Vector2(x + cw - 5, y + 2), Vector2(x + cw - 2, y + (next_y - y) * 0.7),
				Color(0.15, 0.1, 0.05, 0.8), 2.0)
		# sluice gate at the outlet
		var gx := x + cw - 13
		draw_rect(Rect2(gx, y - ys(16), 3, ys(16)), Color8(110, 78, 45))
		draw_rect(Rect2(gx + 8, y - ys(16), 3, ys(16)), Color8(110, 78, 45))
		if col["gate"]:
			draw_rect(Rect2(gx, y - ys(17), 11, 4), Color8(140, 100, 55))
			if col["water"] > 0.05:
				var a := 0.45 + 0.3 * sin(anim_t * 9.0 + c * 2.0)
				draw_line(Vector2(x + cw - 3, y), Vector2(x + cw - 3, next_y),
					Color(0.55, 0.8, 1, a), 3.0)
		else:
			draw_rect(Rect2(gx, y - ys(13), 11, ys(13)), Color8(140, 100, 55))

func canal_points(cw: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(Vector2(2.0 * cw, ys(surface_y(2)) - ys(6)))
	for c in range(3, VILLAGE_END):
		pts.append(Vector2(c * cw, ys(surface_y(c)) - ys(6)))
	for c in range(VILLAGE_END, TERRACE_END):
		pts.append(Vector2(c * cw + 4, ys(surface_y(c)) - ys(7)))
		pts.append(Vector2((c + 1) * cw - 4, ys(surface_y(c)) - ys(7)))
	pts.append(Vector2(TERRACE_END * cw + cw, ys(648) - pond_level * ys(38)))
	return pts

func draw_canal(cw: float) -> void:
	var pts := canal_points(cw)
	# channel bed, then water
	draw_polyline(pts, Color8(90, 70, 48), 7.0)
	draw_polyline(pts, Color(0.35, 0.65, 0.92, 0.9), 4.0)
	# spring pool in the forest
	draw_circle(Vector2(2.0 * cw, ys(surface_y(2)) - ys(5)), 10, Color(0.4, 0.7, 0.95, 0.95))
	draw_circle(Vector2(2.0 * cw - 12, ys(surface_y(2)) - ys(2)), 6, Color8(130, 128, 120))
	draw_circle(Vector2(2.0 * cw + 13, ys(surface_y(2)) - ys(2)), 5, Color8(130, 128, 120))
	# flowing dashes along the canal
	if flow_rate > 0.2 and speed > 0:
		var total := 0.0
		var segs: Array[float] = []
		for i in range(1, pts.size()):
			var l := pts[i].distance_to(pts[i - 1])
			segs.append(l)
			total += l
		for i in 46:
			var d := fmod(anim_t * 130.0 * speed + i * total / 46.0, total)
			var acc := 0.0
			for s in segs.size():
				if d <= acc + segs[s]:
					var p := pts[s].lerp(pts[s + 1], (d - acc) / maxf(1.0, segs[s]))
					draw_circle(p, 2.6, Color(0.85, 0.95, 1, 0.9))
					break
				acc += segs[s]

func draw_forest_and_village(cw: float) -> void:
	var canopy := canopy_color()
	for c in FOREST_END:
		var t: float = cols[c]["tree"]
		if t <= 0:
			continue
		var x := c * cw + cw / 2
		var y := ys(surface_y(c))
		var h := ys(14 + t * 20)
		var r := 8 + t * 8
		draw_rect(Rect2(x - 3, y - h, 6, h), Color8(101, 67, 33))
		draw_circle(Vector2(x, y - h - r * 0.55), r, canopy)
		draw_circle(Vector2(x - r * 0.6, y - h - r * 0.2), r * 0.68, canopy.lightened(0.08))
		draw_circle(Vector2(x + r * 0.6, y - h - r * 0.2), r * 0.68, canopy.darkened(0.08))
	for c in range(FOREST_END, VILLAGE_END):
		if not cols[c]["house"]:
			continue
		var x := c * cw + 2
		var y := ys(surface_y(c))
		var w := cw - 4
		draw_rect(Rect2(x, y - ys(26), w, ys(26)), Color8(238, 226, 200))
		draw_colored_polygon(PackedVector2Array([
			Vector2(x - 4, y - ys(26)), Vector2(x + w / 2, y - ys(46)),
			Vector2(x + w + 4, y - ys(26))]), Color8(150, 105, 55))
		draw_rect(Rect2(x + w / 2 - 5, y - ys(16), 10, ys(16)), Color8(110, 74, 40))
		draw_rect(Rect2(x + 4, y - ys(20), 8, 8), Color8(255, 214, 110))

func draw_pond(cw: float) -> void:
	var x0 := TERRACE_END * cw
	var view := get_viewport_rect().size
	var top := ys(648) - pond_level * ys(38)
	draw_rect(Rect2(x0, top, view.x - x0, ys(648) - top), Color(0.3, 0.62, 0.88, 0.92))
	for i in 5:
		var ly := top + 6 + i * ys(7)
		if ly < ys(646):
			var off := sin(anim_t * 1.8 + i * 1.7) * 6.0
			draw_line(Vector2(x0 + 14 + off, ly), Vector2(x0 + 60 + off, ly),
				Color(1, 1, 1, 0.35), 2.0)
	# reeds
	for i in 7:
		var rx := x0 + 8 + i * 22.0
		draw_line(Vector2(rx, ys(648)), Vector2(rx + sin(anim_t + i) * 2.0, top - ys(12)),
			Color8(70, 140, 80), 2.5)

func draw_villagers(cw: float) -> void:
	var shown := mini(population, 12)
	var clothes := [Color8(200, 80, 60), Color8(60, 100, 190), Color8(230, 180, 60),
		Color8(90, 160, 90), Color8(170, 90, 170)]
	for i in shown:
		# wander between village and upper terraces
		var span := 15.0
		var fx := 8.5 + fmod(i * 1.37 + anim_t * (0.05 + 0.013 * i) * (1.0 if i % 2 == 0 else -1.0), span)
		if fx < 8.5:
			fx += span
		var c := clampi(int(fx), 0, COLS - 1)
		var x := fx * cw
		var y := ys(surface_y(c)) - (ys(6) if cols[c]["dug"] else 0.0)
		var bob := absf(sin(anim_t * 6.0 + i * 2.0)) * 2.0
		draw_rect(Rect2(x - 4, y - 16 - bob, 8, 12), clothes[i % clothes.size()])
		draw_circle(Vector2(x, y - 20 - bob), 4.5, Color8(240, 200, 155))
		draw_rect(Rect2(x - 7, y - 24 - bob, 14, 3), Color8(220, 195, 120)) # straw hat
