## Shrinks the hand-drawn map art kept full size (not imported) in assets/map/<kind>/src/
## to assets/map/<kind>/, at most MAX_H pixels tall, so the map does not downscale
## 1000px images on screen. Trees and props (camp, rock, skull…).
## Run: godot --headless --path . -s tools/shrink_trees.gd
extends SceneTree

const DIRS := {"res://assets/map/trees/": 360, "res://assets/map/props/": 300, "res://assets/map/icons/": 240}

func _init() -> void:
	for dst in DIRS:
		var src: String = dst + "src/"
		for f in DirAccess.get_files_at(src):
			if not f.ends_with(".png"):
				continue
			var img := Image.load_from_file(ProjectSettings.globalize_path(src + f))
			var h := mini(DIRS[dst], img.get_height())
			var w := roundi(img.get_width() * float(h) / img.get_height())
			img.resize(w, h, Image.INTERPOLATE_LANCZOS)
			img.save_png(ProjectSettings.globalize_path(dst + f))
			print("%s%s -> %dx%d" % [dst, f, w, h])
	quit()
