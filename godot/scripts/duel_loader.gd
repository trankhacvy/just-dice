class_name DuelLoader
extends Node2D
## Ba chấm nhấp nhô, dùng khi chờ chain.

var radius := 9.0
var _time := 0.0


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	for i in 3:
		var lift := maxf(0.0, sin(_time * 7.0 - i * 0.9))
		var at := Vector2((i - 1) * radius * 3.2, -lift * radius * 1.4)
		draw_circle(at, radius + 3.0, Color(0.06, 0.02, 0.02))
		draw_circle(at, radius, DuelUi.CREAM)
