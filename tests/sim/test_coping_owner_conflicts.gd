extends RefCounted
## Simultaneous contacts on a single span may repeat their owner, but the deck
## and coping cannot both claim that crossing. Distinct crossings stay separate.

func run() -> bool:
	var rows := "====)))####====\n====)))####====\n=@==)))####====\n"
	var model := IdlCompiler.compile_text("ssk 2\n---\nlayer 0\nheight 0\n" + rows)
	if not model.is_valid():
		return false
	var query := SurfaceQuery.new(model)
	var pipe: PipeSurface = model.pipes[model.all_pipe_ids()[0]]
	var z := model.depth * 0.5
	var edge: CopingEdge = model.copings[pipe.coping_id]
	var span := edge.span_at_z(z)
	var lip_x := pipe.coping_x_at(z)
	var h := pipe.height_at_theta(z, PI * 0.5)
	var source := {"kind": "deck", "surface_id": span.outward_deck_id, "t": 0.5}
	var lip := query.annotate_contact_ownership(source, Vector3(lip_x, z, h))
	var deck := query.annotate_contact_ownership(source, Vector3(lip_x + SimTolerances.CAPSULE_RADIUS * 2, z, h))
	if lip.role != SimKinds.ContactRole.LIP_COLUMN or deck.role != SimKinds.ContactRole.OUTWARD_DECK:
		push_error("Fixture did not provide distinguishable lip and deck owners")
		return false
	var conflict := SurfaceQuery.conflicting_coping_owners([lip, deck])
	if conflict.is_empty() or conflict.span != span.id or conflict.first != pipe.id or conflict.second != span.outward_deck_id:
		push_error("A competing deck claim at the coping instant was missed")
		return false
	var later := deck.duplicate()
	later.t += 0.1
	var corridor := deck.duplicate()
	corridor.role = SimKinds.ContactRole.OPEN_CORRIDOR
	var other_span := deck.duplicate()
	other_span.coping_span_id = "other_span"
	for contacts in [[lip, lip.duplicate()], [lip, later], [lip, corridor], [lip, other_span]]:
		if not SurfaceQuery.conflicting_coping_owners(contacts).is_empty():
			push_error("Independent or repeated ownership was flagged as contested")
			return false
	return true
