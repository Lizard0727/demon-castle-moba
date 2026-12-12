class_name FriendStore
extends RefCounted
## Local friend data (user://friends.json): my 6-char friend code, a random per-install token that proves the code is
## mine to the relay's presence service, the accepted friends and pending requests. No personal data beyond the display
## names friends chose. Works without a relay too (then the list is purely local and unconfirmed).

const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const DEFAULT_PATH := "user://friends.json"

var path: String = DEFAULT_PATH
var my_code: String = ""
var token: String = ""
var friends: Array = []      ## [{"fc", "name", "t"}]
var req_in: Array = []       ## [{"fc", "name", "t"}]  requests I received
var req_out: Array = []      ## [{"fc", "t"}]          requests I sent (not yet accepted)


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path
	load_data()


static func valid_code(fc: String) -> bool:
	if fc.length() != 6:
		return false
	for ch in fc:
		if not ALPHABET.contains(ch):
			return false
	return true


static func normalize(raw: String) -> String:
	return RoomLink.normalize_code(raw).substr(0, 6)


func load_data() -> void:
	var d = {}
	if FileAccess.file_exists(path):
		var j = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(j) == TYPE_DICTIONARY:
			d = j
	my_code = str(d.get("code", ""))
	token = str(d.get("token", ""))
	friends = d.get("friends", []) if typeof(d.get("friends", [])) == TYPE_ARRAY else []
	req_in = d.get("req_in", []) if typeof(d.get("req_in", [])) == TYPE_ARRAY else []
	req_out = d.get("req_out", []) if typeof(d.get("req_out", [])) == TYPE_ARRAY else []
	var fresh = false
	if not valid_code(my_code):
		my_code = ""
		var rng = RandomNumberGenerator.new()
		rng.randomize()
		for i in 6:
			my_code += ALPHABET[rng.randi() % ALPHABET.length()]
		fresh = true
	if token.length() < 32:
		var c = Crypto.new()
		token = c.generate_random_bytes(24).hex_encode()
		fresh = true
	if fresh:
		save()


func save() -> void:
	var f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"code": my_code, "token": token, "friends": friends, "req_in": req_in, "req_out": req_out}, "  "))
	f.close()


func friend_codes() -> Array:
	var out = []
	for f in friends:
		out.append(str(f["fc"]))
	return out


func _idx(arr: Array, fc: String) -> int:
	for i in arr.size():
		if str(arr[i].get("fc", "")) == fc:
			return i
	return -1


func is_friend(fc: String) -> bool:
	return _idx(friends, fc) >= 0


func has_request_in(fc: String) -> bool:
	return _idx(req_in, fc) >= 0


func has_request_out(fc: String) -> bool:
	return _idx(req_out, fc) >= 0


func request_name(fc: String) -> String:
	var i = _idx(req_in, fc)
	return str(req_in[i].get("name", "")) if i >= 0 else ""


func friend_name(fc: String) -> String:
	var i = _idx(friends, fc)
	return str(friends[i].get("name", "")) if i >= 0 else ""


func add_friend(fc: String, nm: String) -> void:
	var i = _idx(friends, fc)
	if i >= 0:
		if nm != "":
			friends[i]["name"] = nm
	else:
		friends.append({"fc": fc, "name": nm, "t": int(Time.get_unix_time_from_system())})
	var a = _idx(req_in, fc)
	if a >= 0:
		req_in.remove_at(a)
	var b = _idx(req_out, fc)
	if b >= 0:
		req_out.remove_at(b)
	save()


func set_friend_name(fc: String, nm: String) -> void:
	var i = _idx(friends, fc)
	if i >= 0 and nm != "" and str(friends[i].get("name", "")) != nm:
		friends[i]["name"] = nm
		save()


func remove_friend(fc: String) -> void:
	for arr in [friends, req_in, req_out]:
		var i = _idx(arr, fc)
		if i >= 0:
			arr.remove_at(i)
	save()


func add_request_in(fc: String, nm: String) -> void:
	if is_friend(fc) or has_request_in(fc):
		return
	req_in.append({"fc": fc, "name": nm, "t": int(Time.get_unix_time_from_system())})
	while req_in.size() > 30:
		req_in.pop_front()
	save()


func add_request_out(fc: String) -> void:
	if is_friend(fc) or has_request_out(fc):
		return
	req_out.append({"fc": fc, "t": int(Time.get_unix_time_from_system())})
	save()


func drop_request_in(fc: String) -> void:
	var i = _idx(req_in, fc)
	if i >= 0:
		req_in.remove_at(i)
		save()
