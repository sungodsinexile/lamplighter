extends SceneTree
## Every street on every night must be reachable from home.
func _initialize() -> void:
	var g = load("res://scripts/game.gd").new()
	for n in g.NIGHTS.size():
		g._make_map(g.NIGHTS[n]["map"])
		var seen := {g.HOME: true}
		var q := [g.HOME]
		while not q.is_empty():
			var c: Vector2i = q.pop_front()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nb: Vector2i = c + d
				if g._walkable(nb) and not seen.has(nb):
					seen[nb] = true
					q.append(nb)
		var missing := 0
		var oil_ok := true
		for y in g.H:
			for x in g.W:
				if g._walkable(Vector2i(x, y)) and not seen.has(Vector2i(x, y)):
					missing += 1
				if g.grid[y][x] == "O" and not seen.has(Vector2i(x, y)):
					oil_ok = false
		print("%-18s lamps %2d  gates %d  unreachable streets %d  oil reachable %s" % [g.NIGHTS[n]["name"], g.lamps.size(), g.gates.size(), missing, oil_ok])
	g.free()
	quit(0)
