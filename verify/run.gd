extends RefCounted
## Deterministic Skywire simulation. Always advanced in fixed DT steps, so a list of
## press/release ticks replays a run exactly (ghosts, challenge links, rival AI).
## Heights are world units above the start; progress (x * direction) is positive on
## the second half of a wire, whichever way the runner is facing.
const DT = 1.0 / 120.0
const EDGE = 404.0
const STEP = 348.0
const SLOPE = 0.26
const SPEED = 404.0
const START = 312.0
const BASE = -START * SLOPE
const BUFFER = 0.105
const ZONE = 80.0
const CUT = 382.0
const CLUTCH = 56.0
const HOLD = 0.17
const LIMIT = 640
const BOSS_LEN = 9
const FIRST_BOSS = 15
const BOSS_EVERY = 32
const PATTERNS = [0,0,0,0,1,0,2,0,1,0,2,1,0,2,1,0,3,2,1,0,2,3,1,2]
const EVENTS = ["blackout","drones","collapse","gravity","storm","train"]
const TITLES = {"blackout":"BLACKOUT","drones":"DRONE SWARM","collapse":"COLLAPSE","gravity":"GRAVITY SHIFT","storm":"SUPERSTORM","train":"SKY TRAINS","boss":"THE WARDEN"}
const HINTS = {"blackout":"Only the neon survives","drones":"Watch the moving drones","collapse":"The wire crumbles behind you","gravity":"The city flips upside down","storm":"Wind pushes you around","train":"Jump between the trains","boss":"Keep climbing to escape"}
const DISTRICTS = ["NEON DOCKS","STORM SPIRE","CHROME HEIGHTS","VOID CROWN"]

signal event(name: String)

var seed_value := 0
var plan := PackedStringArray()
var block := PackedInt32Array()
var gusts := PackedInt32Array()
var x := START
var height := BASE
var lane := 0
var air := 0.0
var duration := 0.0
var origin := 0.0
var target := 0.0
var origin_x := 0.0
var target_x := 0.0
var leaping := false
var buffered := 0.0
var held := false
var held_time := 0.0
var base_speed := 1.0
var speed := 1.0
var charge := 0
var shield := false
var streak := 0
var chain := 0
var peak := 0
var perfects := 0
var clutches := 0
var leaps := 1
var leaps_used := 0
var coins := 0
var coin_progress := 0
var points := 0
var climbed := 0
var overdrive := 0.0
var overdrives := 0
var smashed := 0
var saves := 0
var lost := ""
var destroyed := {}
var taken := {}
var coin_cache := {}
var coaching := false
var shields_enabled := true
var assist := 0.0
var invulnerable := 0.0
var time := 0.0
var ticks := 0
var land_time := 0.0
var land_speed := 1.0
var crumble := -9999.0
var crumble_wait := 0.0
var boss_active := false
var boss_h := -9999.0
var district := 0
var escapes := 0
var cleared := {}
var current := ""
var last_points := 0

func setup(s: int) -> void:
	seed_value = s
	plan.resize(LIMIT)
	block.resize(LIMIT)
	gusts.resize(LIMIT)
	for i in LIMIT:
		plan[i] = ""
		block[i] = -1
		gusts[i] = 0
	var rng = RandomNumberGenerator.new()
	rng.seed = s * 7919 + 104729
	var bag: Array = []
	var i := 5
	var boss_at := FIRST_BOSS
	var first := true
	while i < LIMIT:
		if boss_at - i < 9:
			for k in range(boss_at, mini(boss_at + BOSS_LEN, LIMIT)):
				plan[k] = "boss"
				block[k] = boss_at
			i = boss_at + BOSS_LEN + 3
			boss_at += BOSS_EVERY
			continue
		if bag.is_empty():
			bag = EVENTS.duplicate()
			for k in range(bag.size() - 1, 0, -1):
				var j = rng.randi_range(0, k)
				var swap = bag[k]
				bag[k] = bag[j]
				bag[j] = swap
			if first:
				# The very first surprise is a visual one, so new players learn safely.
				var gentle = "blackout" if rng.randf() < 0.5 else "gravity"
				bag.erase(gentle)
				bag.push_back(gentle)
				first = false
		var e: String = bag.pop_back()
		var length := 6 + rng.randi_range(0, 1)
		var wind := 1 if rng.randf() < 0.5 else -1
		for k in range(i, mini(i + length, LIMIT)):
			plan[k] = e
			block[k] = i
			gusts[k] = wind
		i += length + 2 + rng.randi_range(0, 1)

func kind(i: int) -> String:
	return plan[i] if i >= 0 and i < LIMIT else ""

func noise(i: int, salt: int) -> float:
	return float(posmod(hash(Vector3i(seed_value, i, salt)), 10007)) / 10007.0

func direction(i: int) -> int:
	return -1 if i % 2 == 0 else 1

func altitude(i: int, at: float) -> float:
	return STEP * i + direction(i) * at * SLOPE

func progress() -> float:
	return x * direction(lane)

func _base_hazard(i: int) -> int:
	if i < 0:
		return 0
	if i < PATTERNS.size():
		return PATTERNS[i]
	var v = posmod(hash(Vector2i(seed_value, i)), 10)
	return 0 if v == 0 else (1 if v < 4 else (2 if v < 7 else 3))

func mine(i: int) -> bool:
	return kind(i) == "boss" and (i - block[i]) % 3 == 2

func laser(i: int) -> bool:
	return kind(i) == "boss" and (i - block[i]) % 3 == 1

func bot(i: int) -> bool:
	if mine(i):
		return true
	if kind(i) in ["collapse", "drones", "boss"]:
		return false
	return _base_hazard(i) in [1, 3]

func drone(i: int) -> bool:
	if kind(i) in ["train", "drones", "boss"]:
		return false
	return _base_hazard(i) >= 2

func swarm(i: int) -> bool:
	return kind(i) == "drones"

func train(i: int) -> bool:
	return kind(i) == "train" and (i - block[i]) % 2 == 0

func wind(i: int) -> float:
	if kind(i) != "storm":
		return 1.0
	return 1.0 + 0.3 * gusts[i] * direction(i)

func obstacle(i: int) -> float:
	return 302.0 + (i * 37 % 54) - minf(36.0, maxf(0.0, i - 12))

func zone(i: int) -> float:
	return obstacle(i) - 149.0 if bot(i) else 248.0

func zone_width() -> float:
	return ZONE * (1.6 if overdrive > 0 else 1.0)

func on_gold() -> bool:
	return air <= 0 and absf(progress() - zone(lane)) <= zone_width()

func swarm_pos(i: int, k: int) -> Vector2:
	var sx = sin(time * (1.25 + 0.3 * k) + i * 1.7 + k * PI) * 250.0
	return Vector2(sx, STEP * i + STEP * 0.5 + 18.0 + (k * 2 - 1) * 46.0)

func train_window(i: int) -> Vector2:
	# A sky train passes through the gap above wire i shortly after landing on it.
	var arrive = land_time + (0.34 + 0.3 * noise(i, 11)) / land_speed
	return Vector2(arrive, arrive + 0.5 / land_speed)

func train_active(i: int) -> bool:
	var w = train_window(i)
	return lane == i and time >= w.x and time <= w.y

func laser_phase(i: int) -> float:
	return fposmod(time + i * 0.61, 1.7)

func laser_on(i: int) -> bool:
	return laser_phase(i) >= 1.1

func coin_spots(i: int) -> Array:
	if coin_cache.has(i):
		return coin_cache[i]
	var spots: Array = []
	if i >= 1 and kind(i) != "boss":
		var v = noise(i, 7)
		var d = direction(i)
		if v >= 0.42 and v < 0.78:
			var s = -230.0 + floor(noise(i, 8) * 5.0) * 52.0
			for j in 5:
				var px = d * (s + j * 42.0)
				spots.append(Vector2(px, altitude(i, px) + 44.0))
		elif v >= 0.78:
			var cx = d * (zone(i) + (noise(i, 9) - 0.5) * 120.0)
			var low = altitude(i, cx)
			var high = altitude(i + 1, cx)
			for j in 3:
				spots.append(Vector2(cx, lerpf(low, high, 0.3 + j * 0.21)))
	coin_cache[i] = spots
	return spots

func meters() -> int:
	return int((height - BASE) * 0.1)

func score() -> int:
	return points

func mult() -> int:
	return 10 if overdrive > 0 else clampi(streak, 1, 5)

func press() -> void:
	held = true
	held_time = 0.0
	jump()

func release() -> void:
	held = false

func jump() -> void:
	if lost != "":
		return
	if air > 0:
		if duration - air <= BUFFER:
			buffered = BUFFER
		return
	_launch(false)

func _launch(rescue: bool) -> void:
	buffered = 0.0
	var prog = progress()
	if on_gold() and not rescue:
		streak += 1
		chain += 1
		peak = maxi(peak, streak)
		perfects += 1
		var gained = false
		if not shield and shields_enabled:
			charge += 1
			if charge == 3:
				gained = true
				shield = true
				charge = 0
		if overdrive > 0:
			overdrive = minf(overdrive + 1.0, 9.0)
		elif chain >= 5:
			chain = 0
			overdrive = 6.5
			overdrives += 1
			event.emit("overdrive")
		points += 10 * mult()
		if boss_active:
			boss_h -= 46.0
		event.emit("shield" if gained else "perfect")
	else:
		streak = 0
		chain = 0
		if not rescue:
			event.emit("jump")
	if not rescue:
		var danger = CUT - prog
		if bot(lane) and not destroyed.has("b%d" % lane) and obstacle(lane) > prog:
			danger = minf(danger, obstacle(lane) - 43.0 - prog)
		if danger <= CLUTCH:
			clutches += 1
			points += 25 * mult()
			event.emit("clutch")
	origin = height
	target = altitude(lane + 1, x)
	origin_x = x
	target_x = x
	leaping = false
	duration = clampf((target - origin) / 720.0, 0.27, 0.69) / sqrt(base_speed)
	air = 0.00001

func _start_leap() -> void:
	leaping = true
	leaps -= 1
	leaps_used += 1
	var d = direction(lane)
	var landing = clampf(-progress(), -300.0, 100.0)
	origin = height
	origin_x = x
	target_x = d * landing
	target = altitude(lane + 2, target_x)
	duration = 0.8 / sqrt(base_speed)
	air = 0.00001
	points += 30 * mult()
	event.emit("leap")

## Something solid that Overdrive and Skyleaps can smash through.
func _threat(reason: String, key: String) -> void:
	if invulnerable > 0 or destroyed.has(key):
		return
	if overdrive > 0 or leaping:
		destroyed[key] = true
		smashed += 1
		points += 20 * mult()
		event.emit("smash")
		return
	_hit(reason, key)

func _hit(reason: String, key: String = "") -> void:
	if invulnerable > 0:
		return
	if shield:
		shield = false
		charge = 0
		invulnerable = 0.35
		saves += 1
		if key != "":
			destroyed[key] = true
		if air == 0:
			_launch(true)
		event.emit("save")
	else:
		lost = reason
		event.emit("lost")

func _collect() -> void:
	var lanes = [lane, lane + 1] if leaping else [lane]
	for i in lanes:
		var spots = coin_spots(i)
		for j in spots.size():
			var key = i * 8 + j
			if taken.has(key):
				continue
			var c: Vector2 = spots[j]
			var dy = c.y - height
			if absf(c.x - x) < 46.0 and dy > -34.0 and dy < 124.0:
				taken[key] = true
				coins += 1
				coin_progress += 1
				points += 5
				event.emit("coin")
				if coin_progress >= 15:
					coin_progress = 0
					if leaps < 3:
						leaps += 1
						event.emit("leapcharge")

func _land(next: int) -> void:
	var previous = kind(lane)
	height = target
	x = target_x
	air = 0.0
	leaping = false
	lane = next
	land_time = time
	land_speed = base_speed
	var now = kind(lane)
	if now == "collapse":
		# The wire starts crumbling just behind the landing point and chases the runner.
		crumble = maxf(-EDGE - 30.0, progress() - 155.0)
		crumble_wait = 0.2
	var m = meters()
	points += maxi(0, m - climbed) * mult()
	climbed = maxi(climbed, m)
	if boss_active:
		boss_h = maxf(boss_h, height - STEP * 2.2)
	event.emit("land")
	if now != previous:
		if previous == "boss":
			boss_active = false
			district += 1
			escapes += 1
			points += 500
			leaps = mini(3, leaps + 1)
			event.emit("escape")
		elif previous != "":
			cleared[previous] = true
			points += 100
			event.emit("cleared")
		current = now
		if now == "boss":
			boss_active = true
			boss_h = height - STEP * 1.35
			event.emit("boss")
		elif now != "":
			event.emit("event")
	if buffered > 0:
		_launch(false)

func tick() -> void:
	if lost != "":
		return
	var dt = DT
	time += dt
	ticks += 1
	invulnerable = maxf(0.0, invulnerable - dt)
	if held:
		held_time += dt
	if overdrive > 0:
		overdrive -= dt
		if overdrive <= 0:
			overdrive = 0.0
			chain = 0
			event.emit("overdrive_end")
	base_speed = minf(1.85, 1.0 + lane * 0.016) * (1.22 if overdrive > 0 else 1.0)
	if boss_active:
		boss_h += (226.0 + 14.0 * district) * dt
		if height - boss_h < 30.0:
			if overdrive > 0:
				boss_h = height - STEP * 0.9
				event.emit("stagger")
			elif shield:
				boss_h = height - STEP * 1.2
				_hit("Caught by the Warden")
			else:
				_hit("Caught by the Warden")
				if lost != "":
					return
	if air > 0:
		_fly(dt)
		return
	var dir = direction(lane)
	speed = base_speed * wind(lane)
	x += dir * SPEED * speed * dt
	height = altitude(lane, x)
	_collect()
	var prog = x * dir
	if kind(lane) == "collapse":
		if crumble_wait > 0:
			crumble_wait -= dt
		else:
			crumble += SPEED * base_speed * 1.7 * dt
		if prog < crumble + 8.0:
			_hit("The wire collapsed")
			crumble = prog - 120.0
			return
	if prog >= CUT:
		_hit("Reached the end of the wire")
	elif bot(lane) and absf(prog - obstacle(lane)) < 43.0:
		_threat("Hit a Warden mine" if mine(lane) else "Rail bot collision", "b%d" % lane)

func _fly(dt: float) -> void:
	air += dt
	var t = minf(1.0, air / duration)
	if leaping:
		x = lerpf(origin_x, target_x, smoothstep(0.0, 1.0, t))
		height = lerpf(origin, target, 1.0 - pow(1.0 - t, 1.6)) + sin(PI * t) * 80.0
		_collect()
		if t >= 1.0:
			_land(lane + 2)
		return
	height = lerpf(origin, target, 1.0 - pow(1.0 - t, 1.6))
	if held and held_time >= HOLD and leaps > 0 and t < 0.85:
		_start_leap()
		return
	_collect()
	if drone(lane) and absf(x) < 52 and absf(height - STEP * (lane + 0.5)) < 56:
		_threat("Drone collision", "d%d" % lane)
		if lost != "":
			return
	if swarm(lane):
		for k in 2:
			var p = swarm_pos(lane, k)
			if absf(x - p.x) < 50 and absf(height + 45.0 - p.y) < 55:
				_threat("Drone swarm collision", "s%d_%d" % [lane, k])
				if lost != "":
					return
	if t > 0.18 and t < 0.86:
		if train(lane) and train_active(lane):
			_threat("Hit by a sky train", "t%d" % lane)
			if lost != "":
				return
		if laser(lane) and laser_on(lane):
			_threat("Burned by the Warden's laser", "l%d" % lane)
			if lost != "":
				return
	if t >= 1.0:
		_land(lane + 1)
