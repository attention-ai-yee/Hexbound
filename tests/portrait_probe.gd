extends SceneTree
## 立绘加载探针：按文件头嗅探格式，全量验证 60 张立绘可解码。

func _init() -> void:
	var fails: int = 0
	var total: int = 0
	for skin: String in ["chibi", "ink"]:
		var dir_path: String = ProjectSettings.globalize_path("res://assets/portraits/" + skin)
		for f: String in DirAccess.get_files_at(dir_path):
			if not f.ends_with(".png"):
				continue
			total += 1
			var buf: PackedByteArray = FileAccess.get_file_as_bytes(dir_path + "/" + f)
			var img := Image.new()
			var err: int = ERR_INVALID_DATA
			if buf.size() >= 4:
				if buf[0] == 0x89 and buf[1] == 0x50:
					err = img.load_png_from_buffer(buf)
				elif buf[0] == 0xFF and buf[1] == 0xD8:
					err = img.load_jpg_from_buffer(buf)
				elif buf[0] == 0x52 and buf[1] == 0x49 and buf.size() >= 12 and buf[8] == 0x57 and buf[9] == 0x45 and buf[10] == 0x42 and buf[11] == 0x50:
					err = img.load_webp_from_buffer(buf)
			if err != OK:
				fails += 1
				print("FAIL %s/%s" % [skin, f])
	print("PROBE total=%d fails=%d" % [total, fails])
	quit()
