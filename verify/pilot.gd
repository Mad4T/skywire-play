extends RefCounted
## Drives a Run without a player: VEX the rival (scripted AI) or a recorded ghost.
const Run = preload("res://run.gd")
var run
var tag := "VEX"
var ghost := false
var inputs := PackedInt32Array()
var cursor := 0
var rng := RandomNumberGenerator.new()
var planned := -1
var aim := 0.0
var release_at := -1

func _init(seed_value: int, recorded = null, coaching := false) -> void:
	run = Run.new()
	run.setup(seed_value)
	run.coaching = coaching
	rng.seed = seed_value * 31 + 5
	if recorded != null:
		ghost = true
		inputs = recorded
	else:
		run.shields_enabled = false

func step() -> void:
	if run.lost != "":
		return
	if ghost:
		while cursor < inputs.size() and inputs[cursor] <= run.ticks:
			if cursor % 2 == 0:
				run.press()
			else:
				run.release()
			cursor += 1
	else:
		_think()
	run.tick()

func finished() -> bool:
	return run.lost != "" or (ghost and cursor >= inputs.size() and run.air <= 0 and run.ticks > (inputs[-1] if inputs.size() else 0) + 600)

func _think() -> void:
	var r = run
	if release_at >= 0 and r.ticks >= release_at:
		r.release()
		release_at = -1
	if r.air > 0:
		return
	if planned != r.lane:
		planned = r.lane
		var miss = 0.025 + r.lane * 0.0016
		var goal = r.zone(r.lane) + rng.randfn(0.0, 34.0)
		var limit = r.CUT - 22.0
		if r.bot(r.lane):
			limit = minf(limit, r.obstacle(r.lane) - 58.0)
		if r.kind(r.lane) == "collapse":
			limit = minf(limit, 190.0)
		aim = minf(goal, limit)
		if rng.randf() < miss:
			aim = r.CUT + 40.0
	var prog = r.progress()
	if prog < aim:
		return
	var late = prog > aim + 70.0
	# Wait out sky trains and lasers unless the end of the wire is too close.
	if not late and r.train(r.lane):
		var w = r.train_window(r.lane)
		if r.time > w.x - 0.42 and r.time < w.y:
			return
	if not late and r.laser(r.lane) and (r.laser_on(r.lane) or r.laser_phase(r.lane) > 0.75):
		return
	r.press()
	release_at = r.ticks + (30 if r.leaps > 1 and rng.randf() < 0.12 else 9)
