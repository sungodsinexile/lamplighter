extends Node2D
## Lamplighter. Night creeps into the city from its gates. Light lamps to hold it back
## so villagers can walk home to the plaza. WASD or arrows to run, Space to light.

const T := 40                      # tile size in pixels
const W := 36
const H := 20
const ORIGIN := Vector2(80, 80)    # top-left of the city on screen

const PLAYER_SPEED := 230.0
const VILLAGER_SPEED := 62.0
const LAMP_RADIUS := 2.6           # tiles kept clear by a lit lamp
const LANTERN_RADIUS := 1.6        # tiles kept clear around the player
const LAMP_BURN := 30.0            # seconds a lamp burns
const OIL_MAX := 4
const NIGHT_LENGTH := 100.0
const SPREAD_TICK := 0.3
const NIGHTS := [
	{"spread": 0.06, "spawn_every": 4.5},
	{"spread": 0.09, "spawn_every": 3.8},
	{"spread": 0.13, "spawn_every": 3.2},
]

const C_STREET := Color(0.55, 0.47, 0.38)
const C_BUILDING := Color(0.13, 0.11, 0.11)
const C_ROOF := Color(0.18, 0.15, 0.14)
const C_PLAZA := Color(0.62, 0.54, 0.42)
const C_DARK := Color(0.02, 0.02, 0.06)
const C_LIGHT := Color(1.0, 0.78, 0.38)
const C_INK := Color(0.95, 0.90, 0.80)

var grid: Array = []               # grid[y][x] = "#" building, "." street, "H" plaza, "O" oil store, "E" gate
var dark: Array = []               # dark[y][x] = bool, the darkness state
var vis: Array = []                # vis[y][x] = float 0..1, drawn darkness, eases toward the state
var lamps: Array = []              # {"cell": Vector2i, "burn": float}
var gates: Array = []              # Vector2i
var villagers: Array = []          # {"pos": Vector2, "path": Array, "i": int, "state": "walking"|"home"|"lost", "t": float}
var particles: Array = []          # {"pos", "vel", "life", "color", "size"}
var floaters: Array = []           # {"pos", "text", "life", "color"}
var rings: Array = []              # {"pos", "r", "life"}

var player := Vector2.ZERO
var oil := OIL_MAX
var night := 0
var clock := 0.0
var spread_t := 0.0
var spawn_t := 0.0
var saved := 0
var lost := 0
var total_saved := 0
var total_lost := 0
var shake := 0.0
var state := "title"               # title, playing, summary, end
var rng := RandomNumberGenerator.new()
var refill_t := 0.0
var _space_was := false
var font: Font
var snd: Dictionary = {}
var players: Array = []            # AudioStreamPlayer pool


func _ready() -> void:
	rng.seed = 7
	font = ThemeDB.fallback_font
	_make_sounds()
	_make_map()
	_reset_night()


# ---------- map ----------

func _make_map() -> void:
	grid = []
	for y in H:
		var row := []
		for x in W:
			row.append("#")
		grid.append(row)
	var rows := [2, 6, 10, 14, 17]
	var cols := [2, 8, 13, 18, 23, 28, 33]
	for y in rows:
		for x in range(2, 34):
			grid[y][x] = "."
	for x in cols:
		for y in range(2, 18):
			grid[y][x] = "."
	# a few blocked stretches so routes are not all equal
	for x in range(14, 18):
		grid[6][x] = "#"
	for y in range(11, 14):
		grid[y][28] = "#"
	for x in range(3, 8):
		grid[14][x] = "#"
	for y in range(3, 6):
		grid[y][23] = "#"
	# gates: streets running out to the city wall
	gates = []
	for g in [[Vector2i(0, 2), Vector2i(1, 0)], [Vector2i(35, 6), Vector2i(-1, 0)], [Vector2i(8, 0), Vector2i(0, 1)],
			[Vector2i(23, 19), Vector2i(0, -1)], [Vector2i(0, 14), Vector2i(1, 0)], [Vector2i(35, 17), Vector2i(-1, 0)]]:
		var c: Vector2i = g[0]
		var d: Vector2i = g[1]
		gates.append(c)
		while grid[c.y][c.x] == "#" or c == g[0]:
			grid[c.y][c.x] = "E" if c == g[0] else "."
			c += d
			if c.x < 0 or c.y < 0 or c.x >= W or c.y >= H:
				break
	for y in range(9, 12):
		for x in range(17, 20):
			grid[y][x] = "H"
	grid[10][13] = "O"
	# lamps at street corners, away from the plaza and the oil store
	lamps = []
	for y in rows:
		for x in cols:
			if grid[y][x] == "." and absi(x - 18) + absi(y - 10) > 2:
				lamps.append({"cell": Vector2i(x, y), "burn": 0.0})


func _reset_night() -> void:
	dark = []
	vis = []
	for y in H:
		var r1 := []
		var r2 := []
		for x in W:
			r1.append(false)
			r2.append(0.0)
		dark.append(r1)
		vis.append(r2)
	for g in gates:
		dark[g.y][g.x] = true
		vis[g.y][g.x] = 1.0
	for l in lamps:
		l["burn"] = 0.0
	villagers = []
	particles = []
	floaters = []
	rings = []
	player = _center(Vector2i(18, 10))
	oil = OIL_MAX
	clock = 0.0
	saved = 0
	lost = 0
	spawn_t = 2.0


func _walkable(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < W and c.y < H and grid[c.y][c.x] != "#"


func _center(c: Vector2i) -> Vector2:
	return ORIGIN + Vector2(c) * T + Vector2(T, T) * 0.5


func _cell(p: Vector2) -> Vector2i:
	var v := (p - ORIGIN) / T
	return Vector2i(floori(v.x), floori(v.y))


# ---------- loop ----------

func _process(delta: float) -> void:
	var space := Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_ENTER)
	var pressed := space and not _space_was
	_space_was = space
	match state:
		"title", "summary":
			if pressed:
				if state == "summary":
					night += 1
					_reset_night()
				state = "playing"
		"end":
			if pressed:
				night = 0
				total_saved = 0
				total_lost = 0
				_reset_night()
				state = "playing"
		"playing":
			_update(delta, pressed)
	_update_effects(delta)
	queue_redraw()


func _update(delta: float, pressed: bool) -> void:
	var cfg: Dictionary = NIGHTS[night]
	clock += delta
	_move_player(delta)
	if pressed:
		_try_light()
	# oil store refill
	if grid[_cell(player).y][_cell(player).x] == "O" and oil < OIL_MAX:
		refill_t += delta
		if refill_t > 0.35:
			refill_t = 0.0
			oil += 1
			_play("refill")
			_float(player + Vector2(0, -24), "+1 oil", C_LIGHT)
	else:
		refill_t = 0.0
	for l in lamps:
		if l["burn"] > 0.0:
			l["burn"] = maxf(0.0, l["burn"] - delta)
			if l["burn"] == 0.0:
				_play("gutter")
	spread_t += delta
	while spread_t >= SPREAD_TICK:
		spread_t -= SPREAD_TICK
		_spread(cfg["spread"])
	spawn_t -= delta
	if spawn_t <= 0.0 and clock < NIGHT_LENGTH - 15.0:
		spawn_t = cfg["spawn_every"] * rng.randf_range(0.7, 1.3)
		_spawn_villager()
	_update_villagers(delta)
	if clock >= NIGHT_LENGTH:
		for v in villagers:
			if v["state"] == "walking":
				v["state"] = "lost"
				lost += 1
		total_saved += saved
		total_lost += lost
		_play("dawn")
		state = "end" if night >= NIGHTS.size() - 1 else "summary"


func _move_player(delta: float) -> void:
	var d := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		d.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		d.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		d.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		d.y += 1
	if d == Vector2.ZERO:
		return
	var speed := PLAYER_SPEED
	if dark[_cell(player).y][_cell(player).x]:
		speed *= 0.55   # the dark drags at your feet
	var step := d.normalized() * speed * delta
	# move each axis separately so you slide along walls; snap toward street centers to make corners forgiving
	var nx := player + Vector2(step.x, 0)
	if _fits(nx):
		player = nx
	elif step.x != 0.0:
		player.y = move_toward(player.y, _center(_cell(player)).y, absf(step.x))
	var ny := player + Vector2(0, step.y)
	if _fits(ny):
		player = ny
	elif step.y != 0.0:
		player.x = move_toward(player.x, _center(_cell(player)).x, absf(step.y))


func _fits(p: Vector2) -> bool:
	var r := 11.0
	for o in [Vector2(-r, -r), Vector2(r, -r), Vector2(-r, r), Vector2(r, r)]:
		if not _walkable(_cell(p + o)):
			return false
	return true


func _try_light() -> void:
	var best = null
	var best_d := T * 1.1
	for l in lamps:
		var dd := player.distance_to(_center(l["cell"]))
		if dd < best_d:
			best_d = dd
			best = l
	if best == null:
		return
	if oil <= 0:
		_float(player + Vector2(0, -24), "no oil", Color(0.9, 0.5, 0.4))
		_play("empty")
		return
	oil -= 1
	best["burn"] = LAMP_BURN
	var p := _center(best["cell"])
	rings.append({"pos": p, "r": 6.0, "life": 0.6})
	for k in 18:
		var a := rng.randf() * TAU
		particles.append({"pos": p, "vel": Vector2(cos(a), sin(a)) * rng.randf_range(60, 180), "life": rng.randf_range(0.3, 0.7),
				"color": C_LIGHT, "size": rng.randf_range(1.5, 3.5)})
	shake = 3.0
	_play("light")


func _protected(c: Vector2i) -> bool:
	var p := _center(c)
	if p.distance_to(player) <= LANTERN_RADIUS * T:
		return true
	for l in lamps:
		if l["burn"] > 0.0 and p.distance_to(_center(l["cell"])) <= LAMP_RADIUS * T:
			return true
	return grid[c.y][c.x] == "H" or grid[c.y][c.x] == "O"


func _spread(chance: float) -> void:
	var newly: Array = []
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			if not _walkable(c):
				continue
			if dark[y][x]:
				if _protected(c) and grid[y][x] != "E":
					dark[y][x] = false   # light pushes the dark back
				continue
			# a street goes dark if a dark neighbor reaches it and nothing protects it
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if _walkable(n) and dark[n.y][n.x] and rng.randf() < chance and not _protected(c):
					newly.append(c)
					break
	for c in newly:
		dark[c.y][c.x] = true


# ---------- villagers ----------

func _spawn_villager() -> void:
	# villagers leave their doors somewhere out in the streets that is still lit
	var options: Array = []
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			if grid[y][x] == "." and not dark[y][x] and absi(x - 18) + absi(y - 10) > 9:
				options.append(c)
	if options.is_empty():
		return
	var start: Vector2i = options[rng.randi_range(0, options.size() - 1)]
	var path := _path(start, Vector2i(18, 10))
	if path.is_empty():
		return
	villagers.append({"pos": _center(start), "path": path, "i": 0, "state": "walking", "t": 0.0,
			"hue": rng.randf_range(0.0, 1.0)})
	_play("door")


func _path(from: Vector2i, to: Vector2i) -> Array:
	var prev := {from: from}
	var q := [from]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		if c == to:
			var out := [c]
			while out[0] != from:
				out.push_front(prev[out[0]])
			return out
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if _walkable(n) and grid[n.y][n.x] != "E" and not prev.has(n):
				prev[n] = c
				q.append(n)
	return []


func _update_villagers(delta: float) -> void:
	for v in villagers:
		v["t"] += delta
		if v["state"] != "walking":
			continue
		var c := _cell(v["pos"])
		if dark[c.y][c.x] and vis[c.y][c.x] > 0.6:
			v["state"] = "lost"
			lost += 1
			shake = 5.0
			_play("lost")
			_float(v["pos"] + Vector2(0, -20), "lost", Color(0.6, 0.6, 0.8))
			continue
		var target: Vector2 = _center(v["path"][v["i"]])
		var speed := VILLAGER_SPEED
		if v["pos"].distance_to(player) < T * 1.5:
			speed *= 1.35   # people walk faster with the lamplighter beside them
		v["pos"] = v["pos"].move_toward(target, speed * delta)
		if v["pos"].distance_to(target) < 1.0:
			v["i"] += 1
			if v["i"] >= v["path"].size():
				v["state"] = "home"
				v["t"] = 0.0
				saved += 1
				_play("home")
				_float(v["pos"] + Vector2(0, -20), "home", C_LIGHT)
	villagers = villagers.filter(func(v): return v["state"] == "walking" or v["t"] < 1.2)


# ---------- effects ----------

func _update_effects(delta: float) -> void:
	for y in H:
		for x in W:
			var target := 1.0 if dark[y][x] else 0.0
			vis[y][x] = move_toward(vis[y][x], target, delta * 1.6)
	for p in particles:
		p["pos"] += p["vel"] * delta
		p["vel"] *= 0.92
		p["life"] -= delta
	particles = particles.filter(func(p): return p["life"] > 0.0)
	for f in floaters:
		f["pos"].y -= 30.0 * delta
		f["life"] -= delta
	floaters = floaters.filter(func(f): return f["life"] > 0.0)
	for r in rings:
		r["r"] += 220.0 * delta
		r["life"] -= delta
	rings = rings.filter(func(r): return r["life"] > 0.0)
	shake = move_toward(shake, 0.0, delta * 20.0)
	position = Vector2(rng.randf_range(-shake, shake), rng.randf_range(-shake, shake))


func _float(p: Vector2, text: String, color: Color) -> void:
	floaters.append({"pos": p, "text": text, "life": 1.0, "color": color})


# ---------- drawing ----------

func _draw() -> void:
	var dusk := clampf(clock / NIGHT_LENGTH, 0.0, 1.0) if state == "playing" else (1.0 if state != "title" else 0.0)
	draw_rect(Rect2(-20, -20, 1640, 940), Color(0.06, 0.05, 0.08))
	# tiles
	for y in H:
		for x in W:
			var r := Rect2(ORIGIN + Vector2(x, y) * T, Vector2(T, T))
			match grid[y][x]:
				"#":
					draw_rect(r, C_BUILDING)
					draw_rect(r.grow(-4), C_ROOF)
				"H":
					draw_rect(r, C_PLAZA)
				"O":
					draw_rect(r, C_STREET)
					draw_rect(r.grow(-8), Color(0.45, 0.30, 0.12))
				_:
					draw_rect(r, C_STREET)
	# dusk falls over everything that isn't lit
	draw_rect(Rect2(ORIGIN, Vector2(W, H) * T), Color(0.04, 0.05, 0.14, 0.20 + 0.45 * dusk))
	# glow from lamps, the plaza fire and the player's lantern
	_glow(_center(Vector2i(18, 10)), 2.4 * T, 0.30, 1.0)
	for l in lamps:
		var lp := _center(l["cell"])
		if l["burn"] > 0.0:
			var flick := 1.0
			if l["burn"] < 6.0:
				flick = 0.55 + 0.45 * absf(sin(clock * 14.0 + lp.x))   # guttering
			_glow(lp, LAMP_RADIUS * T, 0.33 * flick, flick)
	_glow(player, LANTERN_RADIUS * T, 0.22, 1.0)
	# darkness, drawn soft
	for y in H:
		for x in W:
			var a: float = vis[y][x]
			if a <= 0.01:
				continue
			var c := _center(Vector2i(x, y))
			draw_rect(Rect2(c - Vector2(T, T) * 0.5, Vector2(T, T)), Color(C_DARK, a * 0.92))
			draw_circle(c, T * 0.75, Color(C_DARK, a * 0.35))
	# lamp posts
	for l in lamps:
		var lp := _center(l["cell"])
		var lit: bool = l["burn"] > 0.0
		draw_line(lp + Vector2(0, 10), lp + Vector2(0, -6), Color(0.1, 0.1, 0.1), 3.0)
		draw_circle(lp + Vector2(0, -9), 6.0, C_LIGHT if lit else Color(0.30, 0.28, 0.25))
		if lit:
			var frac: float = l["burn"] / LAMP_BURN
			draw_arc(lp, 15, -PI / 2, -PI / 2 + TAU * frac, 20, Color(C_LIGHT, 0.7), 2.0)
		elif player.distance_to(lp) < T * 1.1 and state == "playing":
			draw_arc(lp, 15, 0, TAU, 20, Color(C_INK, 0.6 + 0.3 * sin(clock * 8.0)), 1.5)
	draw_string(font, _center(Vector2i(13, 10)) + Vector2(-14, 30), "OIL", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_LIGHT)
	draw_string(font, _center(Vector2i(18, 10)) + Vector2(-20, 4), "HOME", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.25, 0.15, 0.08))
	# villagers
	for v in villagers:
		var col := Color.from_hsv(v["hue"], 0.35, 0.95)
		var a := 1.0
		if v["state"] == "lost":
			col = Color(0.25, 0.25, 0.35)
			a = clampf(1.2 - v["t"], 0.0, 1.0)
		elif v["state"] == "home":
			a = clampf(1.2 - v["t"], 0.0, 1.0)
		var bob := sin(v["t"] * 9.0) * 1.5
		draw_circle(v["pos"] + Vector2(0, bob), 7.0, Color(col, a))
		draw_circle(v["pos"] + Vector2(0, bob - 9), 4.5, Color(col.lightened(0.2), a))
	# player
	var pb := sin(clock * 12.0) * 1.5
	draw_circle(player + Vector2(0, pb), 10.0, Color(0.20, 0.25, 0.45))
	draw_circle(player + Vector2(0, pb - 12), 6.0, Color(0.85, 0.75, 0.65))
	draw_circle(player + Vector2(9, pb - 2), 4.0, C_LIGHT)
	# effects
	for r in rings:
		draw_arc(r["pos"], r["r"], 0, TAU, 32, Color(C_LIGHT, r["life"]), 3.0)
	for p in particles:
		draw_circle(p["pos"], p["size"], Color(p["color"], clampf(p["life"] * 2.0, 0.0, 1.0)))
	for f in floaters:
		draw_string(font, f["pos"] - Vector2(20, 0), f["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(f["color"], f["life"]))
	_draw_hud()


func _glow(p: Vector2, radius: float, strength: float, scale: float) -> void:
	for k in 5:
		var f := 1.0 - k * 0.2
		draw_circle(p, radius * f * scale, Color(C_LIGHT, strength * 0.22))


func _draw_hud() -> void:
	var y := 40.0
	draw_string(font, Vector2(80, y), "Night %d of %d" % [night + 1, NIGHTS.size()], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, C_INK)
	draw_string(font, Vector2(260, y), "Oil", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, C_INK)
	for k in OIL_MAX:
		var r := Rect2(Vector2(300 + k * 22, y - 15), Vector2(16, 18))
		draw_rect(r, C_LIGHT if k < oil else Color(C_INK, 0.15))
	draw_string(font, Vector2(420, y), "Home  %d" % saved, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, C_LIGHT)
	draw_string(font, Vector2(530, y), "Lost  %d" % lost, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.65, 0.65, 0.85))
	# time until dawn
	var bar := Rect2(Vector2(700, y - 14), Vector2(400, 14))
	draw_rect(bar, Color(C_INK, 0.12))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(clock / NIGHT_LENGTH, 0, 1), bar.size.y)), Color(0.45, 0.45, 0.75))
	draw_string(font, Vector2(1110, y), "dawn", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, C_INK)
	draw_string(font, Vector2(80, 875), "WASD or arrows to run.  Space to light a lamp (1 oil).  Refill at the oil store.  Lamps burn out.",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(C_INK, 0.6))
	match state:
		"title":
			_card("Lamplighter", "Night is falling, and the dark is coming in through the city gates.\n\nPeople are walking home to the plaza. Anyone caught in the dark is lost.\n\nRun the streets and light the lamps. You carry four measures of oil, and every lamp costs one. Lamps burn out, so choose which streets to save.\n\nPress Space to begin.")
		"summary":
			_card("Dawn", "Night %d is over.\n\n%d made it home.\n%d were lost in the dark.\n\nThe next night will come faster.\n\nPress Space when you're ready." % [night + 1, saved, lost])
		"end":
			_card("The last dawn", "Over three nights, %d people made it home and %d were lost.\n\nPress Space to play again." % [total_saved, total_lost])


func _card(title: String, body: String) -> void:
	var r := Rect2(Vector2(450, 220), Vector2(700, 420))
	draw_rect(r, Color(0.08, 0.07, 0.10, 0.94))
	draw_rect(r, Color(C_LIGHT, 0.6), false, 2.0)
	draw_string(font, r.position + Vector2(40, 64), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, C_LIGHT)
	draw_multiline_string(font, r.position + Vector2(40, 110), body, HORIZONTAL_ALIGNMENT_LEFT, 620, 18, -1, C_INK)


# ---------- sound ----------

func _make_sounds() -> void:
	snd["light"] = _tone([880.0, 1320.0], 0.25, 0.35)
	snd["refill"] = _tone([520.0], 0.08, 0.25)
	snd["home"] = _tone([660.0, 990.0], 0.35, 0.30)
	snd["lost"] = _tone([110.0, 82.0], 0.45, 0.45)
	snd["gutter"] = _tone([300.0, 200.0], 0.2, 0.15)
	snd["empty"] = _tone([180.0], 0.12, 0.25)
	snd["door"] = _tone([440.0], 0.05, 0.08)
	snd["dawn"] = _tone([523.0, 659.0, 784.0], 0.9, 0.3)
	for k in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)


## A soft bell: each frequency in turn, decaying.
func _tone(freqs: Array, length: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var f: float = freqs[mini(int(t / length * freqs.size()), freqs.size() - 1)]
		var env := exp(-4.0 * t / length) * minf(1.0, t * 200.0)
		var s := sin(TAU * f * t) * env * volume
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32000))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


func _play(name: String) -> void:
	if not snd.has(name):
		return
	for p in players:
		if not p.playing:
			p.stream = snd[name]
			p.play()
			return
