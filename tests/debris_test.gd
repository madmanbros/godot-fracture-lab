extends Node3D
const Debris = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/debris.gd")
const Baker = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")
const MODELS := 40
const PIECES := 50
const LIMIT := 300

class Joiner extends Node3D:
	var joined := 0
	func _ready(): add_to_group(&"fracture_models")
	func join_services(): joined += 1

var failures := 0
var budget: Node
var models := []
var template: PackedScene
var model_bounds := AABB()

func _ready():
	_bake()
	if template == null:
		get_tree().quit(1)
		return
	_run()

func _bake():
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file("res://models/Crate.glb", state) != OK:
		check(false, "load Crate.glb")
		return
	var source := doc.generate_scene(state) as Node3D
	var baker := Baker.new()
	var baked: Node3D = baker.generate(source, PIECES, true, null, null, false)
	source.free()
	if baked == null:
		check(false, "bake 50 pieces: " + baker.error)
		return
	model_bounds = baked.bounds
	template = PackedScene.new()
	if template.pack(baked) != OK:
		check(false, "pack template")
		template = null
	baked.free()

func _run() -> void:
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.02
	add_child(floor_body)

	var joiner := Joiner.new()
	add_child(joiner)
	budget = Debris.new()
	# Exercise the original exact-cap policy separately from automatic parking.
	budget.keep_rubble=false
	budget.max_bodies = 0
	add_child(budget)
	check(budget.is_in_group(&"fracture_debris"), "joins fracture_debris")
	var probe := Debris.new()
	add_child(probe)
	check(joiner.joined == 2, "managers call join_services on existing models")
	probe.free()
	joiner.free()
	_bench_track()

	# Age gate: over the cap but under the hard limit, only bodies older than 0.75 s may go.
	budget.max_bodies = 40
	models = _spawn(1)
	_collapse()
	await _drained()
	check(budget.tracked == PIECES and budget.despawned == 0, "young bodies are not despawned")
	for i in 20: await get_tree().physics_frame
	check(budget.tracked == PIECES and budget.despawned == 0, "age gate holds before 0.75 s (%d/%d)" % [budget.tracked, budget.despawned])
	await _aged()
	await _settle(240)
	check(budget.tracked == 40 and budget.despawned == PIECES - 40, "cap settles after the age gate (%d/%d)" % [budget.tracked, budget.despawned])
	budget.max_bodies = 10
	await _settle(240)
	check(budget.tracked == 10 and budget.despawned == PIECES - 10, "small cap settles (%d/%d)" % [budget.tracked, budget.despawned])
	check(_all_live(), "small cap loose lists live")
	_free_models()

	# Hard limit: a burst far above the cap loses its excess whatever the age, at a bounded rate.
	budget.max_bodies = 100
	models = _spawn(MODELS)
	_collapse()
	var hard: int = budget.hard_limit()
	var peak := 0
	var worst_drop := 0
	var last_despawned: int = budget.despawned
	# Sampled at process_frame: after this frame's releases, before the debris pass.
	var guard := 0
	while _releasing() > 0 and guard < 3000:
		await get_tree().process_frame
		guard += 1
		peak = maxi(peak, budget.tracked)
		worst_drop = maxi(worst_drop, budget.despawned - last_despawned)
		last_despawned = budget.despawned
	for i in 8:
		await get_tree().process_frame
		peak = maxi(peak, budget.tracked)
		worst_drop = maxi(worst_drop, budget.despawned - last_despawned)
		last_despawned = budget.despawned
	check(peak > hard, "the burst went past the hard limit (%d > %d)" % [peak, hard])
	check(worst_drop <= 128 + 512, "no frame despawns more than the two passes allow (%d)" % worst_drop)
	check(budget.tracked <= hard and budget.tracked >= 100 and budget.despawned >= MODELS * PIECES - hard, "the hard pass brought the burst back to the hard limit (%d <= %d)" % [budget.tracked, hard])
	await _aged()
	await _settle(240)
	check(budget.tracked == 100, "settles at the cap after the burst (%d)" % budget.tracked)
	for i in 2: await get_tree().process_frame
	check(_all_live(), "loose lists live after the hard limit")
	_free_models()

	# Unlimited mode.
	budget.max_bodies = 0
	check(budget.tracked == 0, "freeing models clears tracked")
	var base: int = budget.despawned
	models = _spawn(MODELS)
	_collapse()
	await _drained()
	check(budget.tracked == MODELS * PIECES, "unlimited tracks everything (%d)" % budget.tracked)
	check(_loose_total() == MODELS * PIECES and _all_live(), "unlimited loose lists live")
	var m1: Node3D = models[1]
	var first: RigidBody3D = m1.loose[0]
	budget.track(m1, first)
	budget.track(m1, first)
	check(budget.tracked == MODELS * PIECES, "duplicate track ignored")
	var temp := RigidBody3D.new()
	m1.add_child(temp)
	budget.track(m1, temp)
	budget.drop(m1, temp)
	check(is_instance_valid(temp) and budget.tracked == MODELS * PIECES, "drop keeps body alive")
	temp.free()
	for i in 60: await get_tree().physics_frame
	check(budget.tracked == MODELS * PIECES and budget.despawned == base and _all_live(), "unlimited tracks and frees nothing")

	# Freed model and untrack on a freed reference.
	var lost: Node3D = models.pop_front()
	lost.free()
	check(budget.tracked == (MODELS - 1) * PIECES, "freeing a model removes its bodies (%d)" % budget.tracked)
	budget.untrack(lost)
	check(budget.tracked == (MODELS - 1) * PIECES, "untrack on a freed model is safe")
	_free_models()
	check(budget.tracked == 0, "all models freed -> tracked zero")

	# Full collapse under the global cap.
	budget.max_bodies = LIMIT
	base = budget.despawned
	models = _spawn(MODELS)
	_collapse()
	await _drained()
	print("INFO collapse tracked=", budget.tracked, " despawned=", budget.despawned)
	await _aged()
	await _settle(240)
	check(budget.tracked == LIMIT, "budget settles at %d (%d)" % [budget.tracked, LIMIT])
	check(budget.despawned == base + MODELS * PIECES - LIMIT, "despawned %d bodies" % budget.despawned)
	for i in 2: await get_tree().process_frame
	check(_all_live(), "budget loose lists contain only live bodies")

	# Hit the settled models again; stale debris entries must not be touched.
	for m in models:
		var center: Vector3 = m.to_global(m.bounds.get_center())
		m.receive_impact("explosion", center, Vector3.UP, 320.0, null, 2.5)
		m.blast(m.bounds.get_center(), false, 320.0)
	await _drained()
	await _frames(4)
	check(_all_live(), "loose lists live after rehit")
	await _aged()
	await _settle(180)
	check(budget.tracked <= LIMIT, "budget holds after rehit (%d)" % budget.tracked)
	for i in 2: await get_tree().process_frame
	check(_all_live(), "loose lists live after rehit settle")
	budget.max_bodies = 100
	await _settle(180)
	check(budget.tracked == 100, "lowering the cap trims further (%d)" % budget.tracked)
	for i in 2: await get_tree().process_frame
	check(_all_live(), "loose lists live after cap change")
	_free_models()

	check(budget.tracked == 0, "final tracked zero")
	budget.keep_rubble=true
	budget.max_bodies=8
	models=_spawn(1)
	_collapse()
	await _drained()
	await _frames(300)
	var m=models[0]
	check(m.stationary_count+m.loose.size()==PIECES,"all original fragments accounted for")
	check(m.stationary_count>=PIECES-8 and m.rubble_root.get_child_count()==m.stationary_count,"parked meshes survive overflow")
	for view in m.rubble_root.get_children():
		if not view is MeshInstance3D or not view.is_visible_in_tree() or view.mesh==null:
			check(false,"parked view lost its mesh")
	_free_models()
	print("DEBRIS TEST ", "PASS" if failures == 0 else "FAIL %d" % failures, " despawned=", budget.despawned)
	get_tree().quit(failures)

func _bench_track():
	var holder := Node3D.new()
	var count := 2000
	var bodies := []
	for i in count: bodies.append(RigidBody3D.new())
	budget.max_bodies = 0
	var total := 0
	var rounds := 5
	for round in rounds:
		var start := Time.get_ticks_usec()
		for b in bodies: budget.track(holder, b)
		total += Time.get_ticks_usec() - start
		budget.untrack(holder)
	for b in bodies: b.free()
	holder.free()
	check(budget.tracked == 0, "track benchmark cleans up")
	print("BENCH track_usec_per_call %.2f (%d calls)" % [float(total) / (count * rounds), count * rounds])

func _spawn(count: int) -> Array:
	var out := []
	var cols := 8
	var spacing := maxf(2.4, maxf(model_bounds.size.x, model_bounds.size.z) + 0.7)
	var rows := int(ceil(float(count) / cols))
	for i in count:
		var m: Node3D = template.instantiate()
		m.name = "M%d" % i
		m.position = Vector3((i % cols - (cols - 1) * 0.5) * spacing, -model_bounds.position.y + 0.03, (i / cols - (rows - 1) * 0.5) * spacing)
		add_child(m)
		out.append(m)
	return out

func _collapse():
	for m in models: m.blast(m.bounds.get_center(), true)

func _free_models():
	for m in models:
		if is_instance_valid(m): m.free()
	models.clear()

func _frames(count: int) -> void:
	for i in count: await get_tree().process_frame

func _settle(max_frames: int) -> void:
	for i in max_frames:
		if budget.max_bodies <= 0 or budget.tracked <= budget.max_bodies: return
		await get_tree().physics_frame

# Pieces are released over several frames, so a collapse is not finished when blast() returns.
func _releasing() -> int:
	var total := 0
	for m in models:
		if is_instance_valid(m): total += m.releasing()
	return total

func _drained() -> void:
	for i in 3000:
		if _releasing() == 0: return
		await get_tree().physics_frame

# The age gate needs 0.75 s of wall time and 45 physics frames. A headless run has no frame limit
# (a frame without moving bodies takes microseconds), so wait on the clock, then on frames.
func _aged() -> void:
	OS.delay_msec(800)
	for i in 60: await get_tree().physics_frame

func _loose_total() -> int:
	var total := 0
	for m in models:
		if not is_instance_valid(m): return -1
		total += m.loose.size()
	return total

func _all_live() -> bool:
	var total := 0
	for m in models:
		if not is_instance_valid(m):
			check(false, "model freed unexpectedly")
			return false
		for b in m.loose:
			if not is_instance_valid(b) or b.is_queued_for_deletion():
				check(false, "dead loose body in %s" % m.name)
				return false
			total += 1
		for id in m.debris:
			var body = m.debris[id].body
			if not is_instance_valid(body) or body.is_queued_for_deletion():
				check(false, "dead debris body %s in %s" % [id, m.name])
				return false
	if total != budget.tracked:
		check(false, "loose total %d != tracked %d" % [total, budget.tracked])
		return false
	return true

func check(ok: bool, label: String):
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

