extends RefCounted
## Gameplay scene loads, 3D meshes rebuild, camera exists.


func run() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		push_error("no tree")
		return false
	GameSession.pending_level_path = "res://tests/levels/test_halfpipe.ssk"
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("main.tscn missing")
		return false
	var main: Node = packed.instantiate()
	tree.root.add_child(main)

	var level := main.get_node_or_null("RampLevel") as RampLevel
	var vis := main.get_node_or_null("World3D/LevelVisual3D")
	var cam := main.get_node_or_null("World3D/CameraRig3D")
	var col := main.get_node_or_null("World3D/LevelCollision3D")
	var pvis := main.get_node_or_null("World3D/PlayerVisual")
	if level == null or vis == null or cam == null or pvis == null or col == null:
		push_error("missing 3D nodes")
		main.queue_free()
		GameSession.pending_level_path = ""
		return false

	if int(vis.get("mesh_count")) <= 0:
		push_error("mesh_count == 0 after scene load")
		main.queue_free()
		GameSession.pending_level_path = ""
		return false
	if int(col.get("part_count")) <= 0:
		push_error("collision part_count == 0 after scene load")
		main.queue_free()
		GameSession.pending_level_path = ""
		return false

	if not _pavement_intact(level):
		push_error("Floor strips lost coverage or exceeded the GLES rasterizer span")
		main.queue_free()
		GameSession.pending_level_path = ""
		return false

	var player = main.get_node_or_null("Player")
	if player == null or not (player is CharacterBody3D):
		push_error("Player missing or not CharacterBody3D")
		main.queue_free()
		GameSession.pending_level_path = ""
		return false

	main.queue_free()
	GameSession.pending_level_path = ""
	return true


func _pavement_intact(level: RampLevel) -> bool:
	var area := 0.0
	var width := WorldSpace.logic_to_meters(level.model.cell_w)
	var depth := WorldSpace.logic_to_meters(level.model.cell_h)
	for part: MeshPart in level.geometry_parts:
		if part.material_key != "floor":
			continue
		for i in range(0, part.faces.size(), 3):
			var a := part.faces[i]
			var b := part.faces[i+1]
			var c := part.faces[i+2]
			if maxf(a.x, maxf(b.x, c.x)) - minf(a.x, minf(b.x, c.x)) > 4 * width + 0.0001:
				return false
			area += (b-a).cross(c-a).length() * 0.5
	# test_halfpipe has a sixteen-cell stretch of flat across all eight rows.
	return is_equal_approx(area, 16 * 8 * width * depth)
