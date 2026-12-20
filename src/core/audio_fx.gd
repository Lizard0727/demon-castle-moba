class_name AudioFx
extends Node
## Sound effects and adaptive music. Cue names, files and levels come from assets/data/audio_cues.json.
## Usage: audio.play("hit", world_position); audio.update_music(delta, in_combat, heart_level)
## Positional sounds are attenuated by distance to `listener` (a Node3D), not panned.

const AUDIO_DIR = "res://assets/audio/"

var listener = null          # Node3D whose position is the hearing point (optional)
var _cues = {}
var _music_cfg = {}
var _streams = {}
var _pool = []
var _last_play = {}
var _last_take = {}
var _layers = {}           # name -> {p, level, target, db, in, out}
var _state = ""            # music state: lobby | prep | battle | result | off
var _boss_alert = false
var _in_combat = false
var _heart_level = 0.0
var _alert_k = 1.0         # 1 = match music audible, 0 = boss track only
var _battle_level = 0.0
var _voice_names = {}
var net_tap: Callable = Callable()   # set by NetHost on the host's AudioFx
var _duck = 0.0            # dB offset applied to music (announcer ducking)


func _ready():
	var data = GameData.load_json(GameData.AUDIO_PATH)
	_cues = data["sfx"].duplicate()
	_voice_names = {}
	if data.has("voice"):
		for k in data["voice"].keys():
			_cues[k] = data["voice"][k]
			_voice_names[k] = true
	_music_cfg = data["music"]
	_make_sfx_bus()
	for i in range(int(_music_cfg["sfx_pool"])):
		var p = AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)


## An SFX bus with a short room reverb, a compressor that glues layered hits together and a limiter so stacks never clip.
func _make_sfx_bus():
	if AudioServer.get_bus_index("SFX") != -1:
		return
	AudioServer.add_bus()
	var i = AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, "SFX")
	AudioServer.set_bus_send(i, "Master")
	var rv = AudioEffectReverb.new()
	rv.room_size = 0.45
	rv.damping = 0.6
	rv.wet = 0.12
	rv.dry = 1.0
	rv.predelay_msec = 25.0
	AudioServer.add_bus_effect(i, rv)
	var cp = AudioEffectCompressor.new()
	cp.threshold = -16.0
	cp.ratio = 4.0
	cp.attack_us = 2000.0
	cp.release_ms = 120.0
	cp.gain = 3.0
	AudioServer.add_bus_effect(i, cp)
	var lm = AudioEffectHardLimiter.new()
	lm.ceiling_db = -1.0
	AudioServer.add_bus_effect(i, lm)


func _stream(file):
	if not _streams.has(file):
		_streams[file] = load(AUDIO_DIR + file + ".ogg")
	return _streams[file]


var fog_check: Callable = Callable()
const FOG_EXEMPT = ["tower_fall", "tower_hit", "boss_roar", "horn", "victory", "defeat"]


## Plays cue `cue_name`. `pos` (Vector3) enables distance attenuation; omit for UI sounds.
## `mirror` false: this machine only (layers, and sounds that online clients already make themselves, e.g. Juice impacts).
func play(cue_name, pos = null, mirror = true):
	if not _cues.has(cue_name):
		return
	var cue = _cues[cue_name]
	if mirror and net_tap.is_valid() and not _voice_names.has(cue_name):   # host: mirror positional sfx to online clients
		net_tap.call("sfx", cue_name, pos)
	if pos != null and fog_check.is_valid() and not FOG_EXEMPT.has(cue_name) and fog_check.call(pos):
		return   # happens outside friendly vision: silent
	var now = Time.get_ticks_msec() / 1000.0
	if now - _last_play.get(cue_name, -10.0) < cue["cooldown"]:
		return
	var vol = cue["volume_db"]
	vol += linear_to_db(maxf(Settings.gain("voice" if _voice_names.has(cue_name) else "sfx"), 0.0001))
	if pos != null and listener != null and is_instance_valid(listener):
		var d = listener.global_position.distance_to(pos)
		if d > _music_cfg["max_hear_distance"] or d > float(cue.get("max_dist", 1e9)):
			return   # cue "max_dist": a sound only meant for whoever stands close (e.g. 墨渊 slipping into stealth)
		vol -= max(0.0, d - _music_cfg["falloff_start"]) * _music_cfg["falloff_per_unit_db"]
	_last_play[cue_name] = now
	var player = null
	for p in _pool:
		if not p.playing:
			player = p
			break
	if player == null:
		return
	var files = cue["files"]
	var pick = randi() % files.size()
	if files.size() > 1 and pick == int(_last_take.get(cue_name, -1)):   # never the same take twice in a row
		pick = (pick + 1) % files.size()
	_last_take[cue_name] = pick
	player.stream = _stream(files[pick])
	player.volume_db = vol
	player.pitch_scale = 1.0 + randf_range(-1.0, 1.0) * cue["pitch_var"]
	player.play()
	for l in cue.get("layers", []):   # layered sounds (transient + body + tail); clients expand layers themselves
		_last_play.erase(l)
		play(l, pos, false)


func _loop_player(file, db):
	var p = AudioStreamPlayer.new()
	var s = _stream(file)
	s.loop = true
	p.stream = s
	p.volume_db = db
	if AudioServer.get_bus_index("Music") != -1:
		p.bus = "Music"      # the Music bus already carries the user's music volume
	add_child(p)
	return p


## Music director. States: "lobby" (menus), "prep" (queue / draft / loading), "battle" (in match: calm bed,
## battle layer and heartbeat mixed by update_music; `set_boss_alert(true)` cuts in the emergency boss track),
## "result" (result screen), "off". Tracks crossfade; their files and levels live in audio_cues.json "music".
func set_music_state(state):
	if state == _state or _music_cfg.is_empty():
		return
	_state = state
	if state == "battle":
		_ensure_layer("calm", _music_cfg["calm_file"], _music_cfg["calm_db"], 1.5, 3.0)
		_ensure_layer("battle", _music_cfg["battle_file"], _music_cfg["battle_db"], 1.5, 3.0)
		_ensure_layer("heart", _music_cfg["heart_file"], _music_cfg["heart_db"], 0.5, 1.0)
	var wanted = ["boss"] if state == "battle" else [state]
	for name in wanted:
		if _music_cfg["tracks"].has(name):
			var t = _music_cfg["tracks"][name]
			_ensure_layer(name, t["file"], t["db"], t["fade_in"], t["fade_out"])


## Back-compat: starts the in-match music.
func start_music():
	set_music_state("battle")


## True while the emergency boss track is cutting in (the match music is ducked away).
func is_boss_alert():
	return _boss_alert


## Cut the emergency boss-kill track in (true) or return to the match music (false).
func set_boss_alert(on):
	_boss_alert = on


## Current music state name ("" before the first call).
func music_state():
	return _state


func _ensure_layer(name, file, db, fade_in, fade_out):
	if _layers.has(name):
		return
	var p = _loop_player(file, -80.0)
	_layers[name] = {"p": p, "level": 0.0, "target": 0.0, "db": db, "in": fade_in, "out": fade_out}


## Combat state drives the battle layer; heart_level (0..1) the heartbeat. Cheap: only stores inputs.
func update_music(delta, in_combat, heart_level):
	_in_combat = in_combat
	_heart_level = heart_level
	if _state == "":
		set_music_state("battle")


func _process(delta):
	if _state == "":
		return
	var battle = _state == "battle"
	var rate = 1.0 / (_music_cfg["battle_fade_in"] if _in_combat else _music_cfg["battle_fade_out"])
	_battle_level = move_toward(_battle_level, 1.0 if (_in_combat and not _boss_alert) else 0.0, rate * delta)
	_alert_k = move_toward(_alert_k, 0.0 if _boss_alert else 1.0, delta / maxf(float(_music_cfg.get("alert_fade", 0.7)), 0.05))
	var want = {}
	for name in _layers.keys():
		want[name] = 1.0 if name == _state else 0.0
	if battle:
		want["calm"] = (1.0 - 0.45 * _battle_level) * _alert_k
		want["battle"] = _battle_level * _alert_k
		want["heart"] = _heart_level * _alert_k
		want["boss"] = 1.0 if _boss_alert else 0.0
	var g = _duck
	for name in _layers.keys():
		var l = _layers[name]
		l["target"] = want[name]
		if battle and name in ["calm", "battle", "heart"]:
			l["level"] = want[name]        # already smoothed above
		else:
			var r = 1.0 / maxf(float(l["in"] if l["target"] > l["level"] else l["out"]), 0.05)
			l["level"] = move_toward(l["level"], l["target"], r * delta)
		var p = l["p"]
		var gain = 0.0 if p.bus == &"Music" else linear_to_db(maxf(Settings.gain("music"), 0.0001))
		p.volume_db = l["db"] + linear_to_db(maxf(l["level"], 0.0001)) + gain + g
		if l["level"] <= 0.001 and l["target"] <= 0.0:
			if p.playing:
				p.stop()
		elif not p.playing:
			p.play()


## Fades everything out.
func stop_music():
	_state = "off"
	_boss_alert = false
	for name in _layers.keys():
		_layers[name]["target"] = 0.0


## Duck the music by `db` (negative) — used by the announcer; call with 0 to release.
func set_duck(db):
	_duck = db


## Length in seconds of a cue's first file (for announcer queueing); 0 if unknown.
func cue_length(cue_name):
	if not _cues.has(cue_name):
		return 0.0
	var st = _stream(_cues[cue_name]["files"][0])
	return st.get_length() if st != null else 0.0
