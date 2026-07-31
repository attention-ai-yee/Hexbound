extends Node
## Game: 全局会话 Autoload。场景路由与当前比赛控制器持有。

var mc: MatchController = null
var human_name: String = "指挥官"
## 棋子皮肤风格："emoji"=经典图标 / "chibi"=Q版卡通 / "ink"=东方水墨（主菜单开局选择）
var skin: String = "ink"

func start_match(seed_value: int, p_name: String) -> void:
	human_name = p_name if p_name != "" else "指挥官"
	MatchLog.start_match(seed_value, human_name)
	mc = MatchController.new()
	mc.start_match(DataRegistry, seed_value, human_name)
	# 延迟切场景：按钮回调处于输入分发过程中，同步释放控件树不安全
	get_tree().change_scene_to_file.call_deferred("res://scenes/match.tscn")

func to_menu() -> void:
	MatchLog.log_event("退出", "返回主菜单")
	MatchLog.close()
	mc = null
	get_tree().change_scene_to_file.call_deferred("res://scenes/main_menu.tscn")
