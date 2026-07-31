extends Control
## 比赛主界面：HUD / 商店 / 棋盘 / 备战席 / 弹窗 / 战斗播放。
## 全部 UI 以代码构建；棋盘用自绘（_draw）渲染。

const HEX: float = 42.0
const PLAYBACK_TPS: float = 30.0     # 播放速度（战斗内部 20 tick=1 秒）

## 每个棋子的专属形象（彩色 emoji，随系统字体渲染）。
const GLYPH: Dictionary = {
	"iron_rivet_guard": "🛡", "iron_forge_gunner": "🔫", "iron_spine_smith": "🔧",
	"iron_hammer_commander": "🔨", "iron_zero_colossus": "🤖",
	"wild_tusk_scout": "🐗", "wild_beast_tamer": "🐺", "wild_rift_brawler": "🦍",
	"wild_swiftwing_hunter": "🦅", "wild_thunderhorn_king": "🦏",
	"star_sand_apprentice": "✨", "star_orbit_adept": "🪐", "star_halo_judge": "⚖",
	"star_sky_navigator": "🔭", "star_astral_observer": "🌌",
	"ember_flame_gunner": "🔥", "ember_blade_dancer": "🗡", "ember_cinder_medic": "💊",
	"ember_heartfire_cannon": "💣", "ember_inferno_legionmaster": "👹",
	"tide_sprout_healer": "🌱", "tide_mist_guard": "⚓", "tide_song_priest": "🌊",
	"tide_deep_sentinel": "🦀", "tide_leviathan_spear": "🔱",
	"night_shadow_knife": "🔪", "night_thread_hunter": "🕸", "night_dusk_warden": "🦇",
	"night_pattern_executioner": "💀", "night_faceless_king": "🎭",
}

var mc: MatchController = null
var phase_state: String = ""          # contract / prep / battle / result / gameover
var selected_uid: String = ""
var selected_item_uid: String = ""
var selected_shop_slot: int = -1
var prep_time_left: float = 0.0

# 拖拽状态
var drag_active: bool = false
var drag_uid: String = ""
var drag_from: Dictionary = {}
var drag_pos: Vector2 = Vector2.ZERO
var press_pos: Vector2 = Vector2.ZERO
var press_target: Dictionary = {}

# 战斗播放
var battle_events: Array = []
var battle_tick: float = 0.0
var event_index: int = 0
var bunits: Dictionary = {}           # uid -> 播放状态
var dmg_floats: Array = []            # [{pos, text, color, expire}]
var battle_fx: Array = []             # 攻击弹道 / 施法光环特效
var banner_text: String = ""          # 开战 VS 横幅
var hover_cell: int = -1              # 备战期悬停格
var selected_battle_uid: String = ""  # 战斗中选中查看详情的单位
var battle_info_timer: float = 0.0    # 详情面板节流刷新计时
var battle_reports_cache: Array = []
var human_report: Dictionary = {}

# 备战/通用视觉特效（实时毫秒驱动，与战斗 tick 无关）
var prep_fx: Array = []               # 落子尘圈 / 升星爆闪
var _star_cache: Dictionary = {}      # uid -> 星级，用于检测升星播特效
const BOARD_POS: Vector2 = Vector2(240, 44)  # 棋盘基准位置

# UI 节点
var top_label: Label = null
var timer_label: Label = null
var gold_label: Label = null
var players_box: VBoxContainer = null
var board_view: Control = null
var bench_btns: Array = []
var shop_btns: Array = []
var reroll_btn: Button = null
var lock_btn: Button = null
var xp_btn: Button = null
var ready_btn: Button = null
var skip_btn: Button = null
var info_label: RichTextLabel = null
var sell_btn: Button = null
var ace_btn: Button = null
var item_box: VBoxContainer = null
var traits_box: VBoxContainer = null
var reforge_label: Label = null
var popup_layer: Control = null
var toast_label: Label = null
var music_btn: Button = null
var xp_bar: ProgressBar = null
var xp_bar_label: Label = null
var battle_stats_label: RichTextLabel = null
var toast_time: float = 0.0
var match_elapsed: float = 0.0   # 对局累计时长（秒，终局后停止）

func _ready() -> void:
	mc = Game.mc
	if mc == null:
		Game.to_menu()
		return
	_build_ui()
	# AI 选契约
	for p: PlayerState in mc.players:
		if not p.is_human:
			Bot.choose_contract(mc, p.player_id)
	phase_state = "contract"
	_show_contract_popup()

# ================================================================ UI 构建

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#151922")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# 顶栏
	top_label = Label.new()
	top_label.position = Vector2(16, 8)
	top_label.add_theme_font_size_override("font_size", 18)
	add_child(top_label)
	timer_label = Label.new()
	timer_label.position = Vector2(1010, 8)
	timer_label.custom_minimum_size = Vector2(254, 26)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	timer_label.add_theme_font_size_override("font_size", 17)
	timer_label.add_theme_color_override("font_color", Color("#e8c96a"))
	add_child(timer_label)
	gold_label = Label.new()
	gold_label.position = Vector2(760, 8)
	gold_label.add_theme_font_size_override("font_size", 18)
	gold_label.add_theme_color_override("font_color", Color("#f2d06b"))
	add_child(gold_label)
	music_btn = Button.new()
	music_btn.text = "🔇 音乐" if Sfx.music_muted else "🔊 音乐"
	music_btn.position = Vector2(890, 4)
	music_btn.custom_minimum_size = Vector2(84, 30)
	music_btn.pressed.connect(func() -> void:
		music_btn.text = "🔇 音乐" if Sfx.toggle_music() else "🔊 音乐")
	add_child(music_btn)
	# 经验进度条（顶栏中部）：填充 = 当前 XP / 升级所需
	xp_bar = ProgressBar.new()
	xp_bar.position = Vector2(560, 6)
	xp_bar.custom_minimum_size = Vector2(190, 26)
	xp_bar.show_percentage = false
	var xp_bg := StyleBoxFlat.new()
	xp_bg.bg_color = Color("#232a38")
	xp_bg.set_corner_radius_all(5)
	xp_bg.set_border_width_all(1)
	xp_bg.border_color = Color("#3a4358")
	var xp_fill := StyleBoxFlat.new()
	xp_fill.bg_color = Color("#4f9de0")
	xp_fill.set_corner_radius_all(5)
	xp_bar.add_theme_stylebox_override("background", xp_bg)
	xp_bar.add_theme_stylebox_override("fill", xp_fill)
	add_child(xp_bar)
	xp_bar_label = Label.new()
	xp_bar_label.position = Vector2(560, 6)
	xp_bar_label.custom_minimum_size = Vector2(190, 26)
	xp_bar_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	xp_bar_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	xp_bar_label.add_theme_font_size_override("font_size", 12)
	xp_bar_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(xp_bar_label)

	# 左侧玩家列表
	var left_panel := PanelContainer.new()
	left_panel.position = Vector2(8, 40)
	left_panel.custom_minimum_size = Vector2(226, 320)
	add_child(left_panel)
	players_box = VBoxContainer.new()
	players_box.add_theme_constant_override("separation", 6)
	left_panel.add_child(players_box)

	# 左下：羁绊
	var traits_scroll := ScrollContainer.new()
	traits_scroll.position = Vector2(12, 372)
	traits_scroll.custom_minimum_size = Vector2(220, 300)
	add_child(traits_scroll)
	traits_box = VBoxContainer.new()
	traits_box.add_theme_constant_override("separation", 2)
	traits_scroll.add_child(traits_box)

	# 棋盘
	board_view = Control.new()
	board_view.position = BOARD_POS
	board_view.custom_minimum_size = Vector2(640, 472)
	board_view.size = Vector2(640, 472)
	board_view.draw.connect(_on_board_draw)
	board_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(board_view)

	# 备战席
	var bench_row := HBoxContainer.new()
	bench_row.position = Vector2(244, 520)
	bench_row.add_theme_constant_override("separation", 4)
	add_child(bench_row)
	for i: int in 9:
		var b := Button.new()
		b.custom_minimum_size = Vector2(76, 52)
		b.add_theme_font_size_override("font_size", 13)
		b.add_theme_constant_override("icon_max_width", 40)
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bench_row.add_child(b)
		bench_btns.append(b)

	# 商店
	var shop_row := HBoxContainer.new()
	shop_row.position = Vector2(244, 578)
	shop_row.add_theme_constant_override("separation", 6)
	add_child(shop_row)
	for i: int in 5:
		var s := Button.new()
		s.custom_minimum_size = Vector2(130, 74)
		s.add_theme_font_size_override("font_size", 14)
		s.add_theme_constant_override("icon_max_width", 56)
		s.pressed.connect(_on_shop_pressed.bind(i))
		shop_row.add_child(s)
		shop_btns.append(s)

	# 经济按钮行
	var econ_row := HBoxContainer.new()
	econ_row.position = Vector2(244, 658)
	econ_row.add_theme_constant_override("separation", 8)
	add_child(econ_row)
	reroll_btn = Button.new()
	reroll_btn.text = "刷新 (2金)"
	reroll_btn.pressed.connect(func() -> void:
		selected_shop_slot = -1
		_cmd(mc.reroll_shop(0)))
	econ_row.add_child(reroll_btn)
	lock_btn = Button.new()
	lock_btn.text = "锁定商店"
	lock_btn.pressed.connect(func() -> void: _cmd(mc.toggle_shop_lock(0)))
	econ_row.add_child(lock_btn)
	xp_btn = Button.new()
	xp_btn.text = "买经验 (4金)"
	xp_btn.pressed.connect(func() -> void: _cmd(mc.buy_xp(0)))
	econ_row.add_child(xp_btn)
	ready_btn = Button.new()
	ready_btn.text = "准备完成 ▶"
	ready_btn.custom_minimum_size = Vector2(140, 0)
	ready_btn.pressed.connect(_end_prep)
	econ_row.add_child(ready_btn)
	skip_btn = Button.new()
	skip_btn.text = "跳过战斗 ⏭"
	skip_btn.visible = false
	skip_btn.pressed.connect(_skip_battle)
	econ_row.add_child(skip_btn)

	# 右侧面板
	var right_panel := PanelContainer.new()
	right_panel.position = Vector2(986, 40)
	right_panel.custom_minimum_size = Vector2(286, 672)
	add_child(right_panel)
	var right_box := VBoxContainer.new()
	right_box.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_box)
	info_label = RichTextLabel.new()
	info_label.bbcode_enabled = true
	info_label.fit_content = false
	info_label.custom_minimum_size = Vector2(276, 170)
	info_label.add_theme_font_size_override("normal_font_size", 13)
	right_box.add_child(info_label)
	var unit_btn_row := HBoxContainer.new()
	unit_btn_row.add_theme_constant_override("separation", 6)
	right_box.add_child(unit_btn_row)
	sell_btn = Button.new()
	sell_btn.text = "出售"
	sell_btn.pressed.connect(_on_sell)
	unit_btn_row.add_child(sell_btn)
	ace_btn = Button.new()
	ace_btn.text = "任命王牌"
	ace_btn.pressed.connect(_on_ace)
	unit_btn_row.add_child(ace_btn)
	right_box.add_child(HSeparator.new())
	var item_title := Label.new()
	item_title.text = "装备栏（点装备→点单位穿戴）"
	item_title.add_theme_font_size_override("font_size", 13)
	right_box.add_child(item_title)
	var item_scroll := ScrollContainer.new()
	item_scroll.custom_minimum_size = Vector2(276, 100)
	right_box.add_child(item_scroll)
	item_box = VBoxContainer.new()
	item_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_scroll.add_child(item_box)
	right_box.add_child(HSeparator.new())
	reforge_label = Label.new()
	reforge_label.add_theme_font_size_override("font_size", 13)
	right_box.add_child(reforge_label)
	var rf_row := HBoxContainer.new()
	rf_row.add_theme_constant_override("separation", 4)
	right_box.add_child(rf_row)
	var rf_shop := Button.new()
	rf_shop.text = "重组商店"
	rf_shop.pressed.connect(func() -> void: _cmd(mc.use_reforge(0, "shop")))
	rf_row.add_child(rf_shop)
	var rf_unit := Button.new()
	rf_unit.text = "重组单位"
	rf_unit.pressed.connect(func() -> void:
		if selected_uid == "":
			_toast("请先选择一个单位")
		else:
			_cmd(mc.use_reforge(0, "unit", selected_uid)))
	rf_row.add_child(rf_unit)
	var rf_item := Button.new()
	rf_item.text = "重组装备"
	rf_item.pressed.connect(func() -> void:
		if selected_item_uid == "":
			_toast("请先选择一件装备")
		else:
			_cmd(mc.use_reforge(0, "item", selected_item_uid)))
	rf_row.add_child(rf_item)
	right_box.add_child(HSeparator.new())
	battle_stats_label = RichTextLabel.new()
	battle_stats_label.bbcode_enabled = true
	battle_stats_label.fit_content = false
	battle_stats_label.custom_minimum_size = Vector2(276, 200)
	battle_stats_label.add_theme_font_size_override("normal_font_size", 12)
	battle_stats_label.text = "[color=#8a93a6]— 伤害统计 —\n首场战斗结束后在此显示[/color]"
	right_box.add_child(battle_stats_label)

	# 提示
	toast_label = Label.new()
	toast_label.position = Vector2(400, 695)
	toast_label.add_theme_font_size_override("font_size", 16)
	toast_label.add_theme_color_override("font_color", Color("#ffb060"))
	add_child(toast_label)

	# 弹窗层
	popup_layer = Control.new()
	popup_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	popup_layer.visible = false
	add_child(popup_layer)

func _toast(msg: String) -> void:
	toast_label.text = msg
	toast_time = 2.5

## 执行命令并提示错误。
func _cmd(result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		Sfx.play("error", -8.0)
		_toast(_err_text(String(result.get("error", ""))))
	_refresh_all()

func _err_text(code: String) -> String:
	var table: Dictionary = {
		"NOT_ENOUGH_GOLD": "金币不足", "BENCH_FULL": "备战席已满", "BOARD_CAP_REACHED": "人口已满",
		"INVALID_PHASE": "当前阶段不可用", "SHOP_SLOT_EMPTY": "商店位为空", "UNIT_NOT_FOUND": "未找到单位",
		"ITEM_NOT_FOUND": "未找到装备", "ITEM_LIMIT": "装备栏已满或重复", "MAX_LEVEL": "已达最高等级",
		"NO_REFORGE_CHARGE": "重组次数不足", "ACE_CHANGE_LOCKED": "王牌未解锁或金币不足",
		"POOL_INSUFFICIENT": "卡池库存不足", "INVALID_CHOICE": "无效选择", "INVALID_BOARD_CELL": "无效位置",
		"UNIT_IN_BATTLE": "战斗中不能操作场上棋子",
		"CHOICE_ALREADY_MADE": "已选择过",
	}
	return String(table.get(code, code))

# ================================================================ 刷新

func _refresh_all() -> void:
	if mc == null:
		return
	var p: PlayerState = mc.players[0]
	# 升星检测：星级提升的棋子播放爆闪特效（棋盘/备战席均可）
	var new_stars: Dictionary = {}
	for uidv: Variant in p.units.keys():
		new_stars[uidv] = p.units[uidv].star
	for uidv2: Variant in new_stars.keys():
		if _star_cache.has(uidv2) and int(new_stars[uidv2]) > int(_star_cache[uidv2]):
			var slot: Dictionary = p.find_unit_slot(String(uidv2))
			var at: Vector2 = Vector2.ZERO
			if String(slot.get("where", "")) == "board":
				at = _cell_center(int(slot["key"]))
			elif String(slot.get("where", "")) == "bench" and int(slot.get("key", 99)) < bench_btns.size():
				at = (bench_btns[int(slot["key"])] as Button).get_global_rect().get_center() - board_view.global_position
			else:
				continue
			prep_fx.append({"kind": "starburst", "at": at, "born": Time.get_ticks_msec(), "star": int(new_stars[uidv2])})
			Sfx.play("cast", -5.0)
	_star_cache = new_stars
	# 经验进度条：满级则拉满并变金色
	if p.level < int(mc.rules["max_level"]):
		var need: int = int((mc.rules["xp_table"] as Dictionary).get(str(p.level), 0))
		xp_bar.max_value = need
		xp_bar.value = p.xp
		xp_bar_label.text = "Lv%d  XP %d/%d（还差%d）" % [p.level, p.xp, need, need - p.xp]
	else:
		xp_bar.max_value = 1
		xp_bar.value = 1
		xp_bar_label.text = "Lv%d 满级" % p.level
		(xp_bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = Color("#e8b23a")
	top_label.text = "第 %d 回合  |  %s  |  等级 %d  |  ❤ %d  |  连胜 %d / 连败 %d" % [
		mc.round_index, _phase_name(), p.level, p.health, p.win_streak, p.loss_streak]
	gold_label.text = "💰 %d 金币" % p.gold
	_refresh_players()
	_refresh_bench()
	_refresh_shop()
	_refresh_right()
	board_view.queue_redraw()

func _phase_name() -> String:
	match phase_state:
		"contract": return "契约选择"
		"prep": return "备战阶段"
		"battle": return "战斗中"
		"result": return "回合结算"
		"gameover": return "比赛结束"
	return ""

func _refresh_players() -> void:
	for c: Node in players_box.get_children():
		c.queue_free()
	var title := Label.new()
	title.text = "— 玩家 —"
	title.add_theme_font_size_override("font_size", 14)
	players_box.add_child(title)
	var order: Array = []
	for p: PlayerState in mc.players:
		order.append(p)
	order.sort_custom(func(a: PlayerState, b: PlayerState) -> bool:
		if a.eliminated != b.eliminated:
			return not a.eliminated
		return a.health > b.health)
	var opp: Dictionary = mc.opponent_of(0)
	for pv: Variant in order:
		var p: PlayerState = pv
		var l := Label.new()
		var mark: String = ""
		if p.player_id == 0:
			mark = "🙂"
		elif not opp.is_empty() and int(opp.get("pid", -9)) == p.player_id and phase_state == "battle":
			mark = "⚔"
		var status: String = "❤%d Lv%d 💰%d" % [p.health, p.level, p.gold] if not p.eliminated else "已淘汰"
		l.text = "%s %s  %s" % [mark, p.display_name, status]
		l.add_theme_font_size_override("font_size", 13)
		if p.eliminated:
			l.add_theme_color_override("font_color", Color("#5a5f6e"))
		elif p.player_id == 0:
			l.add_theme_color_override("font_color", Color("#8fd0ff"))
		players_box.add_child(l)

## 费用专属色（类云顶）：1费灰 / 2费绿 / 3费蓝 / 4费紫 / 5费金。
const COST_COLORS: Dictionary = {
	1: Color("#9aa3b2"), 2: Color("#4fc06a"), 3: Color("#4f9de0"),
	4: Color("#b45fe0"), 5: Color("#e8b23a"),
}

func _cost_color(cost: int) -> Color:
	return Color(COST_COLORS.get(cost, Color("#9aa3b2")))

## 费用色边框样式（商店卡/备战席槽用）。
func _cost_stylebox(cost: int, hover: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#333b4d") if hover else Color("#2a3140")
	sb.set_border_width_all(2)
	sb.border_color = _cost_color(cost)
	sb.set_corner_radius_all(4)
	return sb

func _apply_cost_border(b: Button, cost: int) -> void:
	if cost <= 0:
		b.remove_theme_stylebox_override("normal")
		b.remove_theme_stylebox_override("hover")
		b.remove_theme_stylebox_override("pressed")
		return
	b.add_theme_stylebox_override("normal", _cost_stylebox(cost))
	b.add_theme_stylebox_override("hover", _cost_stylebox(cost, true))
	b.add_theme_stylebox_override("pressed", _cost_stylebox(cost, true))

func _refresh_bench() -> void:
	var p: PlayerState = mc.players[0]
	for i: int in 9:
		var b: Button = bench_btns[i]
		var uid: String = p.bench[i]
		if uid == "" or not p.units.has(uid):
			b.text = "—"
			b.icon = null
			b.modulate = Color(1, 1, 1, 0.6)
			_apply_cost_border(b, 0)
		else:
			var inst: UnitInstance = p.units[uid]
			var udef: Dictionary = DataRegistry.units[inst.def_id]
			# 有立绘皮肤时用缩小版立绘作图标，emoji 皮肤保持字形
			var ptex: Texture2D = _portrait(inst.def_id)
			b.icon = ptex
			if ptex != null:
				b.text = "%s\n%s" % [String(udef["name"]), "★".repeat(inst.star)]
			else:
				b.text = "%s %s\n%s" % [_glyph(inst.def_id), String(udef["name"]), "★".repeat(inst.star)]
			b.modulate = _cost_color(int(udef["cost"])).lightened(0.35)
			_apply_cost_border(b, int(udef["cost"]))
			if uid == selected_uid:
				b.modulate = Color("#ffe08a")

func _refresh_shop() -> void:
	var p: PlayerState = mc.players[0]
	for i: int in 5:
		var b: Button = shop_btns[i]
		var def_id: String = p.shop[i]
		if def_id == "":
			b.text = "已售"
			b.icon = null
			b.disabled = true
			b.tooltip_text = ""
			b.modulate = Color(1, 1, 1, 0.4)
			_apply_cost_border(b, 0)
		else:
			var udef: Dictionary = DataRegistry.units[def_id]
			var wb_name: String = DataRegistry.warbands[udef["warband"]]["name"]
			var cl_name: String = DataRegistry.classes[udef["class"]]["name"]
			# 有立绘皮肤时用缩小版立绘作图标，emoji 皮肤保持字形
			var stex: Texture2D = _portrait(def_id)
			b.icon = stex
			if stex != null:
				b.text = "%s  %d金\n%s·%s" % [String(udef["name"]), int(udef["cost"]), wb_name, cl_name]
			else:
				b.text = "%s %s  %d金\n%s·%s" % [_glyph(def_id), String(udef["name"]), int(udef["cost"]), wb_name, cl_name]
			b.tooltip_text = "技能：%s\n%s" % [String(udef["skill"]["name"]), String(udef["skill"]["desc"])]
			b.disabled = false
			b.modulate = _cost_color(int(udef["cost"])).lightened(0.3)
			_apply_cost_border(b, int(udef["cost"]))
			if i == selected_shop_slot:
				b.modulate = Color("#ffe08a")
	lock_btn.text = "已锁定 🔒" if p.shop_locked else "锁定商店"
	var rc: int = int(mc.rules["manual_reroll_cost"])
	if p.cores.has("shop_patron") and p.paid_rerolls_this_round == 0:
		rc = 1
	reroll_btn.text = "刷新 (%d金)" % rc
	reroll_btn.tooltip_text = "当前 Lv%d 商店各费用概率：\n%s" % [p.level, _odds_text(p.level)]
	xp_btn.text = "买经验 (%d金)" % int(mc.rules["buy_xp_cost"])
	xp_btn.disabled = mc.players[0].level >= int(mc.rules["max_level"])
	if p.level < int(mc.rules["max_level"]):
		xp_btn.tooltip_text = "升级后商店更易刷出高费棋子：\nLv%d：%s\nLv%d：%s" % [
			p.level, _odds_text(p.level), p.level + 1, _odds_text(p.level + 1)]
	else:
		xp_btn.tooltip_text = "已满级"

## 某等级的商店费用概率文本，如「1费 75% / 2费 25% …」。
func _odds_text(level: int) -> String:
	var odds: Array = (mc.rules["shop_odds"] as Dictionary).get(str(level), [])
	var parts: Array[String] = []
	for i: int in odds.size():
		parts.append("%d费 %d%%" % [i + 1, int(odds[i]) / 100])
	return " / ".join(parts)

func _refresh_right() -> void:
	var p: PlayerState = mc.players[0]
	reforge_label.text = "重组次数：%d" % p.reforge_charges
	# 出售/王牌按钮：未选中时置灰，选中时显示卖价
	var sel_ok: bool = selected_uid != "" and p.units.has(selected_uid)
	sell_btn.disabled = not sel_ok
	ace_btn.disabled = not sel_ok
	sell_btn.text = "出售 (+%d金)" % _sell_price(p.units[selected_uid]) if sel_ok else "出售"
	# 战斗中：点击棋盘上的单位（含敌方）查看详情
	var battle_detail: String = _battle_detail_text()
	if battle_detail != "":
		info_label.text = battle_detail
	elif selected_uid != "" and p.units.has(selected_uid):
		var inst: UnitInstance = p.units[selected_uid]
		var udef: Dictionary = DataRegistry.units[inst.def_id]
		var st: Dictionary = udef["stats"]
		var hp_mult: float = float((mc.rules["star_hp_mult"] as Array)[inst.star - 1])
		var ad_mult: float = float((mc.rules["star_ad_mult"] as Array)[inst.star - 1])
		var lines: Array[String] = []
		lines.append("[b]%s %s[/b] %s  %d费" % [_glyph(inst.def_id), String(udef["name"]), "★".repeat(inst.star), int(udef["cost"])])
		lines.append("%s · %s" % [String(DataRegistry.warbands[udef["warband"]]["name"]), String(DataRegistry.classes[udef["class"]]["name"])])
		lines.append("生命 %d   攻击 %d" % [int(float(st["hp"]) * hp_mult), int(float(st["ad"]) * ad_mult)])
		lines.append("护甲 %d  魔抗 %d  射程 %d" % [int(st["armor"]), int(st["mr"]), int(st["range"])])
		lines.append("[color=#e8c96a]技能：%s[/color]" % String(udef["skill"]["name"]))
		lines.append("[color=#a8b0c0]%s[/color]" % String(udef["skill"]["desc"]))
		if inst.veteran_stacks > 0:
			lines.append("老兵层数：%d" % inst.veteran_stacks)
		if p.ace_unit_uid == selected_uid:
			lines.append("[color=#ffd700]★ 王牌单位[/color]")
		if not inst.item_uids.is_empty():
			var names: Array[String] = []
			for iu: String in inst.item_uids:
				names.append(String(DataRegistry.items[p.item_bag[iu]]["name"]))
			lines.append("装备：" + "、".join(names))
		lines.append("[color=#8a93a6]出售可得 %d 金[/color]" % _sell_price(inst))
		info_label.text = "\n".join(lines)
	elif selected_shop_slot >= 0 and p.shop[selected_shop_slot] != "":
		# 商店卡牌详情（按 1 星面板展示）
		var sdef_id: String = p.shop[selected_shop_slot]
		var sdef: Dictionary = DataRegistry.units[sdef_id]
		var sst: Dictionary = sdef["stats"]
		var slines: Array[String] = []
		slines.append("[b]%s %s[/b]  %d费" % [_glyph(sdef_id), String(sdef["name"]), int(sdef["cost"])])
		slines.append("%s · %s" % [String(DataRegistry.warbands[sdef["warband"]]["name"]), String(DataRegistry.classes[sdef["class"]]["name"])])
		slines.append("生命 %d   攻击 %d" % [int(sst["hp"]), int(sst["ad"])])
		slines.append("护甲 %d  魔抗 %d  射程 %d" % [int(sst["armor"]), int(sst["mr"]), int(sst["range"])])
		slines.append("[color=#e8c96a]技能：%s[/color]" % String(sdef["skill"]["name"]))
		slines.append("[color=#a8b0c0]%s[/color]" % String(sdef["skill"]["desc"]))
		slines.append("")
		slines.append("[color=#8fd0ff]▶ 再次点击该卡牌购买（%d金）[/color]" % int(sdef["cost"]))
		info_label.text = "\n".join(slines)
	else:
		if phase_state == "battle" or phase_state == "result":
			info_label.text = "[color=#7a8296]⚔ 战斗中：点棋盘棋子看详情；商店/备战席/买经验仍可操作，只是不能动场上棋子。[/color]"
		else:
			info_label.text = "[color=#7a8296]点击单位查看详情。\n\n棋子外圈颜色 = 星级：\n[color=#aab4c4]● 银 = 1星[/color]  [color=#ffd766]● 金 = 2星[/color]  [color=#c98aff]● 紫 = 3星[/color]\n卡牌边框/角标 = 费用：\n[color=#9aa3b2]1[/color] [color=#4fc06a]2[/color] [color=#4f9de0]3[/color] [color=#b45fe0]4[/color] [color=#e8b23a]5[/color]\n\n操作：\n· [b]拖动[/b]备战席/棋盘的棋子到下方 3 行 = 上场/调整位置\n· 点商店卡牌 = 看详情，再点一次 = 购买\n· [b]卖棋子[/b]：选中后点「出售」，或直接拖到商店区\n· 点装备再点单位 = 穿戴\n· 右键取消选择[/color]"
	# 装备栏
	for c: Node in item_box.get_children():
		c.queue_free()
	var equipped: Dictionary = {}
	for uid: String in p.all_unit_uids():
		for iu: String in (p.units[uid] as UnitInstance).item_uids:
			equipped[iu] = String(uid)
	var keys: Array = p.item_bag.keys()
	keys.sort()
	for item_uid: Variant in keys:
		var idef: Dictionary = DataRegistry.items[p.item_bag[item_uid]]
		var b := Button.new()
		var suffix: String = ""
		if equipped.has(item_uid):
			var holder: UnitInstance = p.units[equipped[item_uid]]
			suffix = "（%s）" % String(DataRegistry.units[holder.def_id]["name"])
		b.text = String(idef["name"]) + suffix
		b.tooltip_text = String(idef["desc"])
		b.add_theme_font_size_override("font_size", 13)
		if String(item_uid) == selected_item_uid:
			b.modulate = Color("#ffe08a")
		b.pressed.connect(_on_item_pressed.bind(String(item_uid)))
		item_box.add_child(b)
	# 羁绊统计
	for c2: Node in traits_box.get_children():
		c2.queue_free()
	var snap: Dictionary = p.snapshot_board()
	var tr: Dictionary = TraitResolver.resolve(snap["units"], mc.contract_warband_active(p), p.cores, DataRegistry)
	_trait_row("— 羁绊（悬停看效果）—", "", true)
	for wb: Variant in tr["warbands"].keys():
		var info: Dictionary = tr["warbands"][wb]
		var wdef: Dictionary = DataRegistry.warbands[wb]
		var marker: String = "●" if int(info["tier"]) > 0 else "○"
		_trait_row("%s %s %d人 (档%d)" % [marker, String(wdef["name"]), int(info["count"]), int(info["tier"])],
			_trait_tooltip(wdef, int(info["tier"]), int(info["count"])), int(info["tier"]) > 0)
	for cl: Variant in tr["classes"].keys():
		var info2: Dictionary = tr["classes"][cl]
		var cdef: Dictionary = DataRegistry.classes[cl]
		var marker2: String = "●" if int(info2["tier"]) > 0 else "○"
		_trait_row("%s %s %d人 (档%d)" % [marker2, String(cdef["name"]), int(info2["count"]), int(info2["tier"])],
			_trait_tooltip(cdef, int(info2["tier"]), int(info2["count"])), int(info2["tier"]) > 0)
	if not p.cores.is_empty():
		_trait_row("— 阵核 —", "", true)
		for cid: String in p.cores:
			var core_def: Dictionary = DataRegistry.cores[cid]
			_trait_row("· " + String(core_def["name"]), String(core_def["desc"]), true)

## 向左下栏添加一行；tip 非空时悬停显示分档效果。
func _trait_row(text: String, tip: String, active: bool) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	if not active:
		l.add_theme_color_override("font_color", Color("#8a93a6"))
	if tip != "":
		l.tooltip_text = tip
		l.mouse_filter = Control.MOUSE_FILTER_STOP
	traits_box.add_child(l)

## 分档效果提示文本；当前激活档用 ▶ 标记。
func _trait_tooltip(def: Dictionary, tier: int, count: int) -> String:
	var ths: Array = def["thresholds"]
	var descs: Array = def["desc"]
	var lines: Array[String] = ["%s（当前 %d 人）" % [String(def["name"]), count]]
	for i: int in ths.size():
		var mark: String = "▶ " if tier == i + 1 else "　 "
		lines.append("%s[%d人] %s" % [mark, int(ths[i]), String(descs[i])])
	return "\n".join(lines)

## 战斗单位详情文本；不适用时返回 ""。
func _battle_detail_text() -> String:
	if phase_state != "battle" and phase_state != "result":
		return ""
	if selected_battle_uid == "" or not bunits.has(selected_battle_uid):
		return ""
	var bu: Dictionary = bunits[selected_battle_uid]
	var def_id: String = String(bu["def_id"])
	if not DataRegistry.units.has(def_id):
		return ""
	var udef: Dictionary = DataRegistry.units[def_id]
	var st: Dictionary = udef["stats"]
	var star: int = int(bu["star"])
	var ad_mult: float = float((mc.rules["star_ad_mult"] as Array)[star - 1])
	var ally: bool = (int(bu["side"]) == 0) != human_is_b
	var side_tag: String = "[color=#8fd0ff]我方[/color]" if ally else "[color=#e08a7a]敌方[/color]"
	var lines: Array[String] = []
	lines.append("[b]%s %s[/b] %s  %s" % [_glyph(def_id), String(bu["name"]), "★".repeat(star), side_tag])
	lines.append("%s · %s" % [String(DataRegistry.warbands[udef["warband"]]["name"]), String(DataRegistry.classes[udef["class"]]["name"])])
	lines.append("生命 %d / %d" % [maxi(0, int(bu["hp"])), int(bu["max_hp"])])
	lines.append("攻击 %d  护甲 %d  魔抗 %d  射程 %d" % [int(float(st["ad"]) * ad_mult), int(st["armor"]), int(st["mr"]), int(st["range"])])
	lines.append("[color=#e8c96a]技能：%s[/color]" % String(udef["skill"]["name"]))
	lines.append("[color=#a8b0c0]%s[/color]" % String(udef["skill"]["desc"]))
	if bool(bu["ace"]):
		lines.append("[color=#ffd700]★ 王牌单位[/color]")
	if not bool(bu["alive"]):
		lines.append("[color=#8a93a6]💀 已阵亡[/color]")
	return "\n".join(lines)

# ================================================================ 交互

func _on_shop_pressed(slot: int) -> void:
	if phase_state != "prep" and phase_state != "battle" and phase_state != "result":
		return
	# 第一次点击选中看详情，再次点击同一张卡才购买
	if selected_shop_slot == slot:
		selected_shop_slot = -1
		var r: Dictionary = mc.buy_unit(0, slot)
		_cmd(r)
		if bool(r.get("ok", false)):
			Sfx.play("buy", -4.0)
		return
	selected_shop_slot = slot
	selected_uid = ""
	selected_item_uid = ""
	selected_battle_uid = ""
	Sfx.play("click", -10.0)
	_refresh_all()

func _on_bench_pressed(idx: int) -> void:
	var p: PlayerState = mc.players[0]
	var uid: String = p.bench[idx]
	if selected_item_uid != "" and uid != "":
		_cmd(mc.equip_item(0, selected_item_uid, uid))
		selected_item_uid = ""
		return
	if selected_uid != "":
		if selected_uid == uid:
			selected_uid = ""
		else:
			_cmd(mc.move_unit(0, selected_uid, {"where": "bench", "key": idx}))
			selected_uid = ""
		_refresh_all()
		return
	if uid != "":
		selected_uid = uid
		selected_item_uid = ""
		selected_shop_slot = -1
		Sfx.play("select", -12.0)
	_refresh_all()

func _on_item_pressed(item_uid: String) -> void:
	if selected_item_uid == item_uid:
		selected_item_uid = ""
	else:
		selected_item_uid = item_uid
		selected_uid = ""
		selected_shop_slot = -1
	_refresh_all()

func _on_sell() -> void:
	if selected_uid == "":
		_toast("请先选择要出售的单位")
		return
	var r: Dictionary = mc.sell_unit(0, selected_uid)
	_cmd(r)
	if bool(r.get("ok", false)):
		Sfx.play("sell", -4.0)
	selected_uid = ""

func _on_ace() -> void:
	if selected_uid == "":
		_toast("请先选择单位")
		return
	_cmd(mc.assign_ace(0, selected_uid))

## 统一指针处理：左键点击=选择/移动，按住拖动=拖拽上场；右键=取消。
func _input(event: InputEvent) -> void:
	if mc == null or popup_layer.visible:
		return
	if phase_state == "battle" or phase_state == "result":
		_battle_input(event)
		return
	if phase_state != "prep":
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_cancel_drag()
			selected_uid = ""
			selected_item_uid = ""
			selected_shop_slot = -1
			_refresh_all()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			press_pos = mb.position
			press_target = _target_at(mb.position)
		else:
			_pointer_release(mb.position)
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		var hc: int = -1
		if board_view.get_global_rect().has_point(mm.position):
			hc = _cell_at(mm.position - board_view.global_position)
		hover_cell = hc
		if press_target.is_empty():
			return
		if not drag_active and String(press_target.get("uid", "")) != "" and press_pos.distance_to(mm.position) > 6.0:
			drag_active = true
			drag_uid = String(press_target["uid"])
			drag_from = press_target
			selected_uid = drag_uid
			selected_shop_slot = -1
			_refresh_all()
		if drag_active:
			drag_pos = mm.position
			board_view.queue_redraw()

## 战斗/结算期输入：备战席/商店仍可操作（域层保证不影响战斗）；备战席棋子可拖拽（拖到商店区=卖、席内换位）；
## 点棋盘棋子看详情，右键取消。
func _battle_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if press_target.is_empty():
			return
		if not drag_active and String(press_target.get("uid", "")) != "" and press_pos.distance_to(mm.position) > 6.0:
			drag_active = true
			drag_uid = String(press_target["uid"])
			drag_from = press_target
			selected_uid = drag_uid
			selected_shop_slot = -1
			_refresh_all()
		if drag_active:
			drag_pos = mm.position
			board_view.queue_redraw()
		return
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		_cancel_drag()
		selected_battle_uid = ""
		selected_uid = ""
		selected_item_uid = ""
		selected_shop_slot = -1
		_refresh_all()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if mb.pressed:
		press_pos = mb.position
		# 仅备战席棋子可作为拖拽起点（场上棋子战斗中禁止操作）
		var pt: Dictionary = _target_at(mb.position)
		press_target = pt if (not pt.is_empty() and String(pt["where"]) == "bench") else {}
		return
	# 左键松开
	if drag_active:
		_do_drop(_target_at(mb.position))
		_cancel_drag()
		press_target = {}
		_refresh_all()
		get_viewport().set_input_as_handled()
		return
	if not press_target.is_empty():
		# 备战席点击：选中/换位/穿装备，配合出售按钮可卖备战席棋子
		selected_battle_uid = ""
		_on_bench_pressed(int(press_target["key"]))
		press_target = {}
		return
	press_target = {}
	var pos: Vector2 = mb.position - board_view.global_position
	var best_uid: String = ""
	var best_d: float = HEX * 0.95
	for uv: Variant in bunits.keys():
		var bu: Dictionary = bunits[uv]
		if not bool(bu["alive"]) and battle_tick - float(bu["died"]) >= 10.0:
			continue
		var d: float = (bu["px"] as Vector2).distance_to(pos)
		if d < best_d:
			best_d = d
			best_uid = String(uv)
	if best_uid != "" and best_uid != selected_battle_uid:
		selected_battle_uid = best_uid
		Sfx.play("select", -12.0)
		_refresh_right()

## 命中测试：返回光标下的备战席槽或棋盘格 {where, key, uid}。
func _target_at(pos: Vector2) -> Dictionary:
	var p: PlayerState = mc.players[0]
	for i: int in 9:
		if bench_btns[i].get_global_rect().has_point(pos):
			return {"where": "bench", "key": i, "uid": p.bench[i]}
	for i: int in 5:
		if (shop_btns[i] as Button).get_global_rect().has_point(pos):
			return {"where": "sell", "key": i, "uid": ""}
	if board_view.get_global_rect().has_point(pos):
		var k: int = _cell_at(pos - board_view.global_position)
		if k >= 0:
			return {"where": "board", "key": k, "uid": String(p.board.get(k, ""))}
	return {}

func _pointer_release(pos: Vector2) -> void:
	if drag_active:
		_do_drop(_target_at(pos))
		_cancel_drag()
		get_viewport().set_input_as_handled()
	elif not press_target.is_empty():
		if String(press_target["where"]) == "bench":
			_on_bench_pressed(int(press_target["key"]))
		elif String(press_target["where"]) == "board":
			_on_cell_clicked(int(press_target["key"]))
		# sell（商店区）的点击由商店按钮自行处理
	press_target = {}

## 卖价预估（与 MatchController.sell_unit 规则一致）。
func _sell_price(inst: UnitInstance) -> int:
	var cost: int = int(DataRegistry.units[inst.def_id]["cost"])
	if inst.star == 2:
		return maxi(3, 3 * cost - 1)
	elif inst.star >= 3:
		return maxi(9, 9 * cost - 4)
	return cost

## 完成一次拖拽落点。
func _do_drop(target: Dictionary) -> void:
	if target.is_empty() or drag_uid == "":
		return
	if String(target["where"]) == "sell":
		# 拖到商店区 = 出售
		var p: PlayerState = mc.players[0]
		if p.units.has(drag_uid):
			var price: int = _sell_price(p.units[drag_uid])
			var r: Dictionary = mc.sell_unit(0, drag_uid)
			_cmd(r)
			if bool(r.get("ok", false)):
				Sfx.play("sell", -4.0)
				_toast("已出售，+%d 金" % price)
		selected_uid = ""
		return
	if String(target["where"]) == "board":
		if Hex.row_of(int(target["key"])) < 4:
			_toast("只能部署在下方 3 行")
			return
		var mr: Dictionary = mc.move_unit(0, drag_uid, {"where": "board", "key": int(target["key"])})
		_cmd(mr)
		if bool(mr.get("ok", false)):
			prep_fx.append({"kind": "drop", "at": _cell_center(int(target["key"])), "born": Time.get_ticks_msec()})
			Sfx.play("drop", -8.0)
	else:
		var br: Dictionary = mc.move_unit(0, drag_uid, {"where": "bench", "key": int(target["key"])})
		_cmd(br)
		if bool(br.get("ok", false)):
			Sfx.play("drop", -8.0)
	selected_uid = ""

func _cancel_drag() -> void:
	if drag_active:
		drag_active = false
		drag_uid = ""
		drag_from = {}
		board_view.queue_redraw()

func _cell_at(pos: Vector2) -> int:
	var best: int = -1
	var best_d: float = HEX * 0.95
	for row: int in Hex.ROWS:
		for col: int in Hex.COLS:
			var k: int = Hex.key(col, row)
			var c: Vector2 = _cell_center(k)
			var d: float = c.distance_to(pos)
			if d < best_d:
				best_d = d
				best = k
	return best

func _cell_center(k: int) -> Vector2:
	return Hex.to_pixel(k, HEX) + Vector2(HEX, HEX) + Vector2(4, 4)

## 战斗单位的显示像素坐标（含镜像）。
func _cell_px(cell: int) -> Vector2:
	return _cell_center(_disp_cell(cell))

func _glyph(def_id: String) -> String:
	return String(GLYPH.get(def_id, "❔"))

## 星级专属色：1星银 / 2星金 / 3星紫，棋子描边与★行统一使用。
func _star_color(star: int) -> Color:
	if star >= 3:
		return Color("#c98aff")
	elif star == 2:
		return Color("#ffd766")
	return Color("#aab4c4")

## 皮肤立绘缓存：键 "皮肤/def_id"，值 ImageTexture（缺图缓存 null 避免反复磁盘探测）。
var _portrait_cache: Dictionary = {}

## 按当前皮肤加载棋子立绘：assets/portraits/<皮肤>/<def_id>.png，
## 绕过导入系统直读磁盘，缩到 160px 并圆形遮罩；经典图标皮肤或缺图返 null。
func _portrait(def_id: String) -> Texture2D:
	if Game.skin == "emoji":
		return null
	var key: String = Game.skin + "/" + def_id
	if _portrait_cache.has(key):
		return _portrait_cache[key]
	var path: String = ProjectSettings.globalize_path("res://assets/portraits/%s/%s.png" % [Game.skin, def_id])
	var tex: Texture2D = null
	if FileAccess.file_exists(path):
		var img: Image = _load_image_sniff(path)
		if img != null:
			img.convert(Image.FORMAT_RGBA8)
			if img.get_width() > 160:
				img.resize(160, 160, Image.INTERPOLATE_LANCZOS)
			_cutout_background(img)
			tex = ImageTexture.create_from_image(img)
	_portrait_cache[key] = tex
	return tex

## 按文件头嗅探真实格式解码（下载图扩展名可能与实际格式不符，如 .png 实为 JPEG）。
func _load_image_sniff(path: String) -> Image:
	var buf: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if buf.size() < 4:
		return null
	var img := Image.new()
	var err: int = ERR_INVALID_DATA
	if buf[0] == 0x89 and buf[1] == 0x50:
		err = img.load_png_from_buffer(buf)
	elif buf[0] == 0xFF and buf[1] == 0xD8:
		err = img.load_jpg_from_buffer(buf)
	elif buf[0] == 0x52 and buf[1] == 0x49 and buf.size() >= 12 and buf[8] == 0x57 and buf[9] == 0x45 and buf[10] == 0x42 and buf[11] == 0x50:
		err = img.load_webp_from_buffer(buf)
	return img if err == OK else null

## 抠图去背景：从图片四边向内 region-growing，剔除与边缘背景色相近的连通区域，
## 只留人物主体；靠角色描边/强对比阻断生长，最后对轮廓 1px 羽化。
func _cutout_background(img: Image) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	# 四角 3x3 均值作为背景参考色
	var refs: Array = []
	for cx: int in [1, w - 2]:
		for cy: int in [1, h - 2]:
			var acc: Vector3 = Vector3.ZERO
			for dy: int in range(-1, 2):
				for dx: int in range(-1, 2):
					var pc: Color = img.get_pixel(cx + dx, cy + dy)
					acc += Vector3(pc.r, pc.g, pc.b)
			refs.append(acc / 9.0)
	var near_bg := func(col: Color) -> bool:
		var v := Vector3(col.r, col.g, col.b)
		for rv: Variant in refs:
			if (v - (rv as Vector3)).length_squared() < 0.020:
				return true
		return false
	var removed: PackedByteArray = PackedByteArray()
	removed.resize(w * h)
	var queue: PackedInt32Array = PackedInt32Array()
	# 种子：四边上与背景参考色接近的像素
	for x: int in w:
		for y: int in [0, h - 1]:
			var i: int = y * w + x
			if removed[i] == 0 and near_bg.call(img.get_pixel(x, y)):
				removed[i] = 1
				queue.append(i)
	for y2: int in h:
		for x2: int in [0, w - 1]:
			var i2: int = y2 * w + x2
			if removed[i2] == 0 and near_bg.call(img.get_pixel(x2, y2)):
				removed[i2] = 1
				queue.append(i2)
	# 区域生长：邻像素与当前背景像素颜色连续，或本身接近背景参考色，则并入背景
	var head: int = 0
	while head < queue.size():
		var i3: int = queue[head]
		head += 1
		var px: int = i3 % w
		@warning_ignore("integer_division")
		var py: int = i3 / w
		var pcol: Color = img.get_pixel(px, py)
		var pv := Vector3(pcol.r, pcol.g, pcol.b)
		for off: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = px + off.x
			var ny: int = py + off.y
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var ni: int = ny * w + nx
			if removed[ni] == 1:
				continue
			var ncol: Color = img.get_pixel(nx, ny)
			var nv := Vector3(ncol.r, ncol.g, ncol.b)
			if (nv - pv).length_squared() < 0.0025 or near_bg.call(ncol):
				removed[ni] = 1
				queue.append(ni)
	# 背景置透明 + 保留区边缘 1px 羽化
	for yy: int in h:
		for xx: int in w:
			var ii: int = yy * w + xx
			var c0: Color = img.get_pixel(xx, yy)
			if removed[ii] == 1:
				c0.a = 0.0
				img.set_pixel(xx, yy, c0)
			else:
				var edge: bool = false
				for off2: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var ex: int = xx + off2.x
					var ey: int = yy + off2.y
					if ex >= 0 and ey >= 0 and ex < w and ey < h and removed[ey * w + ex] == 1:
						edge = true
						break
				if edge:
					c0.a *= 0.5
					img.set_pixel(xx, yy, c0)

## 精绘棋子 token：脚下费用色底座 + 立绘直贴（原图无遮罩、不被圆圈限制）；
## 缺图时回退经典圆形棋体（费用色棋体+星级同心环+emoji）。
## base：底座色（统一为费用色：1灰白/2绿/3蓝/4紫/5金）；flash：受击闪白强度 0~1。
func _draw_token(c: Vector2, base: Color, def_id: String, star: int, font: Font, alpha: float = 1.0, flash: float = 0.0) -> void:
	var r: float = HEX * 0.74
	# 脚下底座：费用色扁椭圆光环（稀有度一眼可辨）
	board_view.draw_set_transform(c + Vector2(0, r * 0.74), 0.0, Vector2(1.0, 0.36))
	board_view.draw_circle(Vector2.ZERO, r * 1.06, Color(base.r, base.g, base.b, 0.40 * alpha))
	board_view.draw_arc(Vector2.ZERO, r * 1.06, 0.0, TAU, 24, Color(base.r, base.g, base.b, 0.95 * alpha), 2.8)
	board_view.draw_set_transform_matrix(Transform2D())
	var cost: int = int(DataRegistry.units[def_id]["cost"]) if DataRegistry.units.has(def_id) else 1
	var ptex: Texture2D = _portrait(def_id)
	if ptex != null:
		# 立绘直贴：原图站在底座上，头部可越出格子，不画任何包围圆圈
		var pw: float = HEX * 0.94
		var prect: Rect2 = Rect2(c + Vector2(-pw, -pw * 1.12), Vector2(pw * 2.0, pw * 2.0))
		board_view.draw_texture_rect(ptex, prect, false, Color(1, 1, 1, alpha))
		if flash > 0.0:
			# 受击闪白：同一张图用超亮 modulate 叠画（透明区不受影响）
			board_view.draw_texture_rect(ptex, prect, false, Color(3.0, 3.0, 3.0, flash * alpha))
	else:
		# 经典圆形棋体（emoji 皮肤/缺图兑底）
		board_view.draw_circle(c + Vector2(1.0, 3.0), r, Color(0, 0, 0, 0.35 * alpha))
		var body: Color = _cost_color(cost).darkened(0.18)
		if flash > 0.0:
			body = body.lerp(Color.WHITE, flash)
		# 渐变棋体：同心圆近似顶部受光的径向渐变
		for i: int in 5:
			var t: float = float(i) / 4.0
			var cc: Color = body.darkened(0.34 * (1.0 - t)).lightened(0.20 * t)
			cc.a = alpha
			board_view.draw_circle(c + Vector2(0, -r * 0.10 * t), r * (1.0 - 0.13 * float(i)), cc)
		var rim_d: Color = body.darkened(0.5)
		rim_d.a = 0.9 * alpha
		board_view.draw_arc(c, r - 1.2, 0.0, TAU, 28, rim_d, 2.0)
		# 星级同心环：层数=星级，颜色 1星银/2星金/3星紫
		var ring: Color = _star_color(star)
		var ring_w: float = 2.0 + 0.4 * float(star - 1)
		for si: int in maxi(1, star):
			var rr: float = r + 0.4 + float(si) * 2.5
			var rc2: Color = ring
			rc2.a = alpha * (1.0 - 0.22 * float(si))
			board_view.draw_arc(c, rr, 0.0, TAU, 32, rc2, ring_w)
		board_view.draw_arc(c + Vector2(0, -r * 0.18), r * 0.62, -2.6, -0.5, 14, Color(1, 1, 1, 0.30 * alpha), 2.0)
		board_view.draw_string(font, c + Vector2(-HEX, 10), _glyph(def_id), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 28, Color(1, 1, 1, alpha))
	# 费用角标（左上）：费用色圆环 + 数字
	if DataRegistry.units.has(def_id):
		var bp: Vector2 = c + Vector2(-r * 0.92, -r * 0.78)
		var bc: Color = _cost_color(cost)
		bc.a = alpha
		board_view.draw_circle(bp, 7.5, Color(0.08, 0.10, 0.15, 0.88 * alpha))
		board_view.draw_arc(bp, 7.5, 0.0, TAU, 16, bc, 1.6)
		board_view.draw_string(font, bp + Vector2(-7, 4), str(cost), HORIZONTAL_ALIGNMENT_CENTER, 14, 10, bc)

## 名牌：半透明底衬 + 居中名字，提升深色棋盘上的可读性。
## 名牌：enemy=true 时底衬染红，与敌方红色调立绘呼应。
func _draw_nameplate(c: Vector2, text: String, font: Font, alpha: float = 1.0, enemy: bool = false) -> void:
	var w: float = minf(56.0, 10.0 * float(text.length()) + 8.0)
	var plate: Color = Color(0.34, 0.05, 0.08, 0.72 * alpha) if enemy else Color(0.04, 0.06, 0.10, 0.62 * alpha)
	board_view.draw_rect(Rect2(c + Vector2(-w * 0.5, HEX * 0.74 + 6), Vector2(w, 12)), plate)
	board_view.draw_string(font, c + Vector2(-HEX, HEX * 0.74 + 15), text, HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 10, Color(1, 1, 1, alpha))

func _on_cell_clicked(k: int) -> void:
	if phase_state != "prep":
		return
	if Hex.row_of(k) < 4:
		_toast("只能部署在下方 3 行")
		return
	var p: PlayerState = mc.players[0]
	var occupant: String = p.board.get(k, "")
	if selected_item_uid != "":
		if occupant != "":
			_cmd(mc.equip_item(0, selected_item_uid, occupant))
			selected_item_uid = ""
		else:
			_toast("该格没有单位")
		return
	if selected_uid != "":
		var mvr: Dictionary = mc.move_unit(0, selected_uid, {"where": "board", "key": k})
		_cmd(mvr)
		if bool(mvr.get("ok", false)):
			prep_fx.append({"kind": "drop", "at": _cell_center(k), "born": Time.get_ticks_msec()})
		selected_uid = ""
		return
	if occupant != "":
		selected_uid = occupant
		Sfx.play("select", -12.0)
		_refresh_all()

# ================================================================ 主循环

func _process(delta: float) -> void:
	if toast_time > 0.0:
		toast_time -= delta
		if toast_time <= 0.0:
			toast_label.text = ""
	match phase_state:
		"prep":
			prep_time_left -= delta
			if prep_time_left <= 0.0:
				_end_prep(true)
			board_view.queue_redraw()   # 部署区呼吸脉动/悬停高亮
		"battle":
			battle_tick += delta * PLAYBACK_TPS
			_advance_battle_events()
			for uv: Variant in bunits.keys():
				var bu: Dictionary = bunits[uv]
				bu["px"] = (bu["px"] as Vector2).lerp(bu["tx"] as Vector2, minf(1.0, delta * 9.0))
				bu["dhp"] = lerpf(float(bu["dhp"]), float(int(bu["hp"])), minf(1.0, delta * 6.0))
			board_view.queue_redraw()
			# 选中单位详情定时刷新（血量实时变化）
			if selected_battle_uid != "":
				battle_info_timer += delta
				if battle_info_timer >= 0.25:
					battle_info_timer = 0.0
					_refresh_right()
	# 右上角时间：对局总时长 + 当前阶段计时
	if phase_state != "gameover":
		match_elapsed += delta
	var sub: String = ""
	match phase_state:
		"prep":
			sub = "备战 %d秒" % maxi(0, int(ceil(prep_time_left)))
		"battle":
			sub = "⚔ %0.1f秒" % (battle_tick / 20.0)
		"result":
			sub = "结算"
		"gameover":
			sub = "终局"
	var tsec: int = int(match_elapsed)
	timer_label.text = "⏱ %02d:%02d · %s" % [int(tsec / 60.0), tsec % 60, sub]

# ================================================================ 弹窗

var human_is_b: bool = false
var directive_prompted: int = -1

func _clear_popup() -> void:
	for c: Node in popup_layer.get_children():
		c.queue_free()
	popup_layer.visible = false

## 通用三选一弹窗。entries: [{id, name, desc}]；on_pick(id)。
func _show_choice(title: String, entries: Array, on_pick: Callable, reroll_cb: Callable = Callable()) -> void:
	for c: Node in popup_layer.get_children():
		c.queue_free()
	popup_layer.visible = true
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	popup_layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.position = Vector2(360, 120)
	panel.custom_minimum_size = Vector2(560, 0)
	popup_layer.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var tl := Label.new()
	tl.text = title
	tl.add_theme_font_size_override("font_size", 22)
	tl.add_theme_color_override("font_color", Color("#e8c96a"))
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tl)
	for ev: Variant in entries:
		var e: Dictionary = ev
		var btn := Button.new()
		btn.text = String(e["name"])
		btn.custom_minimum_size = Vector2(0, 36)
		btn.add_theme_font_size_override("font_size", 16)
		btn.pressed.connect(func() -> void: on_pick.call(String(e["id"])))
		box.add_child(btn)
		var dl := Label.new()
		dl.text = String(e.get("desc", ""))
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.add_theme_font_size_override("font_size", 13)
		dl.add_theme_color_override("font_color", Color("#9aa3b6"))
		box.add_child(dl)
	if reroll_cb.is_valid():
		var rb := Button.new()
		rb.text = "🎲 重掷选项（每回合一次）"
		rb.pressed.connect(reroll_cb)
		box.add_child(rb)

## 信息 + 单按钮弹窗。
func _show_result_popup(title: String, body: String, btn_text: String, cb: Callable) -> void:
	for c: Node in popup_layer.get_children():
		c.queue_free()
	popup_layer.visible = true
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	popup_layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.position = Vector2(360, 130)
	panel.custom_minimum_size = Vector2(560, 0)
	popup_layer.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var tl := Label.new()
	tl.text = title
	tl.add_theme_font_size_override("font_size", 24)
	tl.add_theme_color_override("font_color", Color("#e8c96a"))
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tl)
	var bl := RichTextLabel.new()
	bl.bbcode_enabled = true
	bl.fit_content = true
	bl.custom_minimum_size = Vector2(540, 0)
	bl.add_theme_font_size_override("normal_font_size", 15)
	bl.text = body
	box.add_child(bl)
	var btn := Button.new()
	btn.text = btn_text
	btn.custom_minimum_size = Vector2(0, 40)
	btn.pressed.connect(cb)
	box.add_child(btn)

func _show_contract_popup() -> void:
	var entries: Array = []
	for cid: Variant in mc.contract_options[0]:
		for c: Dictionary in DataRegistry.contracts:
			if c["id"] == cid:
				entries.append({"id": c["id"], "name": String(c["name"]), "desc": String(c["desc"])})
	_show_choice("赛前契约 · 三选一", entries, func(id: String) -> void:
		_cmd(mc.select_contract(0, id))
		_clear_popup()
		_start_round())

func _maybe_show_choices() -> void:
	if phase_state != "prep":
		return
	if mc.core_options.has(0):
		var entries: Array = []
		for cid: Variant in mc.core_options[0]:
			var cdef: Dictionary = DataRegistry.cores[cid]
			entries.append({"id": cid, "name": String(cdef["name"]), "desc": String(cdef["desc"])})
		var reroll_cb: Callable = Callable()
		if not mc.core_reroll_used.get(0, false):
			reroll_cb = func() -> void:
				_cmd(mc.reroll_core_options(0))
				_maybe_show_choices()
		_show_choice("阵核强化 · 三选一", entries, func(id: String) -> void:
			_cmd(mc.select_core(0, id))
			_clear_popup()
			_maybe_show_choices(), reroll_cb)
		return
	if mc.item_options.has(0):
		var entries2: Array = []
		for iid: Variant in mc.item_options[0]:
			var idef: Dictionary = DataRegistry.items[iid]
			entries2.append({"id": iid, "name": String(idef["name"]), "desc": String(idef["desc"])})
		_show_choice("装备补给 · 三选一", entries2, func(id: String) -> void:
			_cmd(mc.select_item(0, id))
			_clear_popup()
			_maybe_show_choices())
		return
	if mc.is_finale() and directive_prompted != mc.round_index:
		directive_prompted = mc.round_index
		var entries3: Array = []
		for d: Dictionary in DataRegistry.directives:
			entries3.append({"id": d["id"], "name": String(d["name"]), "desc": String(d["desc"])})
		entries3.append({"id": "", "name": "不使用调令", "desc": "本回合不启用任何战术调令。"})
		_show_choice("终局调令（本回合生效）", entries3, func(id: String) -> void:
			if id != "":
				_cmd(mc.select_directive(0, id))
			_clear_popup())

# ================================================================ 回合流程

func _start_round() -> void:
	mc.begin_round()
	for p: PlayerState in mc.players:
		if not p.is_human and not p.eliminated:
			Bot.play_preparation(mc, p.player_id)
	phase_state = "prep"
	prep_time_left = float(mc.prep_seconds())
	MatchLog.log_event("准备", "回合%d 倒计时%d秒" % [mc.round_index, int(prep_time_left)])
	Sfx.play_music("calm")
	selected_uid = ""
	selected_item_uid = ""
	selected_battle_uid = ""
	selected_shop_slot = -1
	skip_btn.visible = false
	ready_btn.disabled = false
	_refresh_all()
	_maybe_show_choices()

func _end_prep(forced: bool = false) -> void:
	if phase_state != "prep":
		return
	if not forced and mc.players[0].board.is_empty():
		_toast("先把棋子拖到下方棋盘再准备完成！")
		return
	# 人类未处理的三选一自动取第一项
	if mc.core_options.has(0):
		mc.select_core(0, String((mc.core_options[0] as Array)[0]))
	if mc.item_options.has(0):
		mc.select_item(0, String((mc.item_options[0] as Array)[0]))
	_clear_popup()
	ready_btn.disabled = true
	MatchLog.log_event("备战结束", "回合%d %s" % [mc.round_index, "倒计时耗尽" if forced else "手动准备完成"])
	mc.make_pairings()
	mc.run_battles(0)
	human_report = {}
	for report: Dictionary in mc.battle_reports:
		if int(report["a_pid"]) == 0 or (not bool(report["is_ghost"]) and int(report["b_pid"]) == 0):
			human_report = report
			break
	if human_report.is_empty():
		_battle_finished()
		return
	human_is_b = int(human_report["b_pid"]) == 0 and not bool(human_report["is_ghost"])
	var opp_pid: int = int(human_report["a_pid"]) if human_is_b else int(human_report["b_pid"])
	banner_text = "⚔ VS " + mc.players[opp_pid].display_name + ("（幽灵）" if bool(human_report["is_ghost"]) else "")
	battle_events = human_report.get("events", [])
	bunits.clear()
	dmg_floats.clear()
	battle_fx.clear()
	battle_tick = 0.0
	event_index = 0
	selected_battle_uid = ""
	phase_state = "battle"
	skip_btn.visible = true
	Sfx.play("battle_start", -3.0)
	Sfx.play_music("battle")
	_toast("⚔ 战斗开始！")
	_refresh_all()

func _advance_battle_events() -> void:
	while event_index < battle_events.size():
		var ev: Dictionary = battle_events[event_index]
		if float(int(ev["t"])) > battle_tick:
			break
		event_index += 1
		if String(ev["type"]) == "end":
			_battle_finished()
			return
		_apply_event(ev)
	# 清理过期飘字
	var keep: Array = []
	for fv: Variant in dmg_floats:
		if battle_tick - float((fv as Dictionary)["born"]) < 24.0:
			keep.append(fv)
	dmg_floats = keep
	var keep_fx: Array = []
	for xv: Variant in battle_fx:
		var fxd: Dictionary = xv
		if battle_tick - float(fxd["born"]) < float(fxd.get("life", 10.0)):
			keep_fx.append(xv)
	battle_fx = keep_fx
	if event_index >= battle_events.size() and phase_state == "battle":
		_battle_finished()

func _apply_event(ev: Dictionary) -> void:
	var t: String = String(ev["type"])
	# 快进（battle_tick=1e9）时不发音效
	var audible: bool = battle_tick < 1e8
	match t:
		"spawn":
			bunits[ev["uid"]] = {
				"cell": int(ev["cell"]), "side": int(ev["side"]), "hp": int(ev["hp"]),
				"max_hp": int(ev["max_hp"]), "name": String(ev["name"]), "star": int(ev["star"]),
				"ace": bool(ev.get("ace", false)), "alive": true, "def_id": String(ev.get("def_id", "")),
				"px": _cell_px(int(ev["cell"])), "tx": _cell_px(int(ev["cell"])),
				"flash": -1000.0, "died": -1000.0,
				"dhp": float(int(ev["hp"])), "shield_until": -1000.0,
				# 入场登场：按格子错开时机，从上方落下 + 淡入（快进时不播）
				"born": (battle_tick + float(int(ev["cell"]) % 5) * 1.4) if audible else -1000.0,
			}
			if bool(ev.get("revived", false)):
				_add_float(int(ev["cell"]), "复活！", Color("#ffe08a"))
				battle_fx.append({"kind": "ring", "at": _cell_px(int(ev["cell"])), "born": battle_tick})
		"move":
			if bunits.has(ev["uid"]):
				var bm: Dictionary = bunits[ev["uid"]]
				bm["cell"] = int(ev["to"])
				bm["tx"] = _cell_px(int(ev["to"]))
		"attack":
			if bunits.has(ev["uid"]) and bunits.has(ev["target"]):
				var atk: Dictionary = bunits[ev["uid"]]
				var tgt: Dictionary = bunits[ev["target"]]
				var from: Vector2 = atk["tx"]
				var to: Vector2 = tgt["tx"]
				var crit: bool = bool(ev.get("crit", false))
				var dist: float = from.distance_to(to)
				if dist > HEX * 1.9:
					# 远程：飞行弹丸
					battle_fx.append({"kind": "proj", "from": from, "to": to, "born": battle_tick, "crit": crit, "life": maxf(4.0, dist / HEX * 2.0)})
					if audible:
						Sfx.play("proj", -10.0)
				elif dist > 1.0:
					# 近战：冲刺 + 挥砍弧光
					atk["px"] = (atk["px"] as Vector2) + (to - from).normalized() * 9.0
					battle_fx.append({"kind": "slash", "at": to, "dir": (to - from).angle(), "born": battle_tick, "crit": crit, "life": 6.0})
					if audible:
						Sfx.play("slash", -10.0)
		"damage":
			if bunits.has(ev["uid"]):
				var b: Dictionary = bunits[ev["uid"]]
				b["hp"] = int(ev["hp"])
				b["flash"] = battle_tick
				var amount: int = int(ev["amount"])
				battle_fx.append({"kind": "hit", "at": b["tx"], "born": battle_tick, "life": 8.0})
				if audible:
					Sfx.play("crit" if amount >= 70 else "hit", -9.0)
				var col: Color = Color("#c08aff") if String(ev.get("dtype", "")) == "magic" else Color("#ff7a6a")
				_add_float(int(b["cell"]), "-%d" % amount, col, amount >= 70)
		"heal":
			if bunits.has(ev["uid"]):
				var b2: Dictionary = bunits[ev["uid"]]
				b2["hp"] = int(ev["hp"])
				battle_fx.append({"kind": "heal", "at": b2["tx"], "born": battle_tick, "life": 12.0})
				if audible:
					Sfx.play("heal", -10.0)
				_add_float(int(b2["cell"]), "+%d" % int(ev["amount"]), Color("#7ce07c"))
		"shield":
			if bunits.has(ev["uid"]):
				var bs: Dictionary = bunits[ev["uid"]]
				bs["shield_until"] = battle_tick + 40.0
				battle_fx.append({"kind": "shieldfx", "at": bs["tx"], "born": battle_tick, "life": 10.0})
				if audible:
					Sfx.play("shield", -11.0)
				_add_float(int(bs["cell"]), "盾%d" % int(ev["amount"]), Color("#7ab8ff"))
		"cast":
			if bunits.has(ev["uid"]):
				var bc: Dictionary = bunits[ev["uid"]]
				_add_float(int(bc["cell"]), "✦" + String(ev.get("skill", "")), Color("#ffd766"))
				battle_fx.append({"kind": "ring", "at": bc["tx"], "born": battle_tick})
				if audible:
					Sfx.play("cast", -10.0)
		"death":
			if not bool(ev.get("revive", false)) and bunits.has(ev["uid"]):
				var bd: Dictionary = bunits[ev["uid"]]
				bd["alive"] = false
				bd["died"] = battle_tick
				battle_fx.append({"kind": "burst", "at": bd["tx"], "born": battle_tick, "life": 14.0})
				if audible:
					Sfx.play("death", -9.0)

func _add_float(cell: int, text: String, color: Color, big: bool = false) -> void:
	dmg_floats.append({"cell": cell, "text": text, "color": color, "born": battle_tick, "big": big})
	if dmg_floats.size() > 40:
		dmg_floats.pop_front()

func _skip_battle() -> void:
	if phase_state != "battle":
		return
	battle_tick = 1e9
	_advance_battle_events()

func _battle_finished() -> void:
	if phase_state == "result" or phase_state == "gameover":
		return
	phase_state = "result"
	MatchLog.log_event("回放结束", "回合%d 战斗播放完毕" % mc.round_index)
	skip_btn.visible = false
	Sfx.play_music("calm")
	dmg_floats.clear()
	battle_fx.clear()
	for uv: Variant in bunits.keys():
		bunits[uv]["px"] = bunits[uv]["tx"]
	_refresh_all()
	var human_last: Dictionary = mc.last_results.get(0, {})
	var title: String = "回合结束"
	if not human_last.is_empty():
		if bool(human_last.get("win", false)):
			title = "🏆 胜利！"
			Sfx.play("win", -5.0)
		else:
			var dmg: int = int(human_last.get("dmg", 0))
			title = "💔 失败（-%d 血）" % dmg if dmg > 0 else "🤝 平局"
			if dmg > 0:
				Sfx.play("lose", -5.0)
	var lines: Array[String] = []
	for report: Dictionary in mc.battle_reports:
		var pa: PlayerState = mc.players[int(report["a_pid"])]
		var pb: PlayerState = mc.players[int(report["b_pid"])]
		var bn: String = pb.display_name + ("（幽灵）" if bool(report["is_ghost"]) else "")
		var w: int = int(report["winner"])
		var verdict: String = "平局"
		if w == 0:
			verdict = pa.display_name + " 胜"
		elif w == 1:
			verdict = bn + " 胜"
		var mark: String = "[color=#8fd0ff]▶ [/color]" if int(report["a_pid"]) == 0 or int(report["b_pid"]) == 0 else ""
		lines.append("%s%s vs %s  —  %s（存活 %d : %d）" % [mark, pa.display_name, bn, verdict, (report["survivors_a"] as Array).size(), (report["survivors_b"] as Array).size()])
	var body: String = "\n".join(lines)
	# 每棋子伤害/承伤统计 → 写入右侧常驻面板，保留到下一回合战斗结束时刷新
	var ustats: Array = human_report.get("unit_stats", []) if not human_report.is_empty() else []
	if not ustats.is_empty():
		var my_side: int = 1 if human_is_b else 0
		var mine: Array = []
		var theirs: Array = []
		for sv: Variant in ustats:
			var s: Dictionary = sv
			(mine if int(s["side"]) == my_side else theirs).append(s)
		var by_dealt := func(x: Variant, y: Variant) -> bool:
			return int((x as Dictionary)["dealt"]) > int((y as Dictionary)["dealt"])
		mine.sort_custom(by_dealt)
		theirs.sort_custom(by_dealt)
		battle_stats_label.text = "[color=#e8c96a]— 第 %d 回合伤害统计（⚔造成 / 🛡承受）—[/color]\n%s\n%s" % [
			mc.round_index, _stats_lines("我方", mine), _stats_lines("敌方", theirs)]
	var hp_line: String = "\n\n[color=#e8c96a]你的血量：%d[/color]" % mc.players[0].health
	if mc.players[0].eliminated:
		hp_line += "  [color=#e06060]你已被淘汰[/color]"
	body += hp_line
	if mc.is_game_over():
		_show_result_popup(title, body, "查看最终排名 🏁", func() -> void:
			_clear_popup()
			_show_gameover())
	elif mc.players[0].eliminated:
		_show_result_popup(title, body, "快进至比赛结束 ⏩", func() -> void:
			_clear_popup()
			_fast_forward())
	else:
		_show_result_popup(title, body, "进入下一回合 ▶", func() -> void:
			_clear_popup()
			_start_round())

## 伤害统计段落：每行「形象 名字星级 ⚔造成 🛡承受」，阵亡附 💀。
func _stats_lines(side_name: String, arr: Array) -> String:
	var out: Array[String] = ["[b]%s[/b]" % side_name]
	for sv: Variant in arr:
		var s: Dictionary = sv
		var dead: String = "" if bool(s["alive"]) else " 💀"
		out.append("%s %s%s%s  ⚔%d  🛡%d" % [_glyph(String(s["def_id"])), String(s["name"]), "★".repeat(int(s["star"])), dead, int(s["dealt"]), int(s["taken"])])
	return "\n".join(out)

func _fast_forward() -> void:
	var safety: int = 0
	while not mc.is_game_over() and safety < 60:
		safety += 1
		mc.begin_round()
		for p: PlayerState in mc.players:
			if not p.is_human and not p.eliminated:
				Bot.play_preparation(mc, p.player_id)
		mc.make_pairings()
		mc.run_battles(-1)
	_show_gameover()

func _show_gameover() -> void:
	phase_state = "gameover"
	_refresh_all()
	var lines: Array[String] = []
	var medals: Array[String] = ["🥇", "🥈", "🥉", "4.", "5.", "6."]
	for i: int in mc.rankings.size():
		var p: PlayerState = mc.players[int(mc.rankings[i])]
		var tag: String = " [color=#8fd0ff]（你）[/color]" if p.is_human else ""
		lines.append("%s %s%s" % [medals[mini(i, 5)], p.display_name, tag])
	var human_rank: int = mc.rankings.find(0) + 1
	var title: String = "🏆 冠军！" if human_rank == 1 else "比赛结束 · 第 %d 名" % human_rank
	_show_result_popup(title, "\n".join(lines), "返回主菜单", func() -> void:
		Game.to_menu())

# ================================================================ 棋盘绘制

func _disp_cell(k: int) -> int:
	return Hex.mirror(k) if human_is_b else k

func _on_board_draw() -> void:
	var font: Font = ThemeDB.fallback_font
	# 棋盘格
	for row: int in Hex.ROWS:
		for col: int in Hex.COLS:
			var k: int = Hex.key(col, row)
			var c: Vector2 = _cell_center(k)
			var pts: PackedVector2Array = PackedVector2Array()
			for i: int in 6:
				var ang: float = deg_to_rad(60.0 * float(i) - 30.0)
				pts.append(c + Vector2(cos(ang), sin(ang)) * (HEX - 1.5))
			var fill: Color = Color("#232a38")
			if phase_state == "prep" and row >= 4:
				fill = Color("#2b3446")
			board_view.draw_colored_polygon(pts, fill)
			pts.append(pts[0])
			board_view.draw_polyline(pts, Color("#3a4358"), 1.5)
	if phase_state == "battle" or phase_state == "result":
		_draw_battle_units(font)
	else:
		_draw_prep_units(font)
	# 备战最后 5 秒：棋盘中央大字倒计时（逐秒放大淡出）
	if phase_state == "prep" and prep_time_left <= 5.0 and prep_time_left > 0.0:
		var sec: int = int(ceil(prep_time_left))
		var frac: float = prep_time_left - floor(prep_time_left)
		var fs2: int = int(52.0 + 26.0 * frac)
		var ca: float = 0.35 + 0.55 * frac
		board_view.draw_string(font, Vector2(0, 208.0 + float(fs2) * 0.35), str(sec), HORIZONTAL_ALIGNMENT_CENTER, board_view.size.x, fs2, Color(1.0, 0.42, 0.32, ca))

func _draw_prep_units(font: Font) -> void:
	if mc == null:
		return
	var p: PlayerState = mc.players[0]
	if drag_active or selected_uid != "":
		# 部署区呼吸脉动绿圈
		var pulse: float = 0.32 + 0.18 * sin(float(Time.get_ticks_msec()) / 280.0)
		for row2: int in range(4, Hex.ROWS):
			for col2: int in Hex.COLS:
				var hc: Vector2 = _cell_center(Hex.key(col2, row2))
				board_view.draw_arc(hc, HEX * 0.66, 0.0, TAU, 24, Color(0.5, 0.9, 0.6, pulse), 1.5)
	# 悬停格高亮（仅可部署区）
	if hover_cell >= 0 and Hex.row_of(hover_cell) >= 4:
		board_view.draw_arc(_cell_center(hover_cell), HEX * 0.82, 0.0, TAU, 24, Color(1.0, 0.95, 0.6, 0.55), 2.0)
	for kv: Variant in p.board.keys():
		var k: int = int(kv)
		var uid: String = p.board[k]
		if not p.units.has(uid):
			continue
		var inst: UnitInstance = p.units[uid]
		var udef: Dictionary = DataRegistry.units[inst.def_id]
		var c: Vector2 = _cell_center(k)
		# 待机呼吸浮动：每棋子相位错开的轻微上下浮动
		c += Vector2(0, sin(float(Time.get_ticks_msec()) / 420.0 + float(k) * 0.9) * 1.6)
		var col: Color = _cost_color(int(udef["cost"]))
		if uid == selected_uid:
			# 选中圈呼吸脉动
			var sp: float = sin(float(Time.get_ticks_msec()) / 170.0)
			board_view.draw_arc(c, HEX * (0.90 + 0.03 * sp), 0.0, TAU, 24, Color(1.0, 0.88, 0.54, 0.8 + 0.2 * sp), 2.5)
		_draw_token(c, col, inst.def_id, inst.star, font)
		if uid == p.ace_unit_uid:
			board_view.draw_string(font, c + Vector2(-6, -HEX * 0.72), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#ffd700"))
		board_view.draw_string(font, c + Vector2(-HEX, HEX * 0.72 + 3), "★".repeat(inst.star), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 9, _star_color(inst.star))
		_draw_nameplate(c, String(udef["name"]), font)
	# 拖拽中的棋子跟随光标
	if drag_active and drag_uid != "" and p.units.has(drag_uid):
		var ginst: UnitInstance = p.units[drag_uid]
		var gid: String = ginst.def_id
		var gdef: Dictionary = DataRegistry.units[gid]
		var gpos: Vector2 = drag_pos - board_view.global_position
		var gcol: Color = _cost_color(int(gdef["cost"]))
		_draw_token(gpos, gcol, gid, ginst.star, font, 0.88)
		board_view.draw_arc(gpos, HEX * 0.62, 0.0, TAU, 24, Color.WHITE, 2.0)
		_draw_nameplate(gpos, String(gdef["name"]), font, 0.9)
	_draw_prep_fx(font)

## 备战/升星特效（实时毫秒驱动）：落子尘圈、升星爆闪。备战与战斗画面均渲染。
func _draw_prep_fx(font: Font) -> void:
	var now: float = float(Time.get_ticks_msec())
	var keep: Array = []
	for xv: Variant in prep_fx:
		var fx: Dictionary = xv
		var kind: String = String(fx["kind"])
		var life: float = 0.45 if kind == "drop" else 0.9
		var t: float = (now - float(fx["born"])) / 1000.0 / life
		if t >= 1.0:
			continue
		keep.append(xv)
		var at: Vector2 = fx["at"]
		if kind == "drop":
			# 落子尘圈：扩张淡出 + 六向尘点
			var dc: Color = Color(0.92, 0.86, 0.62, (1.0 - t) * 0.7)
			board_view.draw_arc(at, HEX * (0.5 + t * 0.55), 0.0, TAU, 24, dc, 2.6 * (1.0 - t) + 0.4)
			for i: int in 6:
				var ang: float = TAU * float(i) / 6.0 + 0.4
				board_view.draw_circle(at + Vector2(cos(ang), sin(ang)) * HEX * (0.42 + t * 0.72), 2.2 * (1.0 - t), dc)
		else:
			# 升星爆闪：星级色光环 + 放射光线 + 上升 ★UP!
			var sc: Color = _star_color(int(fx.get("star", 2)))
			sc.a = 1.0 - t
			board_view.draw_arc(at, HEX * (0.3 + t * 1.05), 0.0, TAU, 28, sc, 3.0 * (1.0 - t) + 0.5)
			for i2: int in 8:
				var ang2: float = TAU * float(i2) / 8.0 + t * 1.4
				var d2: Vector2 = Vector2(cos(ang2), sin(ang2))
				board_view.draw_line(at + d2 * HEX * (0.32 + t * 0.9), at + d2 * HEX * (0.55 + t * 1.15), sc, 2.0)
			board_view.draw_string(font, at + Vector2(-30, -HEX * (0.55 + t * 0.85)), "★UP!", HORIZONTAL_ALIGNMENT_CENTER, 60, 15, sc)
	prep_fx = keep

func _draw_battle_units(font: Font) -> void:
	# 特效：弹丸/挥砍/火花/治疗/光环（画在棋子下层）
	for xv: Variant in battle_fx:
		var fx: Dictionary = xv
		var fx_age: float = battle_tick - float(fx["born"])
		var life: float = float(fx.get("life", 10.0))
		var fade: float = clampf(1.0 - fx_age / life, 0.0, 1.0)
		if fade <= 0.0:
			continue
		var crit: bool = bool(fx.get("crit", false))
		match String(fx["kind"]):
			"proj":
				# 飞行弹丸：抛物线弧高 + 当前位置 + 拖尾 + 外光晕
				var t: float = clampf(fx_age / life, 0.0, 1.0)
				var from: Vector2 = fx["from"]
				var to: Vector2 = fx["to"]
				var arc_h: float = minf(24.0, from.distance_to(to) * 0.16)
				var pos: Vector2 = from.lerp(to, t) + Vector2(0, -sin(t * PI) * arc_h)
				var t2: float = maxf(0.0, t - 0.22)
				var tail: Vector2 = from.lerp(to, t2) + Vector2(0, -sin(t2 * PI) * arc_h)
				var pc: Color = Color("#ffd766") if crit else Color("#cfe8ff")
				board_view.draw_line(tail, pos, Color(pc.r, pc.g, pc.b, 0.5), 2.0 if crit else 1.2, true)
				board_view.draw_circle(pos, 8.0 if crit else 6.0, Color(pc.r, pc.g, pc.b, 0.22))
				board_view.draw_circle(pos, 5.0 if crit else 3.4, pc)
			"slash":
				# 挥砍弧光：面向攻击方向的短弧扩张
				var dir: float = float(fx["dir"])
				var sc: Color = Color("#ffd766") if crit else Color(1, 1, 1, 1)
				sc.a = fade * 0.9
				board_view.draw_arc(fx["at"], HEX * (0.42 + fx_age * 0.06), dir - 0.75, dir + 0.75, 12, sc, 3.0 if crit else 2.0)
			"hit":
				# 受击火花：6 向放射短线
				var hc2: Color = Color("#ffb060")
				hc2.a = fade
				for i: int in 6:
					var ang: float = TAU * float(i) / 6.0 + 0.5
					var d: Vector2 = Vector2(cos(ang), sin(ang))
					var at: Vector2 = fx["at"]
					board_view.draw_line(at + d * (4.0 + fx_age * 2.2), at + d * (9.0 + fx_age * 3.0), hc2, 1.5)
			"heal":
				# 治疗：上升的绿色光圈 + 上升光点
				var gc: Color = Color("#7ce07c")
				gc.a = fade * 0.8
				board_view.draw_arc((fx["at"] as Vector2) + Vector2(0, -fx_age * 1.4), HEX * 0.4, 0.0, TAU, 20, gc, 1.8)
				for i5: int in 3:
					var hx: float = sin(float(i5) * 2.1 + fx_age * 0.6) * 7.0 + float(i5 - 1) * 8.0
					board_view.draw_circle((fx["at"] as Vector2) + Vector2(hx, -fx_age * (1.8 + 0.5 * float(i5))), 1.8, gc)
			"burst":
				# 死亡爆散：放射粒子带重力下坠
				var bc3: Color = Color("#ff9a7a")
				bc3.a = fade
				for i3: int in 10:
					var ang3: float = TAU * float(i3) / 10.0 + 0.35
					var spd: float = 2.2 + 1.3 * float(i3 % 3)
					var pp: Vector2 = (fx["at"] as Vector2) + Vector2(cos(ang3), sin(ang3)) * spd * fx_age + Vector2(0, 0.10 * fx_age * fx_age)
					board_view.draw_circle(pp, 2.6 * fade + 0.6, bc3)
			"shieldfx":
				# 护盾展开：蓝色六边形光罩扩张
				var shc: Color = Color(0.48, 0.72, 1.0, fade * 0.85)
				var rr: float = HEX * (0.55 + fx_age * 0.045)
				var pts2: PackedVector2Array = PackedVector2Array()
				for i4: int in 6:
					var a6: float = deg_to_rad(60.0 * float(i4) - 30.0)
					pts2.append((fx["at"] as Vector2) + Vector2(cos(a6), sin(a6)) * rr)
				pts2.append(pts2[0])
				board_view.draw_polyline(pts2, shc, 2.2)
			_:
				# 施法/复活光环：金色扩张
				var rc: Color = Color("#ffd766")
				rc.a = fade * 0.8
				board_view.draw_arc(fx["at"], HEX * (0.4 + fx_age * 0.14), 0.0, TAU, 28, rc, 2.0)
	for uv: Variant in bunits.keys():
		var b: Dictionary = bunits[uv]
		var dead_age: float = battle_tick - float(b["died"])
		var alive: bool = bool(b["alive"])
		if not alive and dead_age >= 10.0:
			continue
		var ally: bool = (int(b["side"]) == 0) != human_is_b
		# 领地感：所在格铺阵营色半透明六边形底（不碰立绘本身，敌红我蓝）
		if alive:
			var cc: Vector2 = b["tx"]
			var upts: PackedVector2Array = PackedVector2Array()
			for i0: int in 6:
				var ua: float = deg_to_rad(60.0 * float(i0) - 30.0)
				upts.append(cc + Vector2(cos(ua), sin(ua)) * (HEX - 2.5))
			board_view.draw_colored_polygon(upts, Color(0.32, 0.55, 0.95, 0.15) if ally else Color(0.90, 0.26, 0.20, 0.18))
		var c: Vector2 = b["px"]
		# 入场登场：从上方落下 + 淡入（born 按格子错开，形成波浪式入场）
		var ent: float = clampf((battle_tick - float(b.get("born", -1000.0))) / 8.0, 0.0, 1.0)
		var ent_a: float = 0.25 + 0.75 * ent
		if ent < 1.0:
			c += Vector2(0, -(1.0 - ent) * (1.0 - ent) * 30.0)
		# 底座统一费用色（敌我区分交给格子染色/旗标/名牌/血条）
		var col: Color = _cost_color(int((DataRegistry.units.get(String(b["def_id"]), {}) as Dictionary).get("cost", 1)))
		if not alive:
			# 死亡收缩淡出
			var da: float = clampf(1.0 - dead_age / 10.0, 0.0, 1.0)
			var gray: Color = Color(0.45, 0.45, 0.5, da * 0.7)
			board_view.draw_circle(c, HEX * 0.7 * (0.55 + 0.45 * da), gray)
			board_view.draw_string(font, c + Vector2(-HEX, 9), "💀", HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 26, Color(1, 1, 1, da))
			continue
		# 受击闪白（传入 token 棋体）
		var flash_f: float = 0.75 if battle_tick - float(b["flash"]) < 3.0 else 0.0
		if String(uv) == selected_battle_uid:
			var sp2: float = sin(float(Time.get_ticks_msec()) / 170.0)
			board_view.draw_arc(c, HEX * (0.92 + 0.03 * sp2), 0.0, TAU, 24, Color(1.0, 0.88, 0.54, 0.8 + 0.2 * sp2), 2.5)
		_draw_token(c, col, String(b["def_id"]), int(b["star"]), font, ent_a, flash_f)
		# 护盾蓝色光环
		if battle_tick < float(b["shield_until"]):
			board_view.draw_arc(c, HEX * 0.86, 0.0, TAU, 24, Color(0.48, 0.72, 1.0, 0.75), 2.5)
		if bool(b["ace"]):
			board_view.draw_string(font, c + Vector2(HEX * 0.4, -HEX * 0.5), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#ffd700"))
		# 血条（带延迟损血残影）
		var ratio: float = clampf(float(b["hp"]) / maxf(1.0, float(b["max_hp"])), 0.0, 1.0)
		var ratio_d: float = clampf(float(b["dhp"]) / maxf(1.0, float(b["max_hp"])), 0.0, 1.0)
		var bar_pos: Vector2 = c + Vector2(-17, -HEX * 0.74 - 7)
		board_view.draw_rect(Rect2(bar_pos, Vector2(34, 4)), Color(0, 0, 0, 0.6))
		if ratio_d > ratio:
			board_view.draw_rect(Rect2(bar_pos, Vector2(34.0 * ratio_d, 4)), Color("#e05050"))
		board_view.draw_rect(Rect2(bar_pos, Vector2(34.0 * ratio, 4)), Color("#66d96a") if ally else Color("#e0b050"))
		# 敌我旗标：血条左侧小三角，己方蓝▲ / 敌方红▼
		var mk: Vector2 = bar_pos + Vector2(-6.0, 2.0)
		if ally:
			board_view.draw_colored_polygon(PackedVector2Array([mk + Vector2(0, -4.5), mk + Vector2(4.2, 2.5), mk + Vector2(-4.2, 2.5)]), Color(0.38, 0.65, 1.0, 0.95))
		else:
			board_view.draw_colored_polygon(PackedVector2Array([mk + Vector2(0, 4.5), mk + Vector2(4.2, -2.5), mk + Vector2(-4.2, -2.5)]), Color(0.95, 0.30, 0.24, 0.95))
		board_view.draw_string(font, c + Vector2(-HEX, HEX * 0.72 + 4), "★".repeat(int(b["star"])), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 9, _star_color(int(b["star"])))
		_draw_nameplate(c, String(b["name"]), font, 1.0, not ally)
	# 飘字
	for fv: Variant in dmg_floats:
		var f: Dictionary = fv
		var age: float = battle_tick - float(f["born"])
		var pos: Vector2 = _cell_center(_disp_cell(int(f["cell"]))) + Vector2(0, -HEX * 0.8 - age * 0.9)
		var a: float = clampf(1.0 - age / 24.0, 0.0, 1.0)
		var col2: Color = f["color"]
		col2.a = a
		var fs: int = 17 if bool(f.get("big", false)) else 13
		board_view.draw_string(font, pos + Vector2(-30, 0), String(f["text"]), HORIZONTAL_ALIGNMENT_CENTER, 60, fs, col2)
	# 开战 VS 横幅（居中半透明背景条，持续约 3 秒后淡出）
	if phase_state == "battle" and battle_tick < 70.0 and banner_text != "":
		var ba: float = clampf(1.0 - (battle_tick - 55.0) / 15.0, 0.0, 1.0)
		var by: float = 208.0
		var bw: float = board_view.size.x
		board_view.draw_rect(Rect2(0, by - 22, bw, 40), Color(0, 0, 0, 0.5 * ba))
		board_view.draw_rect(Rect2(0, by - 22, bw, 2), Color(1.0, 0.85, 0.4, ba))
		board_view.draw_rect(Rect2(0, by + 16, bw, 2), Color(1.0, 0.85, 0.4, ba))
		board_view.draw_string(font, Vector2(0, by + 8), banner_text, HORIZONTAL_ALIGNMENT_CENTER, bw, 26, Color(1.0, 0.9, 0.5, ba))
	# 拖拽中的备战席棋子跟随光标（战斗期卖棋/换位）
	var dp: PlayerState = mc.players[0]
	if drag_active and drag_uid != "" and dp.units.has(drag_uid):
		var ginst: UnitInstance = dp.units[drag_uid]
		var gdef: Dictionary = DataRegistry.units[ginst.def_id]
		var gpos: Vector2 = drag_pos - board_view.global_position
		var gcol: Color = _cost_color(int(gdef["cost"]))
		_draw_token(gpos, gcol, ginst.def_id, ginst.star, font, 0.88)
		board_view.draw_arc(gpos, HEX * 0.62, 0.0, TAU, 24, Color.WHITE, 2.0)
		_draw_nameplate(gpos, String(gdef["name"]), font, 0.9)
	_draw_prep_fx(font)