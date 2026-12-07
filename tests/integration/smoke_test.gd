extends SceneTree
## Headless smoke test: starts a match, issues a move command and skills, and prints state.
## Run: godot --headless --path . --script res://tests/integration/smoke_test.gd

var main_node = null
var arena = null
var t = 0.0
var step = 0
var start_pos = Vector3.ZERO


func _initialize():
	Engine.time_scale = 4.0
	main_node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_node)


func _process(delta):
	if arena == null:
		main_node._start("selena")
		for c in main_node.get_children():
			if c is Arena:
				arena = c
		print("ARENA units=", arena.units.size(), " player=", arena.player)
		start_pos = arena.player.global_position
		return false
	t += delta
	var p = arena.player
	if step == 0 and t > 1.0:
		step = 1
		p.move_target = Vector3(-20, 0, 0)
		print("t=", t, " order move from ", p.global_position)
	if step == 1 and t > 4.0:
		step = 2
		print("t=", t, " pos after move ", p.global_position, " moved=", p.global_position.distance_to(start_pos))
		for i in range(4):
			print("cast ", i, " -> ", p.cast_skill(i, p.global_position + Vector3(5, 0, 0)))
	if step == 2 and t > 60.0:
		step = 3
		print("t=", t, " units=", arena.units.size(), " elapsed=", arena.elapsed, " running=", arena.running)
		for h in arena.heroes:
			print("  hero ", h.hero_data["id"], " team=", h.team, " hp=", int(h.hp), " lvl=", h.level, " gold=", int(h.gold), " kills=", h.kills, " dead=", h.dead, " san=", int(h.sanity), " items=", h.items.size(), " pos=", h.global_position)
		quit()
	return false
