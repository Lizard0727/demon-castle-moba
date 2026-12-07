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
var _calm = null
var _battle = null
var _heart = null
var _battle_level = 0.0
var _music_on = false
var _voice_names = {}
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
	for i in range(int(_music_cfg["sfx_pool"])):
		var p = AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)


func _stream(file):
	if not _streams.has(file):
		_streams[file] = load(AUDIO_DIR + file + ".ogg")
	return _streams[file]


## Plays cue `cue_name`. `pos` (Vector3) enables distance attenuation; omit for UI sounds.
func play(cue_name, pos = null):
	if not _cues.has(cue_name):
		return
	var cue = _cues[cue_name]
	var now = Time.get_ticks_msec() / 1000.0
	if now - _last_play.get(cue_name, -10.0) < cue["cooldown"]:
		return
	var vol = cue["volume_db"]
	vol += linear_to_db(maxf(Settings.gain("voice" if _voice_names.has(cue_name) else "sfx"), 0.0001))
	if pos != null and listener != null and is_instance_valid(listener):
		var d = listener.global_position.distance_to(pos)
		if d > _music_cfg["max_hear_distance"]:
			return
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
	player.stream = _stream(files[randi() % files.size()])
	player.volume_db = vol
	player.pitch_scale = 1.0 + randf_range(-1.0, 1.0) * cue["pitch_var"]
	player.play()


func _loop_player(file, db):
	var p = AudioStreamPlayer.new()
	var s = _stream(file)
	s.loop = true
	p.stream = s
	p.volume_db = db
	add_child(p)
	return p


## Starts the calm bed; battle and heartbeat layers start silent and are mixed by update_music.
func start_music():
	if _music_on:
		return
	_music_on = true
	_calm = _loop_player(_music_cfg["calm_file"], _music_cfg["calm_db"])
	_battle = _loop_player(_music_cfg["battle_file"], -80.0)
	_heart = _loop_player(_music_cfg["heart_file"], -80.0)
	_calm.play()
	_battle.play()
	_heart.play()


## Call every frame: in_combat fades the battle layer, heart_level (0..1) raises the heartbeat.
func update_music(delta, in_combat, heart_level):
	if not _music_on:
		return
	var rate = 1.0 / (_music_cfg["battle_fade_in"] if in_combat else _music_cfg["battle_fade_out"])
	_battle_level = move_toward(_battle_level, 1.0 if in_combat else 0.0, rate * delta)
	var g = linear_to_db(maxf(Settings.gain("music"), 0.0001)) + _duck
	_battle.volume_db = _music_cfg["battle_db"] + linear_to_db(max(_battle_level, 0.0001)) + g
	_calm.volume_db = _music_cfg["calm_db"] + linear_to_db(1.0 - 0.45 * _battle_level) + g
	_heart.volume_db = _music_cfg["heart_db"] + linear_to_db(max(heart_level, 0.0001)) + g


## Fades out and removes the music layers.
func stop_music():
	_music_on = false
	for p in [_calm, _battle, _heart]:
		if p != null:
			var tw = create_tween()
			tw.tween_property(p, "volume_db", -60.0, 2.0)
			tw.tween_callback(p.queue_free)


## Duck the music by `db` (negative) — used by the announcer; call with 0 to release.
func set_duck(db):
	_duck = db


## Length in seconds of a cue's first file (for announcer queueing); 0 if unknown.
func cue_length(cue_name):
	if not _cues.has(cue_name):
		return 0.0
	var st = _stream(_cues[cue_name]["files"][0])
	return st.get_length() if st != null else 0.0
