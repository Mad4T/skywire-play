extends SceneTree
## Replays submitted runs through the real simulation.
## godot --headless --path verify -s verify.gd -- in.json out.json
## in:  [{"b": board, "s": seed, "g": encoded inputs}]
## out: [{"ok": bool, "score": int, "meters": int, "lane": int, "why": String}]
const Pilot = preload("res://pilot.gd")
const P = preload("res://progress.gd")
const MAX_TICKS = 120 * 60 * 45

func _initialize() -> void:
	var args = OS.get_cmdline_user_args()
	var jobs = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var out = []
	for job in jobs:
		out.append(_check(job))
	var f = FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit()

func _check(job) -> Dictionary:
	var seed_value = int(job.get("s", -1))
	var board = str(job.get("b", ""))
	var inputs = P.decode(str(job.get("g", "")))
	if inputs.is_empty() or inputs.size() > 40000:
		return {"ok": false, "why": "no inputs"}
	if board.begins_with("d") and seed_value != P.day_seed(board.substr(1)):
		return {"ok": false, "why": "wrong daily course"}
	if seed_value < 0:
		return {"ok": false, "why": "bad seed"}
	var g = Pilot.new(seed_value, inputs)
	while not g.finished() and g.run.ticks < MAX_TICKS:
		g.step()
	return {"ok": true, "score": g.run.score(), "meters": g.run.meters(), "lane": g.run.lane, "lost": g.run.lost}
