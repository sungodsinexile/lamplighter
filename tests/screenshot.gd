extends SceneTree
## Renders the title and a moment mid-night, with the balance bot playing (needs xvfb-run).

var g
var frames := 0
var bot_target = null
var Bot


func _initialize() -> void:
	g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	Bot = load("res://tests/balance_test.gd").new()


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 5:
		root.get_texture().get_image().save_png("/tmp/l1_title.png")
		g.state = "playing"
		g.night = 0
		g._reset_night()
	if frames > 5 and g.state == "playing":
		for k in 3:   # run the simulation faster than real time
			g._update(1.0 / 30.0, false)
			g._update_effects(1.0 / 30.0)
	if frames > 60 and not g.pending.is_empty() and not FileAccess.file_exists("/tmp/l4_spawn.png"):
		root.get_texture().get_image().save_png("/tmp/l4_spawn.png")
	if frames == 5 + 200:
		root.get_texture().get_image().save_png("/tmp/l2_night.png")
	if frames == 5 + 450:
		root.get_texture().get_image().save_png("/tmp/l3_late.png")
		return true
	return false
