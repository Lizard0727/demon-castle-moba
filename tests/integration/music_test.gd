extends SceneTree
## Music director: five states (lobby, prep, battle, boss interlude, result), crossfades and the boss-kill return to battle.
## Run: godot --headless --path . --script tests/integration/music_test.gd

var fails = 0
var n = 0
var fx = null
var arena = null
var phase = 0
var t_phase = 0.0


func check(ok, what):
	if not ok:
		fails += 1
		print("FAIL ", what)
	else:
		print("ok   ", what)


func lvl(name):
	return fx._layers[name]["level"] if fx._layers.has(name) else -1.0


func _process(delta) -> bool:
	n += 1
	t_phase += 0.1       # fixed simulated step so the test does not depend on frame rate
	if n == 1:
		fx = AudioFx.new()
		root.add_child(fx)
		fx.set_music_state("lobby")
	fx._process(0.1)
	match phase:
		0:
			if t_phase > 3.0:
				check(lvl("lobby") > 0.99 and fx._layers["lobby"]["p"].playing, "lobby track plays")
				fx.set_music_state("prep")
				phase = 1
				t_phase = 0.0
		1:
			if t_phase > 3.0:
				check(lvl("prep") > 0.99 and lvl("lobby") < 0.01, "prep crossfades in, lobby out")
				check(not fx._layers["lobby"]["p"].playing, "faded lobby stops")
				fx.set_music_state("battle")
				fx.update_music(0.1, false, 0.0)
				phase = 2
				t_phase = 0.0
		2:
			fx.update_music(0.1, true, 0.0)
			if t_phase > 6.0:
				check(lvl("battle") > 0.9 and lvl("calm") < 0.7, "battle layer rises in combat")
				fx.set_boss_alert(true)
				phase = 3
				t_phase = 0.0
		3:
			if t_phase > 2.5:
				check(lvl("boss") > 0.99 and lvl("battle") < 0.01 and lvl("calm") < 0.01, "boss interlude replaces match music")
				fx.set_boss_alert(false)
				phase = 4
				t_phase = 0.0
		4:
			fx.update_music(0.1, true, 0.0)
			if t_phase > 6.0:
				check(lvl("boss") < 0.01 and lvl("battle") > 0.9, "returns to battle music")
				fx.set_music_state("result")
				phase = 5
				t_phase = 0.0
		5:
			if t_phase > 3.0:
				check(lvl("result") > 0.99 and lvl("battle") < 0.01 and lvl("calm") < 0.01, "result track")
				phase = 6
				t_phase = 0.0
				arena = load("res://src/gameplay/arena.gd").new()
				root.add_child(arena)
				arena.start("harold")
		6:
			if t_phase > 0.5:
				check(not arena._boss_alert_active(), "no alert before a boss kill")
				var boss = Node3D.new()      # stands in for the dead boss (only its position is read)
				root.add_child(boss)
				arena._on_boss_died(boss, arena.player, arena.player)
				check(arena._boss_alert_active(), "boss kill starts the interlude")
				var lord = arena.boss_alerts[0]["lord"]
				lord.dead = true
				check(not arena._boss_alert_active(), "shadow lord death ends it")
				arena._on_boss_died(boss, arena.player, arena.player)
				check(arena._boss_alert_active(), "second kill restarts")
				arena.empower_left[arena.player.team] = 0.0
				check(not arena._boss_alert_active(), "buff expiry ends it")
				phase = 7
				print("music_test: fails=", fails)
				quit(1 if fails > 0 else 0)
	return false
