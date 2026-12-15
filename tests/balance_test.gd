extends SceneTree
## Plays every night at fixed timesteps with no player and with a simple greedy bot.
##   godot --headless --path . -s tests/balance_test.gd

const DT := 1.0 / 30.0


func g_nights() -> int:
	return load("res://scripts/game.gd").NIGHTS.size()


func _initialize() -> void:
	var seeds := [7, 21, 42]
	for mode in ["idle", "bot"]:
		var line := ""
		for n in g_nights():
			var s_tot := 0
			var l_tot := 0
			for sd in seeds:
				var g = load("res://scripts/game.gd").new()
				g.rng.seed = sd + n
				g.night = n
				g._reset_night()
				g.state = "playing"
				var target = null
				while g.state == "playing":
					if mode == "bot":
						target = _bot(g, target)
					g._update(DT, false)
					g._update_effects(DT)
				s_tot += g.saved
				l_tot += g.lost
				g.free()
			line += "  n%d %4.1f/%4.1f" % [n + 1, s_tot / 3.0, l_tot / 3.0]
		print("%-5s home/lost averaged over 3 seeds:%s" % [mode, line])
	quit(0)


## Greedy bot: refill when empty, else light the unlit lamp closest to the most threatened villager.
func _bot(g, target):
	var pc: Vector2i = g._cell(g.player)
	var oil_cells: Array = []
	for y in g.H:
		for x in g.W:
			if g.grid[y][x] == "O":
				oil_cells.append(Vector2i(x, y))
	if g.oil == 0:
		if target == null or not target in oil_cells:
			target = oil_cells[0]
			for o in oil_cells:
				if abs(o.x - pc.x) + abs(o.y - pc.y) < abs(target.x - pc.x) + abs(target.y - pc.y):
					target = o
	elif target == null or target in oil_cells:
		var best_d := 1e9
		for v in g.villagers:
			if v["state"] != "walking":
				continue
			for l in g.lamps:
				if l["burn"] > 5.0:
					continue
				var d: float = v["pos"].distance_to(g._center(l["cell"]))
				if d < best_d:
					best_d = d
					target = l["cell"]
	if target == null:
		return null
	if pc == target:
		if not target in oil_cells:
			g._try_light()
		return null
	var path: Array = g._path(pc, target) if g.grid[target.y][target.x] != "E" else []
	if path.size() < 2:
		return null
	var next: Vector2 = g._center(path[1])
	g.player = g.player.move_toward(next, g.PLAYER_SPEED * DT)
	return target
