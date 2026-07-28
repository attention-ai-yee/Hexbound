extends Control
## 主菜单：开始比赛 / 种子与昵称输入 / 退出。UI 以代码构建。

var name_edit: LineEdit = null
var seed_edit: LineEdit = null

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#191d26")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(320, 0)
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title := Label.new()
	title.text = "战团棋阵"
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", Color("#e8c96a"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Hexbound · 六边形自走棋 · 1 人 + 5 AI"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color("#8a93a6"))
	box.add_child(subtitle)

	box.add_child(HSeparator.new())

	name_edit = LineEdit.new()
	name_edit.placeholder_text = "昵称（默认：指挥官）"
	name_edit.text = "指挥官"
	box.add_child(name_edit)

	seed_edit = LineEdit.new()
	seed_edit.placeholder_text = "种子（留空随机）"
	box.add_child(seed_edit)

	var start_btn := Button.new()
	start_btn.text = "开始比赛"
	start_btn.custom_minimum_size = Vector2(0, 44)
	start_btn.pressed.connect(_on_start)
	box.add_child(start_btn)

	var quit_btn := Button.new()
	quit_btn.text = "退出游戏"
	quit_btn.pressed.connect(func() -> void: get_tree().quit())
	box.add_child(quit_btn)

	if not DataRegistry.load_errors.is_empty():
		var err := Label.new()
		err.text = "配置校验失败：\n" + "\n".join(DataRegistry.load_errors)
		err.add_theme_color_override("font_color", Color("#e06060"))
		box.add_child(err)
		start_btn.disabled = true

func _on_start() -> void:
	var seed_value: int = 0
	if seed_edit.text.strip_edges() != "" and seed_edit.text.strip_edges().is_valid_int():
		seed_value = int(seed_edit.text.strip_edges())
	else:
		seed_value = int(Time.get_unix_time_from_system() * 1000.0) % 1000000007
	Game.start_match(seed_value, name_edit.text.strip_edges())
