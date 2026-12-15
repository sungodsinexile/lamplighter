extends SceneTree
## Plays every night at fixed timesteps with no player and with a simple greedy bot.
##   godot --headless --path . -s tests/balance_test.gd

const DT := 1.0 / 30.0


func _initialize() -> void:
	for mode in ["idle", "bot"]:
		var tot_s := 0
		var tot_l := 0
		var line := ""
		for n in 3:
			var g = load("res://scripts/game.gd").new()
			g.rng.seed = 7 + n
			g.night = n
			g._reset_night()
			g.state = "playing"
			var target = null
			while g.state == "playing":
				if mode == "bot":
					target = _bot(g, target)
				g._update(DT, false)
				g._update_effects(DT)
			line += "  night %d: home %2d lost %2d" % [n + 1, g.saved, g.lost]
			tot_s += g.saved
			tot_l += g.lost
			g.free()
		print("%-5s%s   | total home %d, lost %d" % [mode, line, tot_s, tot_l])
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
