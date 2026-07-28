extends Node
## UI 冒烟测试：实例化比赛界面，模拟人类点击走完整局（无头可运行）。
## 运行：godot --headless --path . res://tests/ui_smoke.tscn

func _ready() -> void:
	Game.human_name = "SMOKE"
	Game.mc = MatchController.new()
	Game.mc.start_match(DataRegistry, 999, "SMOKE")
	var scene: PackedScene = load("res://scenes/match.tscn")
	var ms: Control = scene.instantiate()
	add_child(ms)
	var mc: MatchController = Game.mc
	# 模拟选契约
	ms._cmd(mc.select_contract(0, String((mc.contract_options[0] as Array)[0])))
	ms._clear_popup()
	ms._start_round()
	var rounds: int = 0
	while not mc.is_game_over() and rounds < 40:
		rounds += 1
		ms._on_shop_pressed(0)          # 尝试购买
		ms._on_bench_pressed(0)         # 选中备战席单位
		if ms.selected_uid != "":
			ms._on_cell_clicked(403)    # 尝试上阵 (row4,col3)
		ms._end_prep(true)
		ms._skip_battle()
		if mc.is_game_over():
			break
		if mc.players[0].eliminated:
			ms._clear_popup()
			ms._fast_forward()
			break
		ms._clear_popup()
		ms._start_round()
	var ok: bool = mc.is_game_over() and mc.rankings.size() == mc.players.size()
	print("UI_SMOKE rounds=%d game_over=%s rankings=%d ok=%s" % [rounds, str(mc.is_game_over()), mc.rankings.size(), str(ok)])
	get_tree().quit(0 if ok else 1)
