class_name IdlCompiler
extends RefCounted
## Compile LevelSpec (parsed .ssk) into an immutable ParkModel.


const _LevelLoader := preload("res://scripts/level_loader.gd")


static func compile_text(text: String, name_hint: String = "") -> ParkModel:
	var spec: LevelSpec = _LevelLoader.parse_text(text, name_hint)
	if spec == null:
		var m := ParkModel.new()
		m.compile_errors.append("parse failed: %s" % _LevelLoader.last_error)
		return m
	return compile_spec(spec)


static func compile_path(path: String) -> ParkModel:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty() and not FileAccess.file_exists(path):
		var m := ParkModel.new()
		m.compile_errors.append("missing file: %s" % path)
		return m
	return compile_text(text, path.get_file().get_basename())


static func compile_spec(spec: LevelSpec) -> ParkModel:
	var model := ParkModel.new()
	model.name = spec.name
	model.cell_w = spec.cell_w
	model.cell_h = spec.cell_h
	model.grid_w = spec.grid_w
	model.grid_h = spec.grid_h
	model.width = spec.width
	if spec.challenge == "endless_line":
		model.wrap_x = spec.width * 0.25
	elif spec.challenge in ["endless_spines", "endless_rails"]:
		model.wrap_x = spec.width / 3.0
	model.depth = spec.depth
	model.spawn_x = spec.spawn_x
	model.spawn_z = spec.spawn_z
	model.spawn_height = spec.spawn_height
	model.spawn_facing = spec.spawn_facing
	model.playable_mask = spec.playable_mask.duplicate()

	if spec.layout == "round":
		model.plaza = PlazaBowl.from_spec(spec)
	_compile_floors(spec, model)
	_compile_decks(spec, model)
	_compile_pipes(spec, model)
	_compile_rails(spec, model)
	if spec.challenge == "rail_line":
		var closest := INF
		for rail: RailSurface in model.rails.values():
			var distance := absf(rail.z - model.spawn_z)
			if distance < closest:
				model.practice_rail_id = rail.id
				closest = distance
	_classify_copings(spec, model)
	_link_shared_spines(model)
	_merge_equivalent_coping_spans(model)
	_link_wallride_ends(model)
	_build_topology_edges(model)
	_add_void_floor(model)
	model.model_hash = _hash_model(model)
	model.rebuild_id_caches()
	return model


## Invisible floor under the whole park AABB — catches holes / fall-through.
static func _add_void_floor(model: ParkModel) -> void:
	var patch := SupportPatch.new()
	patch.id = "__void_floor__"
	patch.kind = SimKinds.SurfaceKind.FLOOR
	patch.height = SimTolerances.VOID_FLOOR
	patch.base_height = SimTolerances.VOID_FLOOR
	patch.lethal = false
	# Pad past AABB so a brief Z overshoot still has a support under feet.
	var pad := SimTolerances.CAPSULE_RADIUS * 2.0
	var w := maxf(model.width, model.cell_w) + pad
	var d := maxf(model.depth, model.cell_h) + pad
	patch.poly = PackedVector2Array([
		Vector2(-pad, -pad),
		Vector2(w, -pad),
		Vector2(w, d),
		Vector2(-pad, d),
	])
	_bounds_from_poly(patch)
	model.patches[patch.id] = patch


static func _compile_floors(spec: LevelSpec, model: ParkModel) -> void:
	var i := 0
	for floor in spec.floors:
		var patch := SupportPatch.new()
		patch.id = "floor_%d_L%d" % [i, int(floor.get("layer", 0))]
		patch.kind = SimKinds.SurfaceKind.FLOOR
		if model.plaza != null:
			patch.plaza = model.plaza
			model.plaza.surface_id = patch.id
		patch.height = float(floor.get("height", 0.0))
		patch.base_height = patch.height
		patch.poly = floor.get("poly", PackedVector2Array())
		patch.holes.assign(floor.get("holes", []))
		_bounds_from_poly(patch)
		model.patches[patch.id] = patch
		i += 1
	# Lava pads stored as floors with zone in some loaders — check story masks via layers.
	# LevelSpec doesn't separate lava; scan layers for x glyphs into lava patches.
	_compile_lava_from_layers(spec, model)


static func _compile_lava_from_layers(spec: LevelSpec, model: ParkModel) -> void:
	var lava_i := 0
	for L in spec.layers:
		var layer_i := int(L.get("index", 0))
		var base_h := float(L.get("height", 0.0))
		var rows: PackedStringArray = L.get("rows", PackedStringArray())
		var cells: Array = []
		for r in range(rows.size()):
			var line: String = rows[r]
			for c in range(line.length()):
				var ch := line[c]
				if ch == "x" or ch == "X":
					cells.append(Vector2i(c, r))
		if cells.is_empty():
			continue
		# Merge 4-connected lava into components.
		for comp in _components(cells):
			var patch := SupportPatch.new()
			patch.id = "lava_%d_L%d" % [lava_i, layer_i]
			patch.kind = SimKinds.SurfaceKind.LAVA
			patch.height = base_h
			patch.base_height = base_h
			patch.lethal = true
			var outline := LevelLoader._surface_outline(comp, spec.cell_w, spec.cell_h, spec.grid_h)
			patch.poly = outline.poly
			patch.holes.assign(outline.holes)
			_bounds_from_poly(patch)
			model.patches[patch.id] = patch
			lava_i += 1


static func _compile_decks(spec: LevelSpec, model: ParkModel) -> void:
	var i := 0
	for deck in spec.decks:
		var patch := SupportPatch.new()
		patch.id = "deck_%d_L%d" % [i, int(deck.get("layer", 0))]
		patch.kind = SimKinds.SurfaceKind.DECK
		patch.height = float(deck.get("height", 0.0))
		patch.base_height = float(deck.get("base_height", 0.0))
		patch.poly = deck.get("poly", PackedVector2Array())
		patch.holes.assign(deck.get("holes", []))
		_bounds_from_poly(patch)
		model.patches[patch.id] = patch
		i += 1


static func _compile_rails(spec: LevelSpec, model: ParkModel) -> void:
	var i := 0
	for rail_dict in spec.rails:
		var rail := RailSurface.from_spec(rail_dict)
		rail.id = "rail_%d_L%d" % [i, rail.layer]
		if rail.banked:
			model.plaza.boxes.append(rail)
		model.rails[rail.id] = rail
		i += 1


static func _compile_pipes(spec: LevelSpec, model: ParkModel) -> void:
	# Group LevelSpec pipe/ramp dicts by (side, layer, connected Z/X runs).
	# Existing loader already emits one dict per contiguous run component.
	var i := 0
	for p in spec.pipes:
		var kind := str(p.get("kind", "pipe"))
		var side := int(p.get("side", 0))
		var layer := int(p.get("layer", 0))
		var lip := float(p.get("lip_x", 0.0))
		var radius := float(p.get("radius", 0.0))
		var rise := float(p.get("rise", radius))
		var base_h := float(p.get("base_height", 0.0))
		var z_min := float(p.get("z_min", 0.0))
		var z_max := float(p.get("z_max", 0.0))
		var is_ramp := kind == "ramp"
		var surf_id := ("%s_%d_L%d_S%d" % ["ramp" if is_ramp else "pipe", i, layer, side])
		var samples: Array = [
			{"z": z_min, "lip_x": lip, "radius": radius, "rise": rise, "base_height": base_h},
			{"z": z_max, "lip_x": lip, "radius": radius, "rise": rise, "base_height": base_h},
		]
		var cope := CopingEdge.new()
		cope.id = "coping_%s" % surf_id
		cope.pipe_id = surf_id
		cope.side = side
		cope.z_min = z_min
		cope.z_max = z_max
		cope.outward_sign = -1.0 if side == SimKinds.PipeSide.LEFT else 1.0
		cope.allows_hang = not is_ramp
		var cx := lip - radius if side == SimKinds.PipeSide.LEFT else lip + radius
		var ch := base_h + rise
		cope.height_samples = [
			{"z": z_min, "height": ch, "coping_x": cx},
			{"z": z_max, "height": ch, "coping_x": cx},
		]
		cope.coping_class = SimKinds.CopingClass.OPEN
		if is_ramp:
			var ramp := RampSurface.new()
			ramp.id = surf_id
			ramp.side = side
			ramp.z_min = z_min
			ramp.z_max = z_max
			ramp.samples = samples
			ramp.coping_id = cope.id
			model.ramps[ramp.id] = ramp
		else:
			var pipe := PipeSurface.new()
			pipe.id = surf_id
			pipe.side = side
			pipe.z_min = z_min
			pipe.z_max = z_max
			pipe.samples = samples
			pipe.coping_id = cope.id
			model.pipes[pipe.id] = pipe
		model.copings[cope.id] = cope
		i += 1

	# Refine variable-width lofts from layer glyphs when widths change along Z.
	_refine_pipe_lofts_from_glyphs(spec, model)
	_refine_ramp_lofts_from_glyphs(spec, model)
	for pipe_id in model.pipes.keys():
		(model.pipes[pipe_id] as PipeSurface).rebuild_bounds()
	for ramp_id in model.ramps.keys():
		(model.ramps[ramp_id] as RampSurface).rebuild_bounds()


static func _refine_pipe_lofts_from_glyphs(spec: LevelSpec, model: ParkModel) -> void:
	for pipe_id in model.pipes.keys():
		var pipe: PipeSurface = model.pipes[pipe_id]
		var glyph := "(" if pipe.side == SimKinds.PipeSide.LEFT else ")"
		_refine_slope_loft(spec, model, pipe, glyph)


static func _refine_ramp_lofts_from_glyphs(spec: LevelSpec, model: ParkModel) -> void:
	for ramp_id in model.ramps.keys():
		var ramp: RampSurface = model.ramps[ramp_id]
		var glyph := "<" if ramp.side == SimKinds.PipeSide.LEFT else ">"
		_refine_slope_loft(spec, model, ramp, glyph)


## Rebuild loft samples from per-row run widths (pipes and ramps share footprint).
static func _refine_slope_loft(spec: LevelSpec, model: ParkModel, surf, glyph: String) -> void:
	var new_samples: Array = []
	for L in spec.layers:
		var base0 := float((surf.samples[0] as Dictionary).base_height)
		var lh := float(L.get("height", 0.0))
		if absf(base0 - lh) > 0.5:
			continue
		var rows: PackedStringArray = L.get("rows", PackedStringArray())
		for r in range(rows.size()):
			var z0 := float(spec.grid_h - 1 - r) * spec.cell_h
			var z1 := float(spec.grid_h - r) * spec.cell_h
			var z_mid := (z0 + z1) * 0.5
			if z_mid < surf.z_min - 0.01 or z_mid > surf.z_max + 0.01:
				continue
			var line: String = rows[r]
			var run := _slope_run_on_row(line, glyph, surf, spec)
			if run.is_empty():
				continue
			new_samples.append({
				"z": z_mid,
				"lip_x": float(run.lip_x),
				"radius": float(run.radius),
				"rise": float(run.rise),
				"base_height": lh,
			})
	if new_samples.size() < 2:
		return
	new_samples.sort_custom(func(a, b): return float(a.z) < float(b.z))
	surf.samples = new_samples
	surf.z_min = float(new_samples[0].z) - spec.cell_h * 0.5
	surf.z_max = float(new_samples[new_samples.size() - 1].z) + spec.cell_h * 0.5
	var cope: CopingEdge = model.copings[surf.coping_id]
	cope.z_min = surf.z_min
	cope.z_max = surf.z_max
	var hs: Array = []
	for s in surf.samples:
		var lip := float(s.lip_x)
		var radius := float(s.radius)
		var rise := float(s.get("rise", radius))
		var base_h := float(s.base_height)
		var cx := lip - radius if surf.side == SimKinds.PipeSide.LEFT else lip + radius
		hs.append({"z": float(s.z), "height": base_h + rise, "coping_x": cx})
	cope.height_samples = hs


static func _slope_run_on_row(line: String, glyph: String, surf, spec: LevelSpec) -> Dictionary:
	var best := {}
	var step_h := LevelLoader._effective_step_height(spec)
	var c := 0
	while c < line.length():
		if line[c] != glyph:
			c += 1
			continue
		var start := c
		while c < line.length() and line[c] == glyph:
			c += 1
		var width_cells := c - start
		var radius := float(width_cells) * spec.cell_w
		var rise := float(width_cells) * step_h
		var x0 := float(start) * spec.cell_w
		var x1 := float(c) * spec.cell_w
		var lip: float
		if surf.side == SimKinds.PipeSide.LEFT:
			lip = x1 ## lip on right edge of run
		else:
			lip = x0 ## lip on left edge of run
		var ref_lip := float((surf.samples[0] as Dictionary).lip_x)
		if absf(lip - ref_lip) < spec.cell_w * 0.6:
			return {"lip_x": lip, "radius": radius, "rise": rise}
		if best.is_empty() or absf(lip - ref_lip) < absf(float(best.lip_x) - ref_lip):
			best = {"lip_x": lip, "radius": radius, "rise": rise}
	return best


static func _classify_copings(spec: LevelSpec, model: ParkModel) -> void:
	for cope_id in model.copings.keys():
		var cope: CopingEdge = model.copings[cope_id]
		var breaks: Array[float] = [cope.z_min, cope.z_max]
		for pid in model.patches.keys():
			var patch: SupportPatch = model.patches[pid]
			if patch.z_max <= cope.z_min + 0.001 or patch.z_min >= cope.z_max - 0.001:
				continue
			breaks.append(clampf(patch.z_min, cope.z_min, cope.z_max))
			breaks.append(clampf(patch.z_max, cope.z_min, cope.z_max))
			_append_coping_outline_breaks(spec, cope, patch.poly, breaks)
			for hole in patch.holes:
				_append_coping_outline_breaks(spec, cope, hole, breaks)
		for pipe_id in model.pipes.keys():
			var other: PipeSurface = model.pipes[pipe_id]
			if other.id == cope.pipe_id:
				continue
			if other.z_max <= cope.z_min + 0.001 or other.z_min >= cope.z_max - 0.001:
				continue
			breaks.append(clampf(other.z_min, cope.z_min, cope.z_max))
			breaks.append(clampf(other.z_max, cope.z_min, cope.z_max))
		for ramp_id in model.ramps.keys():
			var other_r: RampSurface = model.ramps[ramp_id]
			if other_r.id == cope.pipe_id:
				continue
			if other_r.z_max <= cope.z_min + 0.001 or other_r.z_min >= cope.z_max - 0.001:
				continue
			breaks.append(clampf(other_r.z_min, cope.z_min, cope.z_max))
			breaks.append(clampf(other_r.z_max, cope.z_min, cope.z_max))
		breaks.sort()
		var unique: Array[float] = []
		for value in breaks:
			if unique.is_empty() or absf(value - unique[-1]) > 0.01:
				unique.append(value)
		cope.spans.clear()
		cope.support_patch_id = ""
		cope.shared_with_id = ""
		cope.coping_class = SimKinds.CopingClass.OPEN
		for i in range(unique.size() - 1):
			var z0 := unique[i]
			var z1 := unique[i + 1]
			if z1 - z0 <= 0.01:
				continue
			var mid := (z0 + z1) * 0.5
			var desc := _classify_coping_at(spec, model, cope, mid)
			var span := CopingSpan.new()
			span.id = "span_%s_%d" % [cope.id, cope.spans.size()]
			span.coping_id = cope.id
			span.z_min = z0
			span.z_max = z1
			span.coping_class = int(desc.class)
			span.support_patch_id = str(desc.get("support_patch_id", ""))
			span.outward_deck_id = str(desc.get("outward_deck_id", ""))
			span.partner_coping_id = str(desc.get("partner_coping_id", ""))
			var h0 := _effective_height_for_desc(model, cope, desc, z0)
			var h1 := _effective_height_for_desc(model, cope, desc, z1)
			span.effective_height_samples = [
				{"z": z0, "height": h0},
				{"z": z1, "height": h1},
			]
			if span.coping_class == SimKinds.CopingClass.WALL_EXTENSION:
				var wall := _build_wall_surface(model, cope, span, desc)
				span.wall_id = wall.id
				model.walls[wall.id] = wall
				cope.coping_class = SimKinds.CopingClass.WALL_EXTENSION
				if not span.support_patch_id.is_empty():
					cope.support_patch_id = span.support_patch_id
			elif cope.coping_class != SimKinds.CopingClass.WALL_EXTENSION:
				cope.coping_class = span.coping_class
			_assign_span_contact_owners(cope, span)
			cope.spans.append(span)


## The deck owns a single wallride across the seam. Only join a flush,
## exposed end at the same layer and height as the deck it backs onto.
static func _link_wallride_ends(model: ParkModel) -> void:
	for cope: CopingEdge in model.copings.values():
		var slope = model.pipes.get(cope.pipe_id, model.ramps.get(cope.pipe_id))
		for side in [1.0, -1.0]:
			var depth := cope.z_min if side > 0 else cope.z_max
			var span := cope.span_at_z(depth)
			if span == null or span.outward_deck_id.is_empty():
				continue
			var deck := model.get_patch(span.outward_deck_id)
			var sample: Dictionary = slope.sample_at_z(depth)
			if not is_equal_approx(sample.base_height, deck.base_height) \
					or not is_equal_approx(slope.height_at_theta(depth, PI * 0.5), deck.height):
				continue
			if deck.has_side(slope.coping_x_at(depth) + cope.outward_sign, depth, side):
				deck.wallride_ends.append({"slope": slope, "depth": depth, "side": side})


## IDL support outlines are axis-aligned. A horizontal boundary crossing the
## outward probe changes occupancy even inside one connected patch's Z bounds.
static func _append_coping_outline_breaks(
	spec: LevelSpec, cope: CopingEdge, outline: PackedVector2Array, breaks: Array[float]
) -> void:
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if absf(a.y - b.y) > 0.001 or a.y <= cope.z_min or a.y >= cope.z_max:
			continue
		var probe_x := _coping_probe_x(spec, cope, a.y)
		if probe_x >= minf(a.x, b.x) and probe_x <= maxf(a.x, b.x):
			breaks.append(a.y)


static func _coping_probe_x(spec: LevelSpec, cope: CopingEdge, z: float) -> float:
	return float(cope.sample_at_z(z).coping_x) + cope.outward_sign * maxf(spec.cell_w * 0.25, 1.0)


## Non-overlapping air-contact owners for this span's coping column.
static func _assign_span_contact_owners(cope: CopingEdge, span: CopingSpan) -> void:
	# WALL_EXTENSION: wall owns the climb / effective lip; pipe remains source.
	if not span.wall_id.is_empty():
		span.lip_owner_id = span.wall_id
	else:
		span.lip_owner_id = cope.pipe_id
	span.outward_owner_id = span.outward_deck_id
	span.is_open_corridor = (
		span.coping_class == SimKinds.CopingClass.OPEN
		or span.coping_class == SimKinds.CopingClass.SHARED_SPINE
	)


static func _classify_coping_at(
	spec: LevelSpec, model: ParkModel, cope: CopingEdge, z: float
) -> Dictionary:
	var samp := cope.sample_at_z(z)
	if samp.is_empty():
		return {"class": SimKinds.CopingClass.OPEN}
	var cx := float(samp.coping_x)
	var ch := float(samp.height)
	var desc := {"class": SimKinds.CopingClass.OPEN}
	var probe_x := _coping_probe_x(spec, cope, z)
	var best_patch: SupportPatch = null
	for pid in model.patches.keys():
		var patch: SupportPatch = model.patches[pid]
		if patch.lethal or not patch.contains_xz(probe_x, z):
			continue
		if best_patch == null or patch.height > best_patch.height:
			best_patch = patch
	if best_patch != null:
		if best_patch.kind == SimKinds.SurfaceKind.DECK:
			desc = {
				"class": SimKinds.CopingClass.OPEN,
				"outward_deck_id": best_patch.id,
			}
		else:
			var dh := best_patch.height - ch
			if absf(dh) <= SimTolerances.SEAM_EPS:
				# Ramp peaks never seam onto flats — always free-air launch.
				if cope.allows_hang:
					desc = {
						"class": SimKinds.CopingClass.SUPPORT_SEAM,
						"support_patch_id": best_patch.id,
					}
			elif dh > SimTolerances.SEAM_EPS:
				# Ramps never grow wall extensions — open peak / free-air only.
				if cope.allows_hang:
					desc = {
						"class": SimKinds.CopingClass.WALL_EXTENSION,
						"support_patch_id": best_patch.id,
					}
	# Ramp peaks never wall-extend toward taller opposite pipes (no fly-out/spine).
	if not cope.allows_hang:
		return desc
	# A taller opposite pipe creates a story wall and is action-only at the top.
	var max_gap := model.cell_w * 3.0 + SimTolerances.ALIGN_EPS
	var best_other: PipeSurface = null
	var best_h := -INF
	for pipe_id in model.pipes.keys():
		var other: PipeSurface = model.pipes[pipe_id]
		if other.id == cope.pipe_id or other.side == cope.side or not other.contains_xz(
			other.coping_x_at(z), z
		):
			continue
		if z < other.z_min - 0.001 or z > other.z_max + 0.001:
			continue
		var ox := other.coping_x_at(z)
		var oh := other.height_at_theta(z, PI * 0.5)
		if is_nan(ox) or is_nan(oh):
			continue
		var gap := ox - cx if cope.side == SimKinds.PipeSide.RIGHT else cx - ox
		if gap < -SimTolerances.ALIGN_EPS or gap > max_gap:
			continue
		if oh <= ch + SimTolerances.SEAM_EPS or oh <= best_h:
			continue
		best_h = oh
		best_other = other
	if best_other != null:
		desc = {
			"class": SimKinds.CopingClass.WALL_EXTENSION,
			"partner_pipe_id": best_other.id,
			"partner_coping_id": best_other.coping_id,
		}
	return desc


static func _effective_height_for_desc(
	model: ParkModel, cope: CopingEdge, desc: Dictionary, z: float
) -> float:
	var support_id := str(desc.get("support_patch_id", ""))
	if model.patches.has(support_id):
		return model.patches[support_id].height
	var partner_id := str(desc.get("partner_pipe_id", ""))
	if model.pipes.has(partner_id):
		var partner: PipeSurface = model.pipes[partner_id]
		return partner.height_at_theta(z, PI * 0.5)
	return float(cope.sample_at_z(z).height)


static func _build_wall_surface(
	model: ParkModel, cope: CopingEdge, span: CopingSpan, desc: Dictionary
) -> WallSurface:
	var wall := WallSurface.new()
	wall.id = "wall_%s" % span.id
	wall.source_pipe_id = cope.pipe_id
	wall.source_coping_id = cope.id
	wall.coping_span_id = span.id
	wall.z_min = span.z_min
	wall.z_max = span.z_max
	wall.top_support_id = span.support_patch_id
	wall.upper_partner_pipe_id = str(desc.get("partner_pipe_id", ""))
	for z in [span.z_min, span.z_max]:
		var geom := cope.sample_at_z(z)
		wall.samples.append({
			"z": z,
			"x": float(geom.coping_x),
			"bottom_height": float(geom.height),
			"top_height": span.effective_height_at(z),
		})
	return wall


static func _link_shared_spines(model: ParkModel) -> void:
	var ids: Array = model.all_coping_ids()
	var max_gap := model.cell_w * 3.0 + SimTolerances.ALIGN_EPS
	var max_dh := SimTolerances.SEAM_EPS * 4.0
	for i in range(ids.size()):
		var a: CopingEdge = model.copings[ids[i]]
		if not a.allows_hang:
			continue
		for j in range(i + 1, ids.size()):
			var b: CopingEdge = model.copings[ids[j]]
			if not b.allows_hang:
				continue
			if a.side == b.side:
				continue
			var right_c: CopingEdge = a if a.side == SimKinds.PipeSide.RIGHT else b
			var left_c: CopingEdge = b if a.side == SimKinds.PipeSide.RIGHT else a
			var linked := false
			for span_value in right_c.spans:
				var right_span: CopingSpan = span_value
				if right_span.coping_class != SimKinds.CopingClass.OPEN \
						or not right_span.partner_coping_id.is_empty():
					continue
				for left_value in left_c.spans:
					var left_span: CopingSpan = left_value
					if left_span.coping_class != SimKinds.CopingClass.OPEN \
							or not left_span.partner_coping_id.is_empty():
						continue
					var z0 := maxf(right_span.z_min, left_span.z_min)
					var z1 := minf(right_span.z_max, left_span.z_max)
					if z1 - z0 < SimTolerances.ALIGN_EPS:
						continue
					var mid := (z0 + z1) * 0.5
					var rs := right_c.sample_at_z(mid)
					var ls := left_c.sample_at_z(mid)
					var dh := absf(float(rs.height) - float(ls.height))
					var gap := float(ls.coping_x) - float(rs.coping_x)
					if dh > max_dh or gap < -SimTolerances.ALIGN_EPS or gap > max_gap:
						continue
					right_span.coping_class = SimKinds.CopingClass.SHARED_SPINE
					right_span.partner_coping_id = left_c.id
					left_span.coping_class = SimKinds.CopingClass.SHARED_SPINE
					left_span.partner_coping_id = right_c.id
					linked = true
					break
			if linked:
				if right_c.coping_class != SimKinds.CopingClass.WALL_EXTENSION:
					right_c.coping_class = SimKinds.CopingClass.SHARED_SPINE
					right_c.shared_with_id = left_c.id
				if left_c.coping_class != SimKinds.CopingClass.WALL_EXTENSION:
					left_c.coping_class = SimKinds.CopingClass.SHARED_SPINE
					left_c.shared_with_id = right_c.id


## Global Z breakpoints are needed while classifying cross-story contacts, but
## they must not become gameplay seams on an otherwise continuous coping.
static func _merge_equivalent_coping_spans(model: ParkModel) -> void:
	for coping_id in model.all_coping_ids():
		var coping: CopingEdge = model.copings[coping_id]
		var merged: Array = []
		for span_value in coping.spans:
			var span: CopingSpan = span_value
			var previous: CopingSpan = merged[-1] if not merged.is_empty() else null
			if previous == null or not _coping_spans_are_equivalent(previous, span):
				merged.append(span)
				continue
			previous.z_max = span.z_max
			for i in range(1, span.effective_height_samples.size()):
				previous.effective_height_samples.append(span.effective_height_samples[i])
		coping.spans = merged


static func _coping_spans_are_equivalent(a: CopingSpan, b: CopingSpan) -> bool:
	# Wall surfaces own their own sampled geometry and IDs, so retain their
	# explicit spans. Non-wall spans can preserve every height sample when joined.
	return (
		a.wall_id.is_empty()
		and b.wall_id.is_empty()
		and absf(a.z_max - b.z_min) <= 0.01
		and a.coping_class == b.coping_class
		and a.support_patch_id == b.support_patch_id
		and a.outward_deck_id == b.outward_deck_id
		and a.partner_coping_id == b.partner_coping_id
		and a.lip_owner_id == b.lip_owner_id
		and a.outward_owner_id == b.outward_owner_id
		and a.is_open_corridor == b.is_open_corridor
	)


static func _build_topology_edges(model: ParkModel) -> void:
	model.edges.clear()
	for pipe_id in model.pipes.keys():
		_build_surface_coping_edges(model, pipe_id, model.pipes[pipe_id].coping_id)
	for ramp_id in model.ramps.keys():
		_build_surface_coping_edges(model, ramp_id, model.ramps[ramp_id].coping_id)
	for wall_id in model.walls.keys():
		var wall: WallSurface = model.walls[wall_id]
		var bottom := TopologyEdge.new()
		bottom.id = "edge_%s_bottom" % wall.id
		bottom.from_surface_id = wall.id
		bottom.to_surface_id = wall.source_pipe_id
		bottom.coping_id = wall.source_coping_id
		bottom.kind = SimKinds.EdgeKind.SEAM
		bottom.boundary = "bottom"
		bottom.u_gate = 0.0
		bottom.z_min = wall.z_min
		bottom.z_max = wall.z_max
		model.edges[bottom.id] = bottom
		var top := TopologyEdge.new()
		top.id = "edge_%s_top" % wall.id
		top.from_surface_id = wall.id
		top.to_surface_id = wall.top_support_id
		top.coping_id = wall.source_coping_id
		top.boundary = "top"
		top.u_gate = 1.0
		top.z_min = wall.z_min
		top.z_max = wall.z_max
		if wall.top_support_id.is_empty():
			top.kind = SimKinds.EdgeKind.OPEN_COPING
		else:
			top.kind = SimKinds.EdgeKind.SEAM
		if not wall.upper_partner_pipe_id.is_empty():
			var partner: PipeSurface = model.pipes[wall.upper_partner_pipe_id]
			top.transfer_target_id = partner.coping_id
		model.edges[top.id] = top


static func _build_surface_coping_edges(
	model: ParkModel, surface_id: String, coping_id: String
) -> void:
	var cope: CopingEdge = model.copings.get(coping_id)
	if cope == null:
		return
	for span_value in cope.spans:
		var span: CopingSpan = span_value
		var edge := TopologyEdge.new()
		edge.id = "edge_%s_coping" % span.id
		edge.from_surface_id = surface_id
		edge.coping_id = cope.id
		edge.z_min = span.z_min
		edge.z_max = span.z_max
		edge.boundary = "coping"
		edge.u_gate = 1.0
		edge.transfer_target_id = span.partner_coping_id
		if not span.wall_id.is_empty():
			edge.kind = SimKinds.EdgeKind.SEAM
			edge.to_surface_id = span.wall_id
		elif span.coping_class == SimKinds.CopingClass.SUPPORT_SEAM:
			edge.kind = SimKinds.EdgeKind.SEAM
			edge.to_surface_id = span.support_patch_id
		else:
			edge.kind = SimKinds.EdgeKind.OPEN_COPING
			edge.to_surface_id = ""
		model.edges[edge.id] = edge


static func _bounds_from_poly(patch: SupportPatch) -> void:
	if patch.poly.is_empty():
		return
	patch.x_min = INF
	patch.x_max = -INF
	patch.z_min = INF
	patch.z_max = -INF
	for p in patch.poly:
		patch.x_min = minf(patch.x_min, p.x)
		patch.x_max = maxf(patch.x_max, p.x)
		patch.z_min = minf(patch.z_min, p.y)
		patch.z_max = maxf(patch.z_max, p.y)


static func _components(cells: Array) -> Array:
	var set := {}
	for c in cells:
		set[c] = true
	var out: Array = []
	var visited := {}
	for c in cells:
		if visited.has(c):
			continue
		var stack: Array = [c]
		var comp: Array = []
		visited[c] = true
		while not stack.is_empty():
			var cur: Vector2i = stack.pop_back()
			comp.append(cur)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = cur + d
				if set.has(n) and not visited.has(n):
					visited[n] = true
					stack.append(n)
		out.append(comp)
	return out


## Full compiled identity includes spawn, dimensions, exact footprint boundaries,
## derived bounds, every geometric sample (including rise), and topology gates.
static func _hash_model(model: ParkModel) -> String:
	var data := SimSnapshot.fields(model, [
		"name", "cell_w", "cell_h", "grid_w", "grid_h", "width", "depth", "spawn_x", "spawn_z",
		"spawn_height", "spawn_facing", "playable_mask",
	])
	if model.plaza != null:
		data["plaza"] = [model.plaza.hips, model.plaza.bank_width, PlazaBowl.TABLE,
				PlazaBowl.RIM_RISE, PlazaBowl.HIP_RISE, PlazaBowl.RUNOUT,
				model.plaza.box_width, PlazaBowl.BOX_TOP]
		if not model.plaza.rim_quarters.is_empty():
			data["rim_quarters"] = [model.plaza.rim_quarters, PlazaBowl.QUARTER_RADIUS, PlazaBowl.TOE, PlazaBowl.LIP]
		if not model.plaza.rim_walls.is_empty():
			data["rim_walls"] = [model.plaza.rim_walls, model.plaza.wall_radius(), PlazaBowl.WALL_HEIGHT]
	if model.wrap_x > 0.0:
		data["wrap_x"] = model.wrap_x
	if not model.practice_rail_id.is_empty():
		data["practice_rail"] = model.practice_rail_id
	data["version"] = SimSnapshot.VERSION
	data["pipes"] = {}
	for id in model.pipes:
		var item := SimSnapshot.fields(model.pipes[id], [
			"id", "side", "z_min", "z_max", "samples", "coping_id", "bound_x_min", "bound_x_max",
			"bound_h_min", "bound_h_max",
		])
		data.pipes[id] = item
	data["ramps"] = {}
	for id in model.ramps:
		var item := SimSnapshot.fields(model.ramps[id], [
			"id", "side", "z_min", "z_max", "samples", "coping_id", "bound_x_min", "bound_x_max",
			"bound_h_min", "bound_h_max",
		])
		data.ramps[id] = item
	data["rails"] = {}
	for id in model.rails:
		var item := SimSnapshot.fields(model.rails[id], [
			"id", "x_min", "x_max", "z", "top_height", "base_height", "layer",
		])
		if model.rails[id].depth_span != 0.0:
			# Dot assignment creates a StringName. Two interned names (span
			# and curb or banked) sort in process-dependent order on replay.
			# Keep the span with the regular String fields in the snapshot.
			item["depth_span"] = model.rails[id].depth_span
		if model.rails[id].curb:
			item.curb = true
		if model.rails[id].banked:
			item.banked = true
		data.rails[id] = item
	data["walls"] = {}
	for id in model.walls:
		var item := SimSnapshot.fields(model.walls[id], [
			"id", "source_pipe_id", "source_coping_id", "coping_span_id", "z_min", "z_max", "samples",
			"top_support_id", "upper_partner_pipe_id",
		])
		data.walls[id] = item
	data["patches"] = {}
	for id in model.patches:
		var item := SimSnapshot.fields(model.patches[id], [
			"id", "kind", "height", "base_height", "poly", "holes", "x_min", "x_max", "z_min", "z_max",
			"lethal",
		])
		data.patches[id] = item
	data["edges"] = {}
	for id in model.edges:
		var item := SimSnapshot.fields(model.edges[id], [
			"id", "kind", "from_surface_id", "to_surface_id", "coping_id", "u_gate", "z_min", "z_max",
			"boundary", "transfer_target_id",
		])
		data.edges[id] = item
	data["copings"] = {}
	for id in model.copings:
		var item := SimSnapshot.fields(model.copings[id], [
			"id", "pipe_id", "side", "coping_class", "z_min", "z_max", "height_samples",
			"support_patch_id", "shared_with_id", "outward_sign", "allows_hang",
		])
		item["spans"] = []
		for span in model.copings[id].spans:
			item.spans.append(SimSnapshot.fields(span, [
				"id", "coping_id", "z_min", "z_max", "coping_class", "effective_height_samples",
				"support_patch_id", "outward_deck_id", "wall_id", "partner_coping_id", "lip_owner_id",
				"outward_owner_id", "is_open_corridor",
			]))
		data.copings[id] = item
	return SimSnapshot.digest(data)
