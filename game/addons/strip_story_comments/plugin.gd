# 导出时去掉剧本里的 # 注释：注释是写给自己看的，常常直接写着反转，不能跟着网页版发出去。
# 只删注释，保留空行，行号不变。
@tool
extends EditorPlugin

const Parser := preload("res://scripts/story_parser.gd")

var _exporter: Exporter


class Exporter extends EditorExportPlugin:
	func _get_name() -> String:
		return "strip_story_comments"

	func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
		if not (path.begins_with("res://story/") and path.ends_with(".txt")):
			return
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			lines[i] = Parser._strip_comment(lines[i]).rstrip(" \t\r")
		skip()
		add_file(path, "\n".join(lines).to_utf8_buffer(), false)


func _enter_tree() -> void:
	_exporter = Exporter.new()
	add_export_plugin(_exporter)


func _exit_tree() -> void:
	remove_export_plugin(_exporter)
