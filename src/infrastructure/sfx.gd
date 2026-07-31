extends Node
## Sfx：音效与背景音乐 Autoload。
## 素材均为 CC0：音效来自 Kenney's Sound Pack，音乐来自 Juhani Junkala，
## 来源与授权见 assets/audio/CREDITS.md。

const SFX_DIR: String = "res://assets/audio/sfx/"
const SFX_NAMES: Array = [
	"click", "buy", "sell", "error", "proj", "slash", "slash2", "hit", "crit",
	"heal", "cast", "shield", "death", "battle_start", "win", "lose", "drop", "select",
]
## 每种场景一组曲目轮播，避免单曲太短循环产生重复感。
const MUSIC_LISTS: Dictionary = {
	"calm": [
		"res://assets/audio/music/calm.mp3",
		"res://assets/audio/music/level1.mp3",
		"res://assets/audio/music/ending.mp3",
	],
	"battle": [
		"res://assets/audio/music/battle.mp3",
		"res://assets/audio/music/level3.mp3",
	],
}

var muted: bool = false           # 预留：全局静音开关
var music_muted: bool = true      # 背景音乐开关（默认关，UI 可切换）
var sounds: Dictionary = {}
var sfx_players: Array = []
var music_player: AudioStreamPlayer = null
var current_music: String = ""
var music_index: int = 0
var last_play: Dictionary = {}    # 同名音效节流

func _ready() -> void:
	for i: int in 12:
		var p := AudioStreamPlayer.new()
		add_child(p)
		sfx_players.append(p)
	music_player = AudioStreamPlayer.new()
	music_player.volume_db = -16.0
	music_player.finished.connect(_on_music_finished)
	add_child(music_player)
	for n: String in SFX_NAMES:
		var path: String = SFX_DIR + n + ".ogg"
		if ResourceLoader.exists(path):
			sounds[n] = load(path)

## 播放音效；同名 70ms 内只触发一次，避免战斗事件密集时刺耳。
func play(sound_name: String, vol_db: float = -6.0) -> void:
	if muted:
		return
	# 挥砍双样本随机，减少重复感
	if sound_name == "slash" and sounds.has("slash2") and randf() < 0.5:
		sound_name = "slash2"
	if not sounds.has(sound_name):
		return
	var now: int = Time.get_ticks_msec()
	if now - int(last_play.get(sound_name, -1000)) < 70:
		return
	last_play[sound_name] = now
	for p: AudioStreamPlayer in sfx_players:
		if not p.playing:
			p.stream = sounds[sound_name]
			p.volume_db = vol_db
			p.play()
			return

## 切换背景音乐："calm"（菜单/备战）/ "battle"（战斗）/ "" 停止。
func play_music(music_name: String) -> void:
	if current_music == music_name:
		return
	current_music = music_name
	music_index = 0
	if not MUSIC_LISTS.has(music_name):
		music_player.stop()
		return
	_play_music_track()

## 播放当前场景列表中的第 music_index 首（曲目不循环，播完自动切下一首）。
func _play_music_track() -> void:
	var list: Array = MUSIC_LISTS.get(current_music, [])
	if list.is_empty():
		music_player.stop()
		return
	var path: String = String(list[music_index % list.size()])
	if not ResourceLoader.exists(path):
		music_player.stop()
		return
	music_player.stream = load(path)
	music_player.play()
	music_player.stream_paused = music_muted

func _on_music_finished() -> void:
	if current_music == "":
		return
	music_index += 1
	_play_music_track()

## 切换背景音乐开/关，返回切换后是否静音。
func toggle_music() -> bool:
	music_muted = not music_muted
	music_player.stream_paused = music_muted
	return music_muted
