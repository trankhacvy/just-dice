@tool
extends EditorPlugin

const Export := preload("export.gd")

var _export := Export.new()


func _enter_tree() -> void:
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
