extends Node3D
# Checks for the shared release budget: hits on intact models are deferred when a frame has no
# budget left, a lone strike still answers at once, no frame stalls the queue, and the time one
# frame spends stays within the budget plus one piece.
#   Godot --headless --fixed-fps 60 --path <project> tests/budget_test.tscn
const Structure = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/structure.gd")
const Baker = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")
const PIECES := 50
const BUDGET_USEC := 4000

var failures := 0
var template: PackedScene
var holder: Node3D
var spacing := 1.0


func _ready() -> void:
	_bake()
	if template == null:
		check(false, "bake source model")
		get_tree().quit(1)
		return
	await _run()
	get_tree().quit(failures)


func _bake() -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file("res://models/Beacon.glb", state) != OK: return
	var src := doc.generate_scene(state) as Node3D
	var baker := Baker.new()
	var baked = baker.generate(src, PIECES, true, null, null, true)
	src.free()
	if baked == null: return
	template = PackedScene.new()
	if template.pack(baked) != OK:
		template = null
	baked.free()


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1


func _spawn(count: int, cols: int) -> Array:
	if is_instance_valid(holder): holder.free()
	holder = Node3D.new()
	add_child(holder)
	var out := []
	var probe = template.instantiate()
	var box: AABB = probe.library.bounds
	spacing = maxf(box.size.x, maxf(box.size.y, box.size.z)) * 1.55
	probe.free()
	var rows := count / cols
	for i in count:
		var m = template.instantiate()
		var center: Vector3 = box.get_center()
		center.y = box.position.y
		m.position = Vector3(i % cols - (cols - 1) * 0.5, 0, i / cols - (rows - 1) * 0.5) * spacing - center
		holder.add_child(m)
		out.append(m)
	return out


func _owed(models: Array) -> int:
	var total := 0
	for m in models: total += m.releasing()
	return total


func _loose(models: Array) -> int:
	var total := 0
	for m in models: total += m.loose.size()
	return total


func _run() -> void:
	# A lone strike on an idle frame detaches its piece inside the call.
	var one := _spawn(1, 1)
	await get_tree().physics_frame
	await get_tree().physics_frame
	one[0].strike("@intact", one[0].bounds.get_center(), Vector3.DOWN, 100.0)
	check(one[0].activated and one[0].loose.size() >= 1, "a lone strike on an idle frame detaches its piece at once")

	# 100 intact models hit by damage_world in one frame: the first few apply at once, the rest are
	# queued and replayed over the next frames.
	var models := _spawn(100, 10)
	await get_tree().physics_frame
	var at := Vector3(0.0, spacing * 0.5, 0.0)
	for m in models: m.damage_world(at, Vector3.DOWN, 2000.0, m.intact_body)
	var at_once := 0
	for m in models:
		if m.activated: at_once += 1
	check(at_once > 0 and at_once < 100, "damage_world on 100 intact models applies only the first few at once (%d)" % at_once)
	var frames := 0
	var worst_spent := 0
	while frames < 400 and _owed(models) > 0:
		await get_tree().physics_frame
		frames += 1
		worst_spent = maxi(worst_spent, Structure._slice_spent)
	var all_hit := true
	for m in models:
		if not m.activated or m.loose.is_empty(): all_hit = false
	check(all_hit and frames > 1, "queued hits are replayed over the next frames (%d frames)" % frames)
	check(worst_spent <= BUDGET_USEC + 1500, "no frame spends more than the budget plus one piece (%d usec)" % worst_spent)

	# Twelve full collapses in one frame: the queue never stalls, whatever the budget.
	models = _spawn(12, 4)
	await get_tree().physics_frame
	await get_tree().physics_frame
	for m in models: m.blast(m.bounds.get_center(), true)
	var stalled := false
	var last := -1
	frames = 0
	while frames < 600 and _owed(models) > 0:
		await get_tree().physics_frame
		frames += 1
		var total := _loose(models)
		if total == last: stalled = true
		last = total
	check(not stalled and frames > 1 and frames < 600, "no frame stalls the queue (%d frames)" % frames)
	check(_loose(models) == 12 * PIECES, "every piece is released (%d)" % _loose(models))

	# Budget 0 is the old behaviour: everything is released inside the call.
	models = _spawn(3, 3)
	for m in models: m.release_budget_ms = 0.0
	await get_tree().physics_frame
	for m in models: m.blast(m.bounds.get_center(), true)
	check(_loose(models) == 3 * PIECES and _owed(models) == 0, "budget 0 releases everything inside the call")
	print("BUDGET TEST ", "PASS" if failures == 0 else "FAIL %d" % failures)
