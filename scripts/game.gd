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
	{"map": "market", "name": "The Market Ward", "spread": 0.065, "spawn_every": 4.6,
	 "hint": "A quiet grid of shops. The oil store is close to home."},
	{"map": "docks", "name": "The Docks", "spread": 0.10, "spawn_every": 3.6,
	 "hint": "Long piers reach out over the water. The oil waits at the end of one."},
	{"map": "canal", "name": "The Canal Quarter", "spread": 0.10, "spawn_every": 3.4,
	 "hint": "Only two bridges cross the canal, and the oil is on the far side."},
	{"map": "hill", "name": "The Hill", "spread": 0.11, "spawn_every": 3.0,
	 "hint": "Ring roads, and spokes that never line up. The oil is out near a gate."},
	{"map": "wall", "name": "The Old Wall", "spread": 0.14, "spawn_every": 2.8,
	 "hint": "Crooked alleys inside the oldest wall. The dark comes in from everywhere. The last night."},
]
const HOME := Vector2i(18, 10)
const C_WATER := Color(0.10, 0.16, 0.26)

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
var embers: Array = []             # title screen embers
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
var results: Array = []            # [saved, lost] per night
var shake := 0.0
var state := "title"               # title, playing, summary, end
var rng := RandomNumberGenerator.new()
var refill_t := 0.0
var field: Dictionary = {}         # cell -> cost to reach home; villagers walk downhill toward light
var field_t := 0.0
var pending: Array = []            # {"cell": street cell, "window": building cell, "t": seconds until they step out}
var _space_was := false
var font: Font
var snd: Dictionary = {}
var players: Array = []            # AudioStreamPlayer pool


func _ready() -> void:
	rng.seed = 7
	font = ThemeDB.fallback_font
	_make_sounds()
	_make_music()
	_reset_night()


# ---------- map ----------

func _make_map(which: String = "market") -> void:
	grid = []
	for y in H:
		var row := []
		for x in W:
			row.append("#")
		grid.append(row)
	gates = []
	var oils: Array = []
	match which:
		"market":
			# a plain grid, three gates: the night that teaches the game
			for y in [2, 6, 10, 14, 17]:
				_h(y, 2, 33)
			for x in [2, 8, 13, 18, 23, 28, 33]:
				_v(x, 2, 17)
			_fill(14, 17, 6, 6, "#")
			_fill(28, 28, 11, 13, "#")
			_gate(Vector2i(0, 2), Vector2i(1, 0))
			_gate(Vector2i(35, 10), Vector2i(-1, 0))
			_gate(Vector2i(18, 19), Vector2i(0, -1))
			oils = [Vector2i(13, 10)]   # close to home: the night that teaches
		"canal":
			# a canal splits the city; only two bridges cross it
			for y in [3, 10, 16]:
				_h(y, 2, 33)
			_v(4, 3, 16)
			_v(10, 3, 16)
			_v(15, 10, 16)
			_v(21, 3, 16)
			_v(31, 3, 16)
			_h(7, 4, 10)
			_h(13, 21, 31)
			_h(7, 15, 21)
			_v(15, 3, 7)
			_fill(26, 27, 0, H - 1, "~")
			_fill(26, 27, 10, 10, ".")
			_fill(26, 27, 16, 16, ".")
			_gate(Vector2i(0, 3), Vector2i(1, 0))
			_gate(Vector2i(0, 16), Vector2i(1, 0))
			_gate(Vector2i(35, 10), Vector2i(-1, 0))
			_gate(Vector2i(21, 0), Vector2i(0, 1))
			_gate(Vector2i(10, 19), Vector2i(0, -1))
			oils = [Vector2i(31, 16)]   # across the canal: every refill crosses a bridge
		"docks":
			# a waterfront city with piers out over the harbor
			for y in [2, 6, 12]:
				_h(y, 2, 33)
			for x in [2, 8, 13, 23, 28, 33]:
				_v(x, 2, 12)
			_v(18, 2, 12)
			_fill(0, W - 1, 13, H - 1, "~")
			for x in [5, 11, 17, 24, 30]:
				_v(x, 13, 18)
				_h(18, x - 1, x + 1)
			_gate(Vector2i(0, 2), Vector2i(1, 0))
			_gate(Vector2i(35, 6), Vector2i(-1, 0))
			_gate(Vector2i(0, 12), Vector2i(1, 0))
			_gate(Vector2i(35, 12), Vector2i(-1, 0))
			oils = [Vector2i(30, 18)]   # at the end of the last pier
		"wall":
			# crooked alleys inside the old city wall; five gates
			_ring(1, 1, 34, 18)
			_h(4, 4, 14)
			_h(4, 20, 31)
			_v(4, 4, 9)
			_v(14, 4, 8)
			_h(8, 6, 14)
			_v(6, 8, 15)
			_h(15, 4, 12)
			_v(4, 12, 15)
			_h(12, 1, 4)
			_v(12, 10, 18)
			_h(10, 9, 17)
			_v(9, 8, 10)
			_v(18, 1, 8)
			_v(18, 12, 18)
			_v(20, 4, 8)
			_h(7, 20, 26)
			_v(26, 7, 14)
			_h(10, 19, 26)
			_h(14, 22, 31)
			_v(31, 4, 14)
			_v(22, 14, 18)
			_h(16, 26, 34)
			_gate(Vector2i(0, 5), Vector2i(1, 0))
			_gate(Vector2i(0, 15), Vector2i(1, 0))
			_gate(Vector2i(10, 0), Vector2i(0, 1))
			_gate(Vector2i(35, 9), Vector2i(-1, 0))
			_gate(Vector2i(27, 19), Vector2i(0, -1))
			oils = [Vector2i(26, 12)]
		"hill":
			# ring roads around the plaza, joined by spokes that never line up
			_ring(13, 6, 23, 14)
			_ring(7, 3, 29, 16)
			_ring(2, 1, 33, 18)
			_v(18, 6, 9)
			_v(18, 11, 14)
			_h(10, 7, 13)
			_h(10, 23, 29)
			_v(24, 1, 3)
			_v(10, 16, 18)
			_h(5, 2, 7)
			_h(14, 29, 33)
			_gate(Vector2i(0, 5), Vector2i(1, 0))
			_gate(Vector2i(35, 14), Vector2i(-1, 0))
			_gate(Vector2i(24, 0), Vector2i(0, 1))
			_gate(Vector2i(10, 19), Vector2i(0, -1))
			_gate(Vector2i(0, 12), Vector2i(1, 0))
			_gate(Vector2i(35, 5), Vector2i(-1, 0))
			oils = [Vector2i(24, 3)]    # out on the middle ring, near a gate: refilling means going toward the dark
	_fill(HOME.x - 1, HOME.x + 1, HOME.y - 1, HOME.y + 1, "H")
	for o in oils:
		grid[o.y][o.x] = "O"
	_place_lamps()


func _h(y: int, x0: int, x1: int) -> void:
	_fill(x0, x1, y, y, ".")


func _v(x: int, y0: int, y1: int) -> void:
	_fill(x, x, y0, y1, ".")


func _ring(x0: int, y0: int, x1: int, y1: int) -> void:
	_h(y0, x0, x1)
	_h(y1, x0, x1)
	_v(x0, y0, y1)
	_v(x1, y0, y1)


func _fill(x0: int, x1: int, y0: int, y1: int, ch: String) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			grid[y][x] = ch


## A gate at the city wall, with a street running inward until it meets the streets.
func _gate(c: Vector2i, d: Vector2i) -> void:
	gates.append(c)
	grid[c.y][c.x] = "E"
	var n := c + d
	while n.x >= 0 and n.y >= 0 and n.x < W and n.y < H and grid[n.y][n.x] == "#":
		grid[n.y][n.x] = "."
		n += d


## Lamps at every junction and corner, and along long straight streets.
func _place_lamps() -> void:
	lamps = []
	var cells: Array = []
	for y in H:
		for x in W:
			if grid[y][x] != ".":
				continue
			var c := Vector2i(x, y)
			if absi(x - HOME.x) + absi(y - HOME.y) <= 2:
				continue
			var nb: Array = []
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if _walkable(c + d) and grid[(c + d).y][(c + d).x] != "E":
					nb.append(d)
			var corner: bool = nb.size() == 2 and nb[0] + nb[1] != Vector2i.ZERO
			if nb.size() >= 3 or corner:
				cells.append(c)
	for c in cells:
		lamps.append({"cell": c, "burn": 0.0})
	# fill long straight stretches
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			if grid[y][x] != "." or absi(x - HOME.x) + absi(y - HOME.y) <= 2:
				continue
			var near := false
			for l in lamps:
				if absi(l["cell"].x - x) + absi(l["cell"].y - y) < 5:
					near = true
					break
			if not near:
				lamps.append({"cell": c, "burn": 0.0})


func _reset_night() -> void:
	_make_map(NIGHTS[night]["map"])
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
	pending = []
	particles = []
	floaters = []
	rings = []
	player = _center(HOME)
	field_t = 0.0
	_compute_field()
	oil = OIL_MAX
	clock = 0.0
	saved = 0
	lost = 0
	spawn_t = 2.0


func _walkable(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < W and c.y < H and grid[c.y][c.x] != "#" and grid[c.y][c.x] != "~"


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
		"title":
			if pressed:
				night = 0
				_reset_night()
				state = "intro"
		"summary":
			if pressed:
				night += 1
				_reset_night()
				state = "intro"
		"intro":
			if pressed:
				state = "playing"
				_play("light")
		"end":
			if pressed:
				night = 0
				total_saved = 0
				total_lost = 0
				results = []
				_reset_night()
				state = "intro"
		"playing":
			_update(delta, pressed)
	_update_effects(delta)
	_update_music(delta)
	if state == "title":
		if embers.size() < 40 and rng.randf() < 0.3:
			embers.append({"pos": Vector2(800 + rng.randf_range(-40, 40), 330), "vel": Vector2(rng.randf_range(-20, 20), rng.randf_range(-50, -20)),
					"size": rng.randf_range(1.0, 2.5), "a": 0.9})
		for e in embers:
			e["pos"] += e["vel"] * delta
			e["vel"].x += rng.randf_range(-30, 30) * delta
			e["a"] -= delta * 0.3
		embers = embers.filter(func(e): return e["a"] > 0.0)
	queue_redraw()


func _update(delta: float, pressed: bool) -> void:
	var cfg: Dictionary = NIGHTS[night]
	clock += delta
	_move_player(delta)
	if pressed:
		_try_light()
	# oil stores refill the can the moment you step on them
	var pc := _cell(player)
	if grid[pc.y][pc.x] == "O" and oil < OIL_MAX:
		_float(player + Vector2(0, -24), "+%d oil" % (OIL_MAX - oil), C_LIGHT)
		oil = OIL_MAX
		rings.append({"pos": _center(pc), "r": 6.0, "life": 0.4})
		_play("refill")
	for l in lamps:
		if l["burn"] > 0.0:
			var press := 2.5 if _dark_near(l["cell"]) else 1.0   # the dark presses on lamps at the front
			l["pressed"] = press > 1.0
			l["burn"] = maxf(0.0, l["burn"] - delta * press)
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
	_update_pending(delta)
	field_t -= delta
	if field_t <= 0.0:
		field_t = 0.4
		_compute_field()
	_update_villagers(delta)
	if clock >= NIGHT_LENGTH:
		for v in villagers:
			if v["state"] == "walking":
				v["state"] = "lost"
				lost += 1
		total_saved += saved
		total_lost += lost
		results.append([saved, lost])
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
	# Corner assist: when pushing into a wall, look for the nearby street that opens in that
	# direction and slide toward its center line, so turns forgive being a little early or late.
	for axis in [0, 1]:
		var amt: float = step.x if axis == 0 else step.y
		if amt == 0.0:
			continue
		var moved := player + (Vector2(amt, 0) if axis == 0 else Vector2(0, amt))
		if _fits(moved):
			player = moved
			continue
		var dir := Vector2i(int(signf(amt)), 0) if axis == 0 else Vector2i(0, int(signf(amt)))
		var here := _cell(player)
		var best = null
		var best_d := INF
		for off in [-1, 0, 1]:
			var cand := here + (Vector2i(0, off) if axis == 0 else Vector2i(off, 0))
			if _walkable(cand) and _walkable(cand + dir):
				var dd := player.distance_to(_center(cand))
				if dd < best_d and dd < T * 0.9:
					best_d = dd
					best = cand
		if best != null:
			var target := _center(best)
			if axis == 0:
				player.y = move_toward(player.y, target.y, absf(amt) * 1.6)
			else:
				player.x = move_toward(player.x, target.x, absf(amt) * 1.6)


func _fits(p: Vector2) -> bool:
	var r := 9.0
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


func _dark_near(c: Vector2i) -> bool:
	var r := ceili(LAMP_RADIUS) + 1
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			if x >= 0 and y >= 0 and x < W and y < H and dark[y][x]:
				if Vector2(x - c.x, y - c.y).length() <= LAMP_RADIUS + 1.5:
					return true
	return false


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
			if grid[y][x] == "." and not dark[y][x] and absi(x - HOME.x) + absi(y - HOME.y) > 9 and field.has(Vector2i(x, y)):
				options.append(Vector2i(x, y))
	if options.is_empty():
		return
	var start: Vector2i = options[rng.randi_range(0, options.size() - 1)]
	var window := start
	for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var b: Vector2i = start + d
		if b.x >= 0 and b.y >= 0 and b.x < W and b.y < H and grid[b.y][b.x] == "#":
			window = b
			break
	pending.append({"cell": start, "window": window, "t": 1.6})
	_play("window")


func _update_pending(delta: float) -> void:
	for p in pending:
		p["t"] -= delta
		if p["t"] <= 0.0:
			var c: Vector2i = p["cell"]
			villagers.append({"pos": _center(c), "next": c, "state": "walking", "t": 0.0, "hue": rng.randf_range(0.0, 1.0)})
			rings.append({"pos": _center(c), "r": 4.0, "life": 0.7})
			_play("door")
	pending = pending.filter(func(p): return p["t"] > 0.0)


## Cost to walk home from every street, where lit streets are cheap and dark ones very dear.
## Villagers step toward lower cost, so they follow the light you lay down and reroute as it changes.
func _compute_field() -> void:
	field = {HOME: 0}
	var buckets := {0: [HOME]}
	var cur := 0
	var max_cost := 6000
	while cur <= max_cost:
		if buckets.has(cur):
			for c in buckets[cur]:
				if field.get(c, -1) != cur:
					continue
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = c + d
					if not _walkable(n) or grid[n.y][n.x] == "E":
						continue
					var step := 3
					if dark[n.y][n.x]:
						step = 40
					elif _lit(n):
						step = 1
					var nc: int = cur + step
					if not field.has(n) or nc < field[n]:
						field[n] = nc
						if not buckets.has(nc):
							buckets[nc] = []
						buckets[nc].append(n)
			buckets.erase(cur)
		if buckets.is_empty():
			break
		cur += 1


## Shortest street path between two cells (used by the test bot).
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


func _lit(c: Vector2i) -> bool:
	if grid[c.y][c.x] == "H" or grid[c.y][c.x] == "O":
		return true
	var p := _center(c)
	for l in lamps:
		if l["burn"] > 0.0 and p.distance_to(_center(l["cell"])) <= LAMP_RADIUS * T:
			return true
	return p.distance_to(player) <= LANTERN_RADIUS * T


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
		var target := _center(v["next"])
		var speed := VILLAGER_SPEED * (1.3 if _lit(c) else 0.55)   # brisk in lamplight, slow in the gloom
		if v["pos"].distance_to(player) < T * 1.5:
			speed *= 1.35   # people walk faster with the lamplighter beside them
		v["pos"] = v["pos"].move_toward(target, speed * delta)
		if v["pos"].distance_to(target) < 1.0:
			var here: Vector2i = v["next"]
			if grid[here.y][here.x] == "H":
				v["state"] = "home"
				v["t"] = 0.0
				saved += 1
				_play("home")
				_float(v["pos"] + Vector2(0, -20), "home", C_LIGHT)
				continue
			var best: Vector2i = here
			var best_cost: int = field.get(here, 999999)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = here + d
				if field.has(n) and field[n] < best_cost:
					best_cost = field[n]
					best = n
			v["next"] = best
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
				"~":
					draw_rect(r, C_WATER)
					draw_line(r.position + Vector2(6, 14 + 3 * sin(clock * 2 + x)), r.position + Vector2(30, 14 + 3 * sin(clock * 2 + x)), Color(0.3, 0.4, 0.6, 0.5), 2.0)
				"O":
					draw_rect(r, C_STREET)
					draw_rect(r.grow(-8), Color(0.45, 0.30, 0.12))
				_:
					draw_rect(r, C_STREET)
	# gloom: unlit streets are cold and gray, so the warm lit paths read at a glance
	for y in H:
		for x in W:
			var ch: String = grid[y][x]
			if (ch == "." or ch == "E") and not _lit(Vector2i(x, y)):
				draw_rect(Rect2(ORIGIN + Vector2(x, y) * T, Vector2(T, T)), Color(0.12, 0.14, 0.24, 0.5))
	# dusk falls over everything that isn't lit
	draw_rect(Rect2(ORIGIN, Vector2(W, H) * T), Color(0.04, 0.05, 0.14, 0.20 + 0.45 * dusk))
	# glow from lamps, the plaza fire and the player's lantern
	_glow(_center(HOME), 2.4 * T, 0.30, 1.0)
	for l in lamps:
		var lp := _center(l["cell"])
		if l["burn"] > 0.0:
			var flick := 1.0
			if l["burn"] < 6.0:
				flick = 0.55 + 0.45 * absf(sin(clock * 14.0 + lp.x))   # guttering
			elif l.get("pressed", false):
				flick = 0.85 + 0.15 * sin(clock * 22.0 + lp.y)         # the dark leaning on it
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
	for y in H:
		for x in W:
			if grid[y][x] == "O":
				draw_string(font, _center(Vector2i(x, y)) + Vector2(-12, 32), "OIL", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_LIGHT)
	draw_string(font, _center(HOME) + Vector2(-20, 4), "HOME", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.25, 0.15, 0.08))
	# lit windows: someone is about to step out
	for p in pending:
		var wr := Rect2(ORIGIN + Vector2(p["window"]) * T + Vector2(12, 10), Vector2(16, 20))
		var pulse := 0.6 + 0.4 * sin(clock * 12.0)
		draw_rect(wr.grow(6), Color(C_LIGHT, 0.18 * pulse))
		draw_rect(wr, Color(C_LIGHT, 0.85 * pulse))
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
		if v["state"] == "walking" and v["t"] < 2.0:
			var fa := clampf(2.0 - v["t"], 0.0, 1.0)
			draw_arc(v["pos"], 14.0, 0, TAU, 20, Color(1, 1, 1, 0.7 * fa), 2.0)
			draw_string(font, v["pos"] + Vector2(-4, -22), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, fa))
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
	if state == "title":
		_title()
		return
	var y := 40.0
	draw_string(font, Vector2(80, y), "Night %d: %s" % [night + 1, NIGHTS[night]["name"]], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, C_INK)
	draw_string(font, Vector2(400, y), "Oil", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, C_INK)
	for k in OIL_MAX:
		var r := Rect2(Vector2(440 + k * 22, y - 15), Vector2(16, 18))
		draw_rect(r, C_LIGHT if k < oil else Color(C_INK, 0.15))
	draw_string(font, Vector2(560, y), "Home %d" % saved, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, C_LIGHT)
	draw_string(font, Vector2(650, y), "Lost %d" % lost, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.65, 0.65, 0.85))
	# time until dawn
	var bar := Rect2(Vector2(760, y - 14), Vector2(360, 14))
	draw_rect(bar, Color(C_INK, 0.12))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(clock / NIGHT_LENGTH, 0, 1), bar.size.y)), Color(0.45, 0.45, 0.75))
	draw_string(font, Vector2(1110, y), "dawn", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, C_INK)
	draw_string(font, Vector2(80, 875), "WASD or arrows to run.  Space to light a lamp (1 oil).  One oil store per night.  People crawl through the gray gloom.",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(C_INK, 0.6))
	match state:
		"title":
			_title()
		"intro":
			_card("Night %d: %s" % [night + 1, NIGHTS[night]["name"]], NIGHTS[night]["hint"] + "\n\nRun the streets (WASD or arrows) and light lamps (Space, one oil each). Step on the oil store to refill. Lamps burn out, faster when the dark presses on them.\n\nPeople walk toward the light and crawl through the gray gloom. When a window lights up, someone is about to step out.\n\nPress Space when you're ready.")
		"summary":
			_card("Dawn", "Night %d is over.\n\n%d made it home.\n%d were lost in the dark.\n\nTomorrow night: %s. The dark will come faster.\n\nPress Space when you're ready." % [night + 1, saved, lost, NIGHTS[night + 1]["name"]])
		"end":
			var lines := ""
			for i in results.size():
				var r: Array = results[i]
				var share := float(r[0]) / maxf(r[0] + r[1], 1)
				var lamps_txt := "* * *" if share >= 0.9 else ("* *" if share >= 0.7 else ("*" if share >= 0.45 else "-"))
				lines += "%s:  %d home, %d lost   %s\n" % [NIGHTS[i]["name"], r[0], r[1], lamps_txt]
			_card("The last dawn", "Five nights are over.\n\n%s\nIn all, %d people made it home and %d were lost.\n\nPress Space to play again." % [lines, total_saved, total_lost])


func _title() -> void:
	var r := Rect2(Vector2.ZERO, Vector2(1600, 900))
	draw_rect(r, Color(0.02, 0.02, 0.05, 0.72))
	var t := Time.get_ticks_msec() * 0.001
	# a single street lamp, flickering
	var lp := Vector2(800, 330)
	var flick := 0.9 + 0.1 * sin(t * 13.0) * sin(t * 7.3)
	for k in 6:
		draw_circle(lp, (220 - k * 34) * flick, Color(C_LIGHT, 0.05))
	draw_line(lp + Vector2(0, 30), lp + Vector2(0, 190), Color(0.08, 0.07, 0.07), 8.0)
	draw_rect(Rect2(lp + Vector2(-16, -26), Vector2(32, 44)), Color(0.10, 0.09, 0.09))
	draw_rect(Rect2(lp + Vector2(-11, -20), Vector2(22, 32)), Color(C_LIGHT, flick))
	draw_string(font, Vector2(0, 620), "LAMPLIGHTER", HORIZONTAL_ALIGNMENT_CENTER, 1600, 72, Color(C_LIGHT, 0.95))
	draw_string(font, Vector2(0, 670), "The dark is coming in through the gates. Light the way home.", HORIZONTAL_ALIGNMENT_CENTER, 1600, 22, Color(C_INK, 0.85))
	var a := 0.5 + 0.5 * sin(t * 3.0)
	draw_string(font, Vector2(0, 760), "Press Space", HORIZONTAL_ALIGNMENT_CENTER, 1600, 22, Color(C_INK, a))
	for e in embers:
		draw_circle(e["pos"], e["size"], Color(C_LIGHT, e["a"]))


func _card(title: String, body: String) -> void:
	var r := Rect2(Vector2(450, 220), Vector2(700, 420))
	draw_rect(r, Color(0.08, 0.07, 0.10, 0.94))
	draw_rect(r, Color(C_LIGHT, 0.6), false, 2.0)
	draw_string(font, r.position + Vector2(40, 64), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, C_LIGHT)
	draw_multiline_string(font, r.position + Vector2(40, 110), body, HORIZONTAL_ALIGNMENT_LEFT, 620, 18, -1, C_INK)


# ---------- sound ----------

# ---------- music ----------
# Two looping layers generated at startup: a calm minor-key pad with a sparse plucked melody,
# and a tension layer (heartbeat pulse and high shimmer) that fades in as the dark spreads.

var music_calm: AudioStreamPlayer
var music_tense: AudioStreamPlayer


func _make_music() -> void:
	var rate := 16000
	var length := 16.0
	var n := int(rate * length)
	var chords := [[146.83, 174.61, 220.0], [116.54, 146.83, 174.61], [174.61, 220.0, 261.63], [130.81, 164.81, 196.0]]
	var melody := [587.33, 0, 698.46, 0, 0, 659.26, 587.33, 0, 523.25, 0, 0, 0, 440.0, 0, 523.25, 0,
			587.33, 0, 0, 783.99, 698.46, 0, 659.26, 0, 587.33, 0, 0, 0, 0, 0, 440.0, 0]
	var calm := PackedByteArray()
	calm.resize(n * 2)
	var tense := PackedByteArray()
	tense.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		# pad: each chord lasts 4 s and fades in and out so the loop is seamless
		var ci := int(t / 4.0) % 4
		var ct := fmod(t, 4.0)
		var env := minf(1.0, ct / 1.2) * minf(1.0, (4.0 - ct) / 1.2)
		var pad := 0.0
		for f in chords[ci]:
			pad += sin(TAU * f * t) + 0.5 * sin(TAU * f * 1.003 * t)
		pad *= env * 0.045
		# melody: plucked notes on an eighth-note grid
		var mi := int(t / 0.5) % melody.size()
		var mt := fmod(t, 0.5)
		var mf: float = melody[mi]
		var mel := 0.0
		if mf > 0.0:
			mel = (sin(TAU * mf * t) + 0.3 * sin(TAU * mf * 2.0 * t)) * exp(-5.0 * mt) * _fade(mt, 0.5, 0.006, 0.04) * 0.10
		calm.encode_s16(i * 2, int(clampf(pad + mel, -1.0, 1.0) * 32000))
		# tension: a double heartbeat each second over a low rumble that breathes slowly
		var bt := fmod(t, 1.0)
		var beat := 0.0
		if bt < 0.16:
			beat = sin(TAU * 55.0 * bt) * exp(-30.0 * bt) * _fade(bt, 0.16, 0.005, 0.03)
		elif bt > 0.22 and bt < 0.38:
			var b2 := bt - 0.22
			beat = sin(TAU * 55.0 * b2) * exp(-30.0 * b2) * _fade(b2, 0.16, 0.005, 0.03) * 0.7
		var swell := 0.5 - 0.5 * cos(TAU * t / length)          # one slow breath per loop, zero at the seam
		var rumble := (sin(TAU * 36.75 * t) + 0.6 * sin(TAU * 55.0 * t)) * (0.4 + 0.6 * swell) * 0.05
		tense.encode_s16(i * 2, int(clampf(beat * 0.5 + rumble, -1.0, 1.0) * 32000))
	music_calm = _loop_player(calm, rate, n)
	music_tense = _loop_player(tense, rate, n)
	music_tense.volume_db = -60.0


func _loop_player(data: PackedByteArray, rate: int, n: int) -> AudioStreamPlayer:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	var p := AudioStreamPlayer.new()
	p.stream = w
	p.volume_db = -6.0
	add_child(p)
	p.play()
	return p


func _update_music(delta: float) -> void:
	if music_tense == null:
		return
	var target := -60.0
	if state == "playing":
		var streets := 0
		var dark_n := 0
		for y in H:
			for x in W:
				if grid[y][x] == ".":
					streets += 1
					if dark[y][x]:
						dark_n += 1
		var frac := float(dark_n) / maxf(streets, 1)
		target = lerpf(-30.0, -4.0, clampf(frac * 1.6, 0.0, 1.0))
	music_tense.volume_db = move_toward(music_tense.volume_db, target, delta * 20.0)


func _make_sounds() -> void:
	snd["light"] = _tone([880.0, 1320.0], 0.25, 0.35)
	snd["refill"] = _tone([520.0], 0.08, 0.25)
	snd["home"] = _tone([660.0, 990.0], 0.35, 0.30)
	snd["lost"] = _tone([110.0, 82.0], 0.45, 0.45)
	snd["gutter"] = _tone([300.0, 200.0], 0.2, 0.15)
	snd["empty"] = _tone([180.0], 0.12, 0.25)
	snd["door"] = _tone([440.0, 660.0], 0.12, 0.15)
	snd["window"] = _tone([1200.0], 0.05, 0.06)
	snd["dawn"] = _tone([523.0, 659.0, 784.0], 0.9, 0.3)
	for k in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)


## A soft bell: each frequency in turn, decaying. The phase carries across pitch changes and
## every sound fades in and out, so nothing starts or stops with a click.
func _tone(freqs: Array, length: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / rate
		var f: float = freqs[mini(int(t / length * freqs.size()), freqs.size() - 1)]
		phase += TAU * f / rate
		var env := exp(-4.0 * t / length) * _fade(t, length, 0.008, 0.02)
		var s := sin(phase) * env * volume
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32000))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


## Ramps up over `attack` seconds from the start and down to zero over `release` seconds at the end.
static func _fade(t: float, length: float, attack: float, release: float) -> float:
	return clampf(t / attack, 0.0, 1.0) * clampf((length - t) / release, 0.0, 1.0)


func _play(name: String) -> void:
	if not snd.has(name):
		return
	for p in players:
		if not p.playing:
			p.stream = snd[name]
			p.play()
			return
