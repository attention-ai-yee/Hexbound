extends Node
## Game: 全局会话 Autoload。场景路由与当前比赛控制器持有。

var mc: MatchController = null
var human_name: String = "指挥官"

func start_match(seed_value: int, p_name: String) -> void:
	human_name = p_name if p_name != "" else "指挥官"
	mc = MatchController.new()
	mc.start_match(DataRegistry, seed_value, human_name)
	get_tree().change_scene_to_file("res://scenes/match.tscn")

func to_menu() -> void:
	mc = null
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
