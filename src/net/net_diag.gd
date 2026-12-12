class_name NetDiag
extends RefCounted
## Structured connection diagnostics: a timestamped phase log plus key facts (NAT type, public address, port mapping,
## relay, chosen method, failure reason). Shown in the 连接诊断 panel and copied to the clipboard so a player can paste
## it to the developer. Contains the player's IP addresses (needed to tell CGNAT / double NAT apart), nothing else.

signal changed

const VERSION := 1

var kind: String = ""            ## host | join | ip_host | ip_join
var started_msec: int = 0
var started_unix: float = 0.0
var entries: Array = []          ## [{"ms": int, "tag": String, "msg": String, "level": "info"|"warn"|"error"}]
var facts: Dictionary = {}       ## nat, public, local, upnp, relay, method, failure, code, ...


func begin(p_kind: String, info: String = "") -> void:
	kind = p_kind
	started_msec = Time.get_ticks_msec()
	started_unix = Time.get_unix_time_from_system()
	entries.clear()
	facts.clear()
	add("start", info)


func elapsed() -> float:
	return (Time.get_ticks_msec() - started_msec) / 1000.0


func add(tag: String, msg: String, level: String = "info") -> void:
	entries.append({"ms": Time.get_ticks_msec() - started_msec, "tag": tag, "msg": msg, "level": level})
	while entries.size() > 300:
		entries.pop_front()
	if OS.is_stdout_verbose() or OS.get_environment("DCM_NET_LOG") == "1":
		print("[net %6.2fs] %s: %s" % [entries[-1]["ms"] / 1000.0, tag, msg])
	changed.emit()


func warn(tag: String, msg: String) -> void:
	add(tag, msg, "warn")


func error(tag: String, msg: String) -> void:
	add(tag, msg, "error")


func set_fact(key: String, value) -> void:
	facts[key] = value
	changed.emit()


func fact(key: String, default = "") -> Variant:
	return facts.get(key, default)


func has_tag(tag: String) -> bool:
	for e in entries:
		if e["tag"] == tag:
			return true
	return false


const _FACT_LABELS := [
	["code", "房间码"], ["method", "最终连接方式"], ["failure", "失败原因"], ["nat", "NAT 类型"], ["public", "公网地址 (STUN)"],
	["local", "本机地址"], ["ipv6", "IPv6"], ["upnp", "端口映射 (UPnP/NAT-PMP)"], ["signal", "信令通道"], ["relay", "中继服务器"],
	["peer_nat", "对方 NAT"], ["rtt", "延迟"],
]
const _KIND_NAMES := {"host": "房主（房间码）", "join": "加入（房间码）", "ip_host": "房主（IP 直连）", "ip_join": "加入（IP 直连）"}


## Plain-text report (what the copy button puts on the clipboard).
func to_text() -> String:
	var lines = []
	var dt = Time.get_datetime_string_from_unix_time(int(started_unix), true) if started_unix > 0.0 else "-"
	lines.append("魔王城 连接诊断 v%d  %s  %s %s  Godot %s" % [VERSION, dt, OS.get_name(), _app_version(), Engine.get_version_info().get("string", "")])
	lines.append("模式: %s" % _KIND_NAMES.get(kind, kind if kind != "" else "（尚未连接）"))
	for fl in _FACT_LABELS:
		if facts.has(fl[0]) and str(facts[fl[0]]) != "":
			lines.append("%s: %s" % [fl[1], str(facts[fl[0]])])
	for k in facts.keys():
		var known = false
		for fl in _FACT_LABELS:
			if fl[0] == k:
				known = true
		if not known:
			lines.append("%s: %s" % [k, str(facts[k])])
	lines.append("--- 过程 ---")
	for e in entries:
		var mark = "" if e["level"] == "info" else ("[!] " if e["level"] == "warn" else "[X] ")
		lines.append("+%6.2fs %-8s %s%s" % [e["ms"] / 1000.0, e["tag"], mark, e["msg"]])
	return "\n".join(lines)


## BBCode version for the in-game panel (colors warnings / errors).
func to_bbcode() -> String:
	var lines = []
	for fl in _FACT_LABELS:
		if facts.has(fl[0]) and str(facts[fl[0]]) != "":
			var col = "#ff8080" if fl[0] == "failure" or str(facts[fl[0]]) == "失败" else ("#9be89b" if fl[0] == "method" else "#f0d890")
			lines.append("[color=#a09880]%s:[/color] [color=%s]%s[/color]" % [fl[1], col, _esc(str(facts[fl[0]]))])
	lines.append("[color=#706858]──── 过程 ────[/color]")
	for e in entries:
		var col2 = "#d8d0c0" if e["level"] == "info" else ("#ffc060" if e["level"] == "warn" else "#ff7070")
		lines.append("[color=#807868]+%.2fs[/color] [color=#b0a8ff]%s[/color] [color=%s]%s[/color]" % [e["ms"] / 1000.0, e["tag"], col2, _esc(str(e["msg"]))])
	return "\n".join(lines)


static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


static func _app_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))
