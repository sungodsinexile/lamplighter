extends SceneTree
## Measures clicks: the worst click between neighboring samples in every generated sound.
## A smooth sound has small jumps; a pop is a big one. Also reports the loop seam.
##   godot --headless --path . -s tests/audio_test.gd

func _jump(data: PackedByteArray) -> Array:
	# worst "click": the largest sudden change in slope (second difference), which a smooth
	# tone keeps small and a discontinuity makes large
	var n := data.size() / 2
	var worst := 0
	var peak := 1
	for i in range(2, n):
		var a := data.decode_s16(i * 2)
		var b := data.decode_s16((i - 1) * 2)
		var c := data.decode_s16((i - 2) * 2)
		worst = maxi(worst, absi(a - 2 * b + c))
		peak = maxi(peak, absi(a))
	var seam := absi(data.decode_s16(0) - data.decode_s16((n - 1) * 2))
	var tail := absi(data.decode_s16((n - 1) * 2))
	return [worst, peak, seam, tail]


func _initialize() -> void:
	var g = load("res://scripts/game.gd").new()
	root.add_child(g)
	g._make_sounds()
	g._make_music()
	for k in g.snd:
		var r := _jump(g.snd[k].data)
		print("sfx %-8s worst click %5d of peak %5d, ends at %5d" % [k, r[0], r[1], r[3]])
	for name in ["music_calm", "music_tense"]:
		var r := _jump(g.get(name).stream.data)
		print("%-11s worst click %5d of peak %5d, loop seam %5d" % [name, r[0], r[1], r[2]])
	g.free()
	quit(0)
