extends SceneTree
## Standalone dev signaling + STUN stub: godot --headless --script res://tools/dev_signaling_server.gd -- --ws=9000 --stun=3478
## Point the game at it with NetConfig.overrides (signaling_url "ws://127.0.0.1:9000/peerjs", stun_servers ["127.0.0.1:3478"]).

var srv := DevSignaling.new()


func _initialize() -> void:
	var ws = 9000
	var st = 3478
	var bind_ip = "127.0.0.1"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ws="):
			ws = int(a.get_slice("=", 1))
		elif a.begins_with("--stun="):
			st = int(a.get_slice("=", 1))
		elif a.begins_with("--bind="):
			bind_ip = a.get_slice("=", 1)
	print("dev signaling ws=", ws, " stun=", st, " ok=", srv.start(ws, st, bind_ip))


func _process(_delta: float) -> bool:
	srv.poll()
	return false
