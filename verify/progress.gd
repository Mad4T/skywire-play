extends RefCounted
## Unlockables, achievements and daily challenges. Pure data plus small helpers.
const OUTFITS = [
	{"name":"SOLAR","style":0,"cost":0,"goal":0,"color":Color("ff512c")},
	{"name":"FROST","style":1,"cost":0,"goal":100,"color":Color("53efff")},
	{"name":"NOVA","style":2,"cost":0,"goal":300,"color":Color("ff65dc")},
	{"name":"VOLT","style":3,"cost":150,"goal":0,"color":Color("b6ff3a")},
	{"name":"PHANTOM","style":4,"cost":250,"goal":0,"color":Color("cfe3ff")},
	{"name":"AURUM","style":5,"cost":400,"goal":0,"color":Color("ffc83d")},
	{"name":"ECLIPSE","style":6,"cost":600,"goal":0,"color":Color("ff2448")},
]
const TRAILS = [
	{"name":"SIGNATURE","cost":0},
	{"name":"PRISM","cost":120},
	{"name":"LIGHTNING","cost":200},
	{"name":"PIXEL","cost":300},
	{"name":"COMET","cost":450},
]
## id, title, description
const AWARDS = [
	["first","FIRST STEPS","Finish your first run"],
	["golden","GOLDEN TOUCH","10 perfect jumps in one run"],
	["overdrive","OVERDRIVE","Chain 5 perfect jumps"],
	["clutch","CLUTCH KING","4 clutch jumps in one run"],
	["leaper","SKYLEAPER","Use 10 Skyleaps"],
	["warden","WARDEN BREAKER","Escape the Warden"],
	["district","DISTRICT HOPPER","Reach Chrome Heights"],
	["km","HIGH WIRE","Climb 1000 m"],
	["events","STORM CHASER","Survive all 6 city events"],
	["vex","RIVALRY","Outlast VEX"],
	["ghost","GHOST BUSTER","Beat a friend's ghost"],
	["hoard","HOARDER","Collect 1000 coins in total"],
	["daily","DAILY GRIND","Complete 5 daily challenges"],
	["shield","SHIELD WALL","Get saved by 10 shields"],
	["style","FRESH FIT","Buy something in the shop"],
	["streak","UNTOUCHABLE","25 perfect jumps in a row"],
]
const AWARD_COINS = 50
## id, text, stat, target, reward
const DAILY = [
	["m400","Climb 400 m in one run","meters",400,60],
	["m700","Climb 700 m in one run","meters",700,90],
	["perf12","Land 12 perfect jumps in a run","perfects",12,50],
	["coin40","Collect 40 coins in a run","coins",40,50],
	["od1","Trigger Overdrive","overdrives",1,60],
	["boss","Escape the Warden","escapes",1,100],
	["clutch3","Pull off 3 clutch jumps in a run","clutches",3,50],
	["leap2","Use 2 Skyleaps in a run","leaps",2,50],
	["event2","Survive 2 city events in a run","events",2,50],
	["vex","Outlast VEX","vex",1,60],
	["score3k","Score 3,000 points in a run","score",3000,60],
	["dailyrun","Play the Daily Run","daily",1,30],
]

static func day_key() -> String:
	var d = Time.get_date_dict_from_system(true)
	return "%04d%02d%02d" % [d.year, d.month, d.day]

static func day_label() -> String:
	var d = Time.get_date_dict_from_system(true)
	var months = ["JAN","FEB","MAR","APR","MAY","JUN","JUL","AUG","SEP","OCT","NOV","DEC"]
	return "%s %d" % [months[d.month - 1], d.day]

static func reset_label() -> String:
	var now = Time.get_unix_time_from_system()
	var left = 86400 - int(now) % 86400
	if left >= 3600:
		return "NEW IN %dH" % int(left / 3600)
	return "NEW IN %dM" % maxi(1, int(left / 60))

static func day_seed(key: String) -> int:
	return absi(hash("skywire-daily-" + key)) % 2147483647

static func todays(key: String) -> Array:
	var pool = range(DAILY.size())
	var rng = RandomNumberGenerator.new()
	rng.seed = day_seed(key)
	var picks = []
	while picks.size() < 3:
		var i = pool[rng.randi_range(0, pool.size() - 1)]
		if i in picks: continue
		if picks.size() > 0 and DAILY[i][2] in picks.map(func(p): return DAILY[p][2]): continue
		picks.append(i)
	return picks

static func award_index(id: String) -> int:
	for i in AWARDS.size():
		if AWARDS[i][0] == id: return i
	return -1

## Base36 delta encoding of alternating press/release ticks.
static func encode(rec: PackedInt32Array) -> String:
	var parts = PackedStringArray()
	var last = 0
	for v in rec:
		parts.append(String.num_int64(v - last, 36))
		last = v
	return ".".join(parts)

static func decode(s: String) -> PackedInt32Array:
	var out = PackedInt32Array()
	var total = 0
	if s == "": return out
	for part in s.split("."):
		var v = 0
		for ch in part.to_lower():
			var d = "0123456789abcdefghijklmnopqrstuvwxyz".find(ch)
			if d < 0: return PackedInt32Array()
			v = v * 36 + d
		total += v
		out.append(total)
	return out

static func clean_name(s: String) -> String:
	var out = ""
	for ch in s.strip_edges().to_upper():
		if ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-":
			out += ch
		if out.length() >= 12: break
	return out
