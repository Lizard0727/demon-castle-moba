class_name Announcer
extends Node
## Chinese announcer + hero voice. Listens to Arena.game_event, picks a line from assets/data/announcer.json
## (priority, cooldown, queue rules) and plays it on a dedicated voice channel. Emits `banner` for the big
## on-screen text and `feed` for the kill-feed text. Pure presentation: never changes gameplay state.

signal banner(text, sub, color, priority)
signal feed(text, color)

var arena = null
var audio = null
var _cfg = {}
var _voice = {}         # cue name -> cue dict (audio_cues.json "voice")
var _player = null      # AudioStreamPlayer for the announcer channel
var _cur = {}           # currently playing: {prio, start, len}
var _queue = []
var _cooldowns = {}
var _atk_last = {}
var _atk_variant = {}
var _streams = {}


func setup(p_arena, p_audio):
	arena = p_arena
	audio = p_audio
	_cfg = GameData.load_json("res://assets/data/announcer.json")
	var cues = GameData.load_json(GameData.AUDIO_PATH)
	_voice = cues.get("voice", {})
	_player = AudioStreamPlayer.new()
	add_child(_player)
	arena.game_event.connect(_on_event)


func _process(_delta):
	if not _cur.is_empty() and not _player.playing:
		_cur = {}
		if audio != null:
			audio.set_duck(0.0)
	_expire_queue()
	if _cur.is_empty() and not _queue.is_empty():
		_play_next()


# --------------------------------------------------------------- playback

func _now():
	return Time.get_ticks_msec() / 1000.0


func _expire_queue():
	var ttl = _cfg["priority_rules"]["queue_ttl"]
	var keep = []
	for q in _queue:
		if q["prio"] >= 5 or _now() - q["time"] <= ttl:
			keep.append(q)
	_queue = keep


func _stream_for(cue_name):
	if not _voice.has(cue_name):
		return null
	var file = _voice[cue_name]["files"][0]
	if not _streams.has(file):
		_streams[file] = load("res://assets/audio/" + file + ".ogg")
	return _streams[file]


## Plays an announcer line honoring priority/queue rules.
func say(cue_name, prio, interrupt_all = false):
	if not Settings.get_value("announcer"):
		return
	var st = _stream_for(cue_name)
	if st == null:
		return
	var rules = _cfg["priority_rules"]
	var entry = {"cue": cue_name, "prio": prio, "time": _now(), "len": st.get_length()}
	if _cur.is_empty() or interrupt_all:
		_start(entry)
		return
	var played = _now() - _cur["start"]
	if prio > _cur["prio"] and played > rules["interrupt_min_play"]:
		_start(entry)
		return
	_queue.append(entry)
	_queue.sort_custom(func(a, b): return a["prio"] > b["prio"])
	while _queue.size() > int(rules["queue_max"]):
		var dropped = false
		for i in range(_queue.size() - 1, -1, -1):
			if _queue[i]["prio"] < 5:
				_queue.remove_at(i)
				dropped = true
				break
		if not dropped:
			break


func _start(entry):
	_player.stream = _stream_for(entry["cue"])
	var cue = _voice[entry["cue"]]
	_player.volume_db = cue.get("volume_db", 0.0) + linear_to_db(maxf(Settings.gain("voice"), 0.0001))
	_player.play()
	_cur = {"prio": entry["prio"], "start": _now(), "len": entry["len"]}
	if audio != null and entry["prio"] >= int(_cfg["priority_rules"]["duck"]["min_priority"]):
		audio.set_duck(float(_cfg["priority_rules"]["duck"]["music_db"]))


func _play_next():
	var e = _queue.pop_front()
	_start(e)


# ------------------------------------------------------------- event hooks

func _line(key):
	return _cfg["events"].get(key, null)


func _announce(ev, vars = {}, cue_override = "", no_banner = false):
	if ev == null:
		return
	var key = ev.get("_key", "")
	var cd = float(ev.get("cooldown", 0.0))
	var id = ev["cue"]
	if cd > 0.0 and _now() - _cooldowns.get(id, -100.0) < cd:
		return
	_cooldowns[id] = _now()
	say(ev["cue"], int(ev.get("priority", 2)), ev.get("interrupt_all", false))
	if ev.get("banner", false) and not no_banner:
		var sub = ev.get("sub", "")
		for k in vars.keys():
			sub = sub.replace("{" + k + "}", str(vars[k]))
		banner.emit(ev["text"], sub, Color.html(ev.get("color", "#ffffff")), int(ev.get("priority", 2)))


func _slot_name(slot):
	if slot >= 0 and arena.hero_by_slot.has(slot):
		var h = arena.hero_by_slot[slot]
		return h.display_name if h.display_name != "" else h.unit_name
	return "怪物"


func _team_word(team):
	return "我方" if team == arena.player_team else "敌方"


func _col(team):
	var c = _cfg["kill_feed"]["colors"]
	return Color.html(c["ally"] if team == arena.player_team else c["enemy"])


func _on_event(type, d):
	match type:
		"match_start":
			_announce(_line("match_start"))
		"minions_spawn":
			if d.get("wave", 0) <= 1:
				_announce(_line("minions_spawn"))
		"kill":
			_on_kill(d)
		"tower_destroyed":
			var ally = d["team"] == arena.player_team
			_announce(_line("tower_ally_destroyed" if ally else "tower_enemy_destroyed"))
			var tier = ["防御塔", "外塔", "内塔", "水晶卫塔"][clampi(d["tier"], 0, 3)]
			feed.emit("%s %s被摧毁" % [_team_word(d["team"]), place_name(arena, d["lane"], tier)], _col(1 - d["team"]))
		"inhibitor_destroyed":
			var ally2 = d["team"] == arena.player_team
			_announce(_line("inhibitor_ally_destroyed" if ally2 else "inhibitor_enemy_destroyed"))
			feed.emit("%s %s被破坏" % [_team_word(d["team"]), place_name(arena, d["lane"], "祭坛")], _col(1 - d["team"]))
		"dragon_spawn_soon":
			_announce(_line("beast_spawn_soon"))
		"dragon_spawned":
			_announce(_line("beast_spawned"))
		"dragon_slain":
			_announce(_line("beast_slain_ally" if d["team"] == arena.player_team else "beast_slain_enemy"))
			feed.emit("%s击杀了深渊巨兽" % _team_word(d["team"]), _col(d["team"]))
		"boss_spawn_soon":
			banner.emit("魔王即将苏醒", "", Color(0.85, 0.3, 0.9), 2)
		"boss_spawned":
			_announce(_line("boss_spawned"))
		"boss_slain":
			_announce(_line("boss_slain_ally" if d["team"] == arena.player_team else "boss_slain_enemy"))
			feed.emit("%s击杀了魔王" % _team_word(d["team"]), _col(d["team"]))
		"nexus_destroyed":
			_announce(_line("victory" if d["team"] != arena.player_team else "defeat"))
		"nexus_attacked":
			if d["team"] == arena.player_team:
				_announce(_line("throne_attack"))
		"player_revived":
			_announce(_line("player_revived"))
		"hero_revived":
			if d["team"] != arena.player_team:
				_announce(_line("enemy_revived"))
		"dark_tide_soon":
			banner.emit("黑潮将至", "%d 秒后，黑暗处的理智将加速流失" % d["secs"], Color(0.6, 0.4, 0.9), 2)
		"dark_tide_start":
			banner.emit("黑潮来袭", "靠近灯火与防御塔以保持理智", Color(0.7, 0.35, 0.9), 3)
		"dark_tide_end":
			banner.emit("黑潮退去", "", Color(0.7, 0.8, 0.9), 1)


## "祭坛路 · 外塔": lane name and building with a separator, so the two never read as one word ("祭坛路祭坛").
## Without a lane (crystal towers, older events) only the building is named.
static func place_name(a, lane, building: String) -> String:
	var li = int(lane)
	if a == null or a.geo == null or li < 0 or li >= a.geo.lane_names.size():
		return building
	return "%s · %s" % [str(a.geo.lane_names[li]), building]


func _on_kill(d):
	var kr = d["killer_slot"]
	var vic = d["victim_slot"]
	var killer_team = d["killer_team"]
	var vars = {"killer": _slot_name(kr), "victim": _slot_name(vic), "streak": d["streak"]}
	var ps = arena.player.slot if arena.player != null else -99
	var fcfg = _cfg["kill_feed"]
	# kill feed text
	var text = ""
	var assists = []
	for a in d["assists"]:
		assists.append(_slot_name(a))
	if d["first_blood"]:
		text = fcfg["first_blood"]
	elif d["shutdown"]:
		text = fcfg["shutdown"]
	elif not assists.is_empty():
		text = fcfg["kill_assist"]
	else:
		text = fcfg["kill"]
	if kr < 0:
		# no hero gets the kill (tower, minion, camp, 魔王之影 ...): name it like the kill banner does (docs/terms.md)
		var kn = str(d.get("killer_name", ""))
		text = ("%s 击杀了 %s" % [kn, vars["victim"]]) if kn != "" else ("%s 阵亡" % vars["victim"])
	text = text.replace("{killer}", vars["killer"]).replace("{victim}", vars["victim"]).replace("{streak}", str(d["streak"]))
	text = text.replace("{assists}", "、".join(assists))
	feed.emit(text, _col(killer_team) if killer_team >= 0 else Color(0.8, 0.8, 0.8))
	if d["multikill"] >= 2:
		feed.emit(fcfg["multikill"][str(mini(d["multikill"], 5))].replace("{killer}", vars["killer"]), Color(1.0, 0.8, 0.4))
	# pick one announced line
	var picked = null
	for key in _cfg["priority_rules"]["kill_pick"]:
		var ev = null
		if key == "kill_ace":
			ev = _line("kill_ace") if d["ace"] else null
		elif key.begins_with("multikill."):
			var n = int(key.split(".")[1])
			if d["multikill"] == n:
				ev = _cfg["multikill"].get(str(n), null)
		elif key == "kill_shutdown":
			ev = _line("kill_shutdown") if d["shutdown"] else null
		elif key == "kill_first_blood":
			ev = _line("kill_first_blood") if d["first_blood"] else null
		elif key.begins_with("streak."):
			var n2 = int(key.split(".")[1])
			if d["streak"] == n2 or (n2 == 7 and d["streak"] > 7):
				ev = _cfg["streak"].get(str(n2), null)
		elif key == "kill_you_slain":
			ev = _line(key) if vic == ps else null
		elif key == "kill_you_slew":
			ev = _line(key) if kr == ps else null
		elif key == "kill_ally_slain":
			ev = _line(key) if d["victim_team"] == arena.player_team else null
		elif key == "kill_enemy_slain":
			ev = _line(key) if d["victim_team"] != arena.player_team else null
		if ev != null:
			picked = ev
			break
	if picked != null:
		# the KillBanner shows kills / deaths / tags itself; keep only the voice line here
		_announce(picked, vars, "", bool(Settings.get_value("kill_banner")))


# -------------------------------------------------------------- hero voice

## Hero grunts/cries. kind: pick, attack, death, ult. Positional via AudioFx.
func hero_voice(unit, kind):
	if audio == null or not Settings.get_value("announcer") and false:
		return
	var hv = _cfg["hero_voice"].get(unit.hero_data.get("id", ""), null)
	if hv == null or not hv.has(kind):
		return
	var list = hv[kind]
	if list.is_empty():
		return
	var rules = _cfg["hero_voice_rules"]
	var cue = list[randi() % list.size()]
	if kind == "attack":
		var near_player = arena.player != null and unit.distance_to(arena.player) < 25.0
		var last = _atk_last.get(unit.slot, -10.0)
		if not near_player or randf() > rules["attack"]["chance"] or _now() - last < rules["attack"]["cooldown"]:
			return
		_atk_last[unit.slot] = _now()
		if list.size() > 1 and cue == _atk_variant.get(unit.slot, ""):
			cue = list[(list.find(cue) + 1) % list.size()]
		_atk_variant[unit.slot] = cue
	audio.play(cue, unit.global_position)
