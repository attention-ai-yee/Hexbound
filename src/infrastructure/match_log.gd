extends Node
## MatchLog: 对局日志 Autoload。每局在项目 logs/ 目录生成一个文本日志，
## 记录真实时间戳 + 开局起累计秒数的关键事件（回合流程、经济操作、战斗结果、淘汰），
## 供复盘与节奏分析。未调用 start_match 时所有 log_event 为空操作（冒烟测试不产生文件）。

var _file: FileAccess = null
var _t0_ms: int = 0
var log_path: String = ""

func start_match(seed_value: int, human_name: String) -> void:
	close()
	if not DirAccess.dir_exists_absolute("res://logs"):
		DirAccess.make_dir_recursive_absolute("res://logs")
	var dt: Dictionary = Time.get_datetime_dict_from_system()
	log_path = "res://logs/match_%04d%02d%02d_%02d%02d%02d.log" % [
		dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"], dt["second"]]
	_file = FileAccess.open(log_path, FileAccess.WRITE)
	_t0_ms = Time.get_ticks_msec()
	log_event("开局", "种子=%d 玩家=%s" % [seed_value, human_name])

## tag: 事件类别；text: 详情。行格式：[时:分:秒|+累计秒] 类别 | 详情
func log_event(tag: String, text: String) -> void:
	if _file == null:
		return
	var elapsed: float = float(Time.get_ticks_msec() - _t0_ms) / 1000.0
	_file.store_line("[%s|+%6.1fs] %s | %s" % [Time.get_time_string_from_system(), elapsed, tag, text])
	_file.flush()

func close() -> void:
	if _file != null:
		_file.close()
		_file = null
