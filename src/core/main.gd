extends Node
## Entry point: a thin bootstrap that starts the meta flow (src/meta/meta_flow.gd).
## Debug: run with `-- --result-demo` or `-- --meta-demo=<screen>` to open a screen directly.

var flow = null


func _ready():
	TouchMode.apply_window(get_window())   # touch devices / --touch: expanding viewport, 60 fps cap
	flow = MetaFlow.new()
	flow.name = "MetaFlow"
	flow.show_intro = true   # boot (loading) screen -> title screen -> lobby
	add_child(flow)


## Legacy hook used by tests/integration/smoke_test.gd: skip the menus and start a match with `hero_id`.
func _start(hero_id):
	flow.quick_start(str(hero_id))
