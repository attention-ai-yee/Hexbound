extends Control
## 比赛主界面：HUD / 商店 / 棋盘 / 备战席 / 弹窗 / 战斗播放。
## 全部 UI 以代码构建；棋盘用自绘（_draw）渲染。

const HEX: float = 27.0
const BOARD_POS: Vector2 = Vector2(258, 66)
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
var shake_mag: float = 0.0            # 受击屏幕震动幅度
var banner_text: String = ""          # 开战 VS 横幅
var hover_cell: int = -1              # 备战期悬停格
var battle_reports_cache: Array = []
var human_report: Dictionary = {}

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
var traits_label: Label = null
var reforge_label: Label = null
var popup_layer: Control = null
var toast_label: Label = null
var toast_time: float = 0.0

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
	timer_label.position = Vector2(600, 8)
	timer_label.add_theme_font_size_override("font_size", 20)
	timer_label.add_theme_color_override("font_color", Color("#e8c96a"))
	add_child(timer_label)
	gold_label = Label.new()
	gold_label.position = Vector2(760, 8)
	gold_label.add_theme_font_size_override("font_size", 18)
	gold_label.add_theme_color_override("font_color", Color("#f2d06b"))
	add_child(gold_label)

	# 左侧玩家列表
	var left_panel := PanelContainer.new()
	left_panel.position = Vector2(8, 40)
	left_panel.custom_minimum_size = Vector2(226, 320)
	add_child(left_panel)
	players_box = VBoxContainer.new()
	players_box.add_theme_constant_override("separation", 6)
	left_panel.add_child(players_box)

	# 左下：羁绊
	traits_label = Label.new()
	traits_label.position = Vector2(12, 372)
	traits_label.custom_minimum_size = Vector2(220, 300)
	traits_label.add_theme_font_size_override("font_size", 13)
	traits_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(traits_label)

	# 棋盘
	board_view = Control.new()
	board_view.position = Vector2(240, 44)
	board_view.custom_minimum_size = Vector2(500, 350)
	board_view.size = Vector2(500, 350)
	board_view.draw.connect(_on_board_draw)
	board_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(board_view)

	# 备战席
	var bench_row := HBoxContainer.new()
	bench_row.position = Vector2(244, 398)
	bench_row.add_theme_constant_override("separation", 4)
	add_child(bench_row)
	for i: int in 9:
		var b := Button.new()
		b.custom_minimum_size = Vector2(76, 52)
		b.add_theme_font_size_override("font_size", 13)
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bench_row.add_child(b)
		bench_btns.append(b)

	# 商店
	var shop_row := HBoxContainer.new()
	shop_row.position = Vector2(244, 458)
	shop_row.add_theme_constant_override("separation", 6)
	add_child(shop_row)
	for i: int in 5:
		var s := Button.new()
		s.custom_minimum_size = Vector2(130, 74)
		s.add_theme_font_size_override("font_size", 14)
		s.pressed.connect(_on_shop_pressed.bind(i))
		shop_row.add_child(s)
		shop_btns.append(s)

	# 经济按钮行
	var econ_row := HBoxContainer.new()
	econ_row.position = Vector2(244, 540)
	econ_row.add_theme_constant_override("separation", 8)
	add_child(econ_row)
	reroll_btn = Button.new()
	reroll_btn.text = "刷新 (2金)"
	reroll_btn.pressed.connect(func() -> void: _cmd(mc.reroll_shop(0)))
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
	right_panel.custom_minimum_size = Vector2(286, 636)
	add_child(right_panel)
	var right_box := VBoxContainer.new()
	right_box.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_box)
	info_label = RichTextLabel.new()
	info_label.bbcode_enabled = true
	info_label.fit_content = false
	info_label.custom_minimum_size = Vector2(276, 230)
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
	item_scroll.custom_minimum_size = Vector2(276, 150)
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

	# 提示
	toast_label = Label.new()
	toast_label.position = Vector2(400, 610)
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
		_toast(_err_text(String(result.get("error", ""))))
	_refresh_all()

func _err_text(code: String) -> String:
	var table: Dictionary = {
		"NOT_ENOUGH_GOLD": "金币不足", "BENCH_FULL": "备战席已满", "BOARD_CAP_REACHED": "人口已满",
		"INVALID_PHASE": "当前阶段不可用", "SHOP_SLOT_EMPTY": "商店位为空", "UNIT_NOT_FOUND": "未找到单位",
		"ITEM_NOT_FOUND": "未找到装备", "ITEM_LIMIT": "装备栏已满或重复", "MAX_LEVEL": "已达最高等级",
		"NO_REFORGE_CHARGE": "重组次数不足", "ACE_CHANGE_LOCKED": "王牌未解锁或金币不足",
		"POOL_INSUFFICIENT": "卡池库存不足", "INVALID_CHOICE": "无效选择", "INVALID_BOARD_CELL": "无效位置",
		"CHOICE_ALREADY_MADE": "已选择过",
	}
	return String(table.get(code, code))

# ================================================================ 刷新

func _refresh_all() -> void:
	if mc == null:
		return
	var p: PlayerState = mc.players[0]
	top_label.text = "第 %d 回合  |  %s  |  等级 %d (XP %d)  |  ❤ %d  |  连胜 %d / 连败 %d" % [
		mc.round_index, _phase_name(), p.level, p.xp, p.health, p.win_streak, p.loss_streak]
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

func _refresh_bench() -> void:
	var p: PlayerState = mc.players[0]
	for i: int in 9:
		var b: Button = bench_btns[i]
		var uid: String = p.bench[i]
		if uid == "" or not p.units.has(uid):
			b.text = "—"
			b.modulate = Color(1, 1, 1, 0.6)
		else:
			var inst: UnitInstance = p.units[uid]
			var udef: Dictionary = DataRegistry.units[inst.def_id]
			b.text = "%s %s\n%s" % [_glyph(inst.def_id), String(udef["name"]), "★".repeat(inst.star)]
			b.modulate = Color(DataRegistry.warbands[udef["warband"]]["color"]).lightened(0.35)
			if uid == selected_uid:
				b.modulate = Color("#ffe08a")

func _refresh_shop() -> void:
	var p: PlayerState = mc.players[0]
	for i: int in 5:
		var b: Button = shop_btns[i]
		var def_id: String = p.shop[i]
		if def_id == "":
			b.text = "已售"
			b.disabled = true
			b.modulate = Color(1, 1, 1, 0.4)
		else:
			var udef: Dictionary = DataRegistry.units[def_id]
			var wb_name: String = DataRegistry.warbands[udef["warband"]]["name"]
			var cl_name: String = DataRegistry.classes[udef["class"]]["name"]
			b.text = "%s %s  %d金\n%s·%s" % [_glyph(def_id), String(udef["name"]), int(udef["cost"]), wb_name, cl_name]
			b.disabled = phase_state != "prep"
			b.modulate = Color(DataRegistry.warbands[udef["warband"]]["color"]).lightened(0.3)
	lock_btn.text = "已锁定 🔒" if p.shop_locked else "锁定商店"
	var rc: int = int(mc.rules["manual_reroll_cost"])
	if p.cores.has("shop_patron") and p.paid_rerolls_this_round == 0:
		rc = 1
	reroll_btn.text = "刷新 (%d金)" % rc
	xp_btn.text = "买经验 (%d金)" % int(mc.rules["buy_xp_cost"])
	xp_btn.disabled = mc.players[0].level >= int(mc.rules["max_level"])

func _refresh_right() -> void:
	var p: PlayerState = mc.players[0]
	reforge_label.text = "重组次数：%d" % p.reforge_charges
	# 选中单位详情
	if selected_uid != "" and p.units.has(selected_uid):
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
		info_label.text = "\n".join(lines)
	else:
		info_label.text = "[color=#7a8296]点击单位查看详情。\n\n操作：\n· [b]拖动[/b]备战席/棋盘的棋子到下方 3 行 = 上场/调整位置\n· 也可点单位再点目标格移动\n· 点商店卡牌 = 购买\n· 点装备再点单位 = 穿戴\n· 右键取消选择[/color]"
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
	var snap: Dictionary = p.snapshot_board()
	var tr: Dictionary = TraitResolver.resolve(snap["units"], mc.contract_warband_active(p), p.cores, DataRegistry)
	var tlines: Array[String] = ["— 羁绊 —"]
	for wb: Variant in tr["warbands"].keys():
		var info: Dictionary = tr["warbands"][wb]
		var marker: String = "●" if int(info["tier"]) > 0 else "○"
		tlines.append("%s %s %d人 (档%d)" % [marker, String(DataRegistry.warbands[wb]["name"]), int(info["count"]), int(info["tier"])])
	for cl: Variant in tr["classes"].keys():
		var info2: Dictionary = tr["classes"][cl]
		var marker2: String = "●" if int(info2["tier"]) > 0 else "○"
		tlines.append("%s %s %d人 (档%d)" % [marker2, String(DataRegistry.classes[cl]["name"]), int(info2["count"]), int(info2["tier"])])
	if not p.cores.is_empty():
		tlines.append("— 阵核 —")
		for cid: String in p.cores:
			tlines.append("· " + String(DataRegistry.cores[cid]["name"]))
	traits_label.text = "\n".join(tlines)

# ================================================================ 交互

func _on_shop_pressed(slot: int) -> void:
	if phase_state != "prep":
		return
	_cmd(mc.buy_unit(0, slot))

func _on_bench_pressed(idx: int) -> void:
	if phase_state != "prep":
		return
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
	_refresh_all()

func _on_item_pressed(item_uid: String) -> void:
	if selected_item_uid == item_uid:
		selected_item_uid = ""
	else:
		selected_item_uid = item_uid
		selected_uid = ""
	_refresh_all()

func _on_sell() -> void:
	if selected_uid == "":
		_toast("请先选择要出售的单位")
		return
	_cmd(mc.sell_unit(0, selected_uid))
	selected_uid = ""

func _on_ace() -> void:
	if selected_uid == "":
		_toast("请先选择单位")
		return
	_cmd(mc.assign_ace(0, selected_uid))

## 统一指针处理：左键点击=选择/移动，按住拖动=拖拽上场；右键=取消。
func _input(event: InputEvent) -> void:
	if mc == null or phase_state != "prep" or popup_layer.visible:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_cancel_drag()
			selected_uid = ""
			selected_item_uid = ""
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
			_refresh_all()
		if drag_active:
			drag_pos = mm.position
			board_view.queue_redraw()

## 命中测试：返回光标下的备战席槽或棋盘格 {where, key, uid}。
func _target_at(pos: Vector2) -> Dictionary:
	var p: PlayerState = mc.players[0]
	for i: int in 9:
		if bench_btns[i].get_global_rect().has_point(pos):
			return {"where": "bench", "key": i, "uid": p.bench[i]}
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
		else:
			_on_cell_clicked(int(press_target["key"]))
	press_target = {}

## 完成一次拖拽落点。
func _do_drop(target: Dictionary) -> void:
	if target.is_empty() or drag_uid == "":
		return
	if String(target["where"]) == "board":
		if Hex.row_of(int(target["key"])) < 4:
			_toast("只能部署在下方 3 行")
			return
		_cmd(mc.move_unit(0, drag_uid, {"where": "board", "key": int(target["key"])}))
	else:
		_cmd(mc.move_unit(0, drag_uid, {"where": "bench", "key": int(target["key"])}))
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
		_cmd(mc.move_unit(0, selected_uid, {"where": "board", "key": k}))
		selected_uid = ""
		return
	if occupant != "":
		selected_uid = occupant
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
			timer_label.text = "⏱ %d 秒" % maxi(0, int(ceil(prep_time_left)))
			if prep_time_left <= 0.0:
				_end_prep(true)
			board_view.queue_redraw()   # 部署区呼吸脉动/悬停高亮
		"battle":
			battle_tick += delta * PLAYBACK_TPS
			_advance_battle_events()
			shake_mag = maxf(0.0, shake_mag - delta * 26.0)
			for uv: Variant in bunits.keys():
				var bu: Dictionary = bunits[uv]
				bu["px"] = (bu["px"] as Vector2).lerp(bu["tx"] as Vector2, minf(1.0, delta * 9.0))
				bu["dhp"] = lerpf(float(bu["dhp"]), float(int(bu["hp"])), minf(1.0, delta * 6.0))
			timer_label.text = "⚔ 战斗 %0.1f 秒" % (battle_tick / 20.0)
			board_view.queue_redraw()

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
	selected_uid = ""
	selected_item_uid = ""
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
	phase_state = "battle"
	skip_btn.visible = true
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
	match t:
		"spawn":
			bunits[ev["uid"]] = {
				"cell": int(ev["cell"]), "side": int(ev["side"]), "hp": int(ev["hp"]),
				"max_hp": int(ev["max_hp"]), "name": String(ev["name"]), "star": int(ev["star"]),
				"ace": bool(ev.get("ace", false)), "alive": true, "def_id": String(ev.get("def_id", "")),
				"px": _cell_px(int(ev["cell"])), "tx": _cell_px(int(ev["cell"])),
				"flash": -1000.0, "died": -1000.0,
				"dhp": float(int(ev["hp"])), "shield_until": -1000.0,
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
				elif dist > 1.0:
					# 近战：冲刺 + 挥砍弧光
					atk["px"] = (atk["px"] as Vector2) + (to - from).normalized() * 9.0
					battle_fx.append({"kind": "slash", "at": to, "dir": (to - from).angle(), "born": battle_tick, "crit": crit, "life": 6.0})
		"damage":
			if bunits.has(ev["uid"]):
				var b: Dictionary = bunits[ev["uid"]]
				b["hp"] = int(ev["hp"])
				b["flash"] = battle_tick
				var amount: int = int(ev["amount"])
				battle_fx.append({"kind": "hit", "at": b["tx"], "born": battle_tick, "life": 8.0})
				if amount >= 70:
					shake_mag = minf(7.0, 3.0 + float(amount) * 0.03)
				var col: Color = Color("#c08aff") if String(ev.get("dtype", "")) == "magic" else Color("#ff7a6a")
				_add_float(int(b["cell"]), "-%d" % amount, col, amount >= 70)
		"heal":
			if bunits.has(ev["uid"]):
				var b2: Dictionary = bunits[ev["uid"]]
				b2["hp"] = int(ev["hp"])
				battle_fx.append({"kind": "heal", "at": b2["tx"], "born": battle_tick, "life": 12.0})
				_add_float(int(b2["cell"]), "+%d" % int(ev["amount"]), Color("#7ce07c"))
		"shield":
			if bunits.has(ev["uid"]):
				var bs: Dictionary = bunits[ev["uid"]]
				bs["shield_until"] = battle_tick + 40.0
				_add_float(int(bs["cell"]), "盾%d" % int(ev["amount"]), Color("#7ab8ff"))
		"cast":
			if bunits.has(ev["uid"]):
				var bc: Dictionary = bunits[ev["uid"]]
				_add_float(int(bc["cell"]), "✦" + String(ev.get("skill", "")), Color("#ffd766"))
				battle_fx.append({"kind": "ring", "at": bc["tx"], "born": battle_tick})
		"death":
			if not bool(ev.get("revive", false)) and bunits.has(ev["uid"]):
				var bd: Dictionary = bunits[ev["uid"]]
				bd["alive"] = false
				bd["died"] = battle_tick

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
	skip_btn.visible = false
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
		else:
			var dmg: int = int(human_last.get("dmg", 0))
			title = "💔 失败（-%d 血）" % dmg if dmg > 0 else "🤝 平局"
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
	# 受击震屏：整个棋盘随机抖动
	if phase_state == "battle" and shake_mag > 0.1:
		board_view.draw_set_transform(Vector2(randf_range(-shake_mag, shake_mag), randf_range(-shake_mag, shake_mag)), 0.0, Vector2.ONE)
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
		var col: Color = Color(DataRegistry.warbands[udef["warband"]]["color"])
		board_view.draw_circle(c, HEX * 0.62, col.darkened(0.25))
		board_view.draw_arc(c, HEX * 0.62, 0.0, TAU, 24, col.lightened(0.3), 2.0)
		if uid == selected_uid:
			board_view.draw_arc(c, HEX * 0.78, 0.0, TAU, 24, Color("#ffe08a"), 2.5)
		if uid == p.ace_unit_uid:
			board_view.draw_string(font, c + Vector2(-6, -HEX * 0.7), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#ffd700"))
		board_view.draw_string(font, c + Vector2(-HEX, 7), _glyph(inst.def_id), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 19, Color.WHITE)
		board_view.draw_string(font, c + Vector2(-HEX, HEX * 0.62 + 3), "★".repeat(inst.star), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 8, Color("#ffd766"))
		board_view.draw_string(font, c + Vector2(-HEX, HEX * 0.62 + 13), String(udef["name"]), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 10, Color.WHITE)
	# 拖拽中的棋子跟随光标
	if drag_active and drag_uid != "" and p.units.has(drag_uid):
		var gid: String = (p.units[drag_uid] as UnitInstance).def_id
		var gdef: Dictionary = DataRegistry.units[gid]
		var gpos: Vector2 = drag_pos - board_view.global_position
		var gcol: Color = Color(DataRegistry.warbands[gdef["warband"]]["color"])
		board_view.draw_circle(gpos, HEX * 0.6, Color(gcol.r, gcol.g, gcol.b, 0.8))
		board_view.draw_arc(gpos, HEX * 0.6, 0.0, TAU, 24, Color.WHITE, 2.5)
		board_view.draw_string(font, gpos + Vector2(-HEX, 7), _glyph(gid), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 19, Color.WHITE)
		board_view.draw_string(font, gpos + Vector2(-HEX, HEX * 0.62 + 13), String(gdef["name"]), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 10, Color.WHITE)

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
				# 飞行弹丸：当前位置 + 拖尾
				var t: float = clampf(fx_age / life, 0.0, 1.0)
				var from: Vector2 = fx["from"]
				var to: Vector2 = fx["to"]
				var pos: Vector2 = from.lerp(to, t)
				var tail: Vector2 = from.lerp(to, maxf(0.0, t - 0.22))
				var pc: Color = Color("#ffd766") if crit else Color("#cfe8ff")
				board_view.draw_line(tail, pos, Color(pc.r, pc.g, pc.b, 0.5), 2.0 if crit else 1.2, true)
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
				# 治疗：上升的绿色光圈
				var gc: Color = Color("#7ce07c")
				gc.a = fade * 0.8
				board_view.draw_arc((fx["at"] as Vector2) + Vector2(0, -fx_age * 1.4), HEX * 0.4, 0.0, TAU, 20, gc, 1.8)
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
		var c: Vector2 = b["px"]
		var col: Color = Color("#5a9ee0") if ally else Color("#d96a5a")
		if not alive:
			# 死亡收缩淡出
			var da: float = clampf(1.0 - dead_age / 10.0, 0.0, 1.0)
			var gray: Color = Color(0.45, 0.45, 0.5, da * 0.7)
			board_view.draw_circle(c, HEX * 0.6 * (0.55 + 0.45 * da), gray)
			board_view.draw_string(font, c + Vector2(-HEX, 7), "💀", HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 18, Color(1, 1, 1, da))
			continue
		# 受击闪白
		var body: Color = col.darkened(0.2)
		if battle_tick - float(b["flash"]) < 3.0:
			body = body.lerp(Color.WHITE, 0.75)
		board_view.draw_circle(c, HEX * 0.6, body)
		board_view.draw_arc(c, HEX * 0.6, 0.0, TAU, 24, col.lightened(0.35), 2.0)
		# 护盾蓝色光环
		if battle_tick < float(b["shield_until"]):
			board_view.draw_arc(c, HEX * 0.74, 0.0, TAU, 24, Color(0.48, 0.72, 1.0, 0.75), 2.5)
		if bool(b["ace"]):
			board_view.draw_string(font, c + Vector2(HEX * 0.4, -HEX * 0.5), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#ffd700"))
		# 形象
		board_view.draw_string(font, c + Vector2(-HEX, 7), _glyph(String(b["def_id"])), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 19, Color.WHITE)
		# 血条（带延迟损血残影）
		var ratio: float = clampf(float(b["hp"]) / maxf(1.0, float(b["max_hp"])), 0.0, 1.0)
		var ratio_d: float = clampf(float(b["dhp"]) / maxf(1.0, float(b["max_hp"])), 0.0, 1.0)
		var bar_pos: Vector2 = c + Vector2(-16, -HEX * 0.55 - 6)
		board_view.draw_rect(Rect2(bar_pos, Vector2(32, 4)), Color(0, 0, 0, 0.6))
		if ratio_d > ratio:
			board_view.draw_rect(Rect2(bar_pos, Vector2(32.0 * ratio_d, 4)), Color("#e05050"))
		board_view.draw_rect(Rect2(bar_pos, Vector2(32.0 * ratio, 4)), Color("#66d96a") if ally else Color("#e0b050"))
		board_view.draw_string(font, c + Vector2(-HEX, HEX * 0.6 + 4), "★".repeat(int(b["star"])), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 8, Color("#ffd766"))
		board_view.draw_string(font, c + Vector2(-HEX, HEX * 0.6 + 14), String(b["name"]), HORIZONTAL_ALIGNMENT_CENTER, HEX * 2.0, 10, Color.WHITE)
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
		var by: float = 150.0
		board_view.draw_rect(Rect2(0, by - 22, 500, 40), Color(0, 0, 0, 0.5 * ba))
		board_view.draw_rect(Rect2(0, by - 22, 500, 2), Color(1.0, 0.85, 0.4, ba))
		board_view.draw_rect(Rect2(0, by + 16, 500, 2), Color(1.0, 0.85, 0.4, ba))
		board_view.draw_string(font, Vector2(0, by + 8), banner_text, HORIZONTAL_ALIGNMENT_CENTER, 500, 26, Color(1.0, 0.9, 0.5, ba))
