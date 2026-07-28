extends Node
## 无头整局模拟：全体玩家由 Bot 操作跑完一局，验证经济/商店/战斗/淘汰闭环。
## 运行：godot --headless --path . res://tests/sim.tscn

func _ready() -> void:
	if not DataRegistry.load_errors.is_empty():
		push_error("配置校验失败: " + ", ".join(DataRegistry.load_errors))
		get_tree().quit(2)
		return
	# UI 场景脚本编译检查（仅加载不实例化）
	for path: String in ["res://scenes/main_menu.tscn", "res://scenes/match.tscn"]:
		var ps: PackedScene = load(path)
		if ps == null or not ps.can_instantiate():
			push_error("场景加载失败: " + path)
			get_tree().quit(3)
			return
	print("UI_SCENES_OK")
	var exit_code: int = 0
	for seed_value: int in [12345, 777]:
		var mc := MatchController.new()
		mc.start_match(DataRegistry, seed_value, "SIM")
		for p: PlayerState in mc.players:
			Bot.choose_contract(mc, p.player_id)
		var safety: int = 0
		while not mc.is_game_over() and safety < 60:
			safety += 1
			mc.begin_round()
			for p: PlayerState in mc.players:
				if not p.eliminated:
					Bot.play_preparation(mc, p.player_id)
			mc.make_pairings()
			mc.run_battles(0)
		var names: Array[String] = []
		for pid: Variant in mc.rankings:
			names.append(mc.players[int(pid)].display_name + "#" + str(pid))
		print("SIM seed=%d rounds=%d game_over=%s rankings=%s" % [seed_value, mc.round_index, str(mc.is_game_over()), str(names)])
		if not mc.is_game_over() or mc.rankings.size() != mc.players.size():
			exit_code = 1
	print("SIM_RESULT exit=%d" % exit_code)
	get_tree().quit(exit_code)
