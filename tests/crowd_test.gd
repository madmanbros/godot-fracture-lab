extends Node3D
const Baker = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")
const Crowd = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/crowd.gd")
const SOURCE := "res://models/Crate.glb"
const PIECES := 40
const COLS := 40

var failures := 0
var template: PackedScene
var models := []
var holder: Node3D
var crowd: Node3D
var per_model := 0
var spacing := 2.0
var camera := Camera3D.new()
var sun: DirectionalLight3D
var yaw := 0.12
var pitch := 0.86
var zoom := 1.0
var focus := Vector3.ZERO

func _ready():
	setup_view()
	if "--crowd-shot" in OS.get_cmdline_user_args(): run_shots()
	else: run_checks()

func setup_view():
	add_child(camera)
	camera.fov = 43
	camera.far = 5000
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("c2d0d5")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fffbf6")
	env.ambient_light_energy = 0.37
	camera.environment = env
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -32, 0)
	sun.light_energy = 0.49
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 180
	add_child(sun)
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(5000, 5000)
	plane.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("919b9c")
	mat.roughness = 1.0
	plane.material_override = mat
	add_child(plane)

func is_real() -> bool:
	return DisplayServer.get_name() != "headless"

func hidden_xf() -> Transform3D:
	return Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)

func orbit():
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var at := focus - right * spacing * 3.6 * zoom
	camera.position = at + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * spacing * 52 * zoom
	camera.look_at(at)

func make_template() -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(SOURCE, state) != OK: return false
	var src := doc.generate_scene(state) as Node3D
	if not src: return false
	var baker := Baker.new()
	var obj = baker.generate(src, PIECES, true, null, null, true)
	src.free()
	if not obj:
		print("bake failed: ", baker.error)
		return false
	var packed := PackedScene.new()
	var code := packed.pack(obj)
	obj.free()
	if code != OK: return false
	template = packed
	return true

func surface_total(model: Node3D) -> int:
	var total := 0
	for child in model.get_node("EditorPreview").get_children():
		if child is MeshInstance3D and child.mesh: total += child.mesh.get_surface_count()
	return total

func free_models():
	if is_instance_valid(holder): holder.free()
	holder = null
	models.clear()

func spawn(count: int) -> void:
	free_models()
	holder = Node3D.new()
	holder.name = "Models"
	add_child(holder)
	var rows := int(ceil(float(count) / COLS))
	for i in count:
		var item := template.instantiate() as Node3D
		var box: AABB = item.library.bounds
		if i == 0:
			spacing = maxf(box.size.x, maxf(box.size.y, box.size.z)) * 1.5
			per_model = surface_total(item)
		var center := box.get_center()
		center.y = box.position.y
		item.position = Vector3(i % COLS - COLS * 0.5 + 0.5, 0, i / COLS - rows * 0.5 + 0.5) * spacing - center
		holder.add_child(item)
		models.append(item)

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func all_visible() -> bool:
	for m in models:
		var p := m.get_node_or_null("EditorPreview") as Node3D
		if p == null or not p.visible: return false
	return true

func all_hidden() -> bool:
	for m in models:
		var p := m.get_node_or_null("EditorPreview") as Node3D
		if p == null or p.visible: return false
	return true

func all_owned(expected) -> bool:
	for m in models:
		if not m.has_meta(&"fracture_crowd"): return false
		var who = m.get_meta(&"fracture_crowd")
		if not is_instance_valid(who) or who != expected: return false
	return true

func all_unowned() -> bool:
	for m in models:
		if m.has_meta(&"fracture_crowd"): return false
	return true

func sum_visible() -> int:
	var total := 0
	for batch in crowd.batch_list:
		if batch != null: total += batch.mm.visible_instance_count
	return total

func check_counts(expected: int, tag: String) -> void:
	var share := {}
	for rec in crowd.records:
		for entry in rec.entries: share[entry.batch] = int(share.get(entry.batch, 0)) + 1
		break
	var ok := true
	var total := 0
	for batch in crowd.batch_list:
		if batch == null: continue
		var mm: MultiMesh = batch.mm
		var want: int = expected * int(share.get(batch.id, 0))
		total += mm.visible_instance_count
		if batch.count != want or mm.visible_instance_count != want: ok = false
		if mm.instance_count < batch.count: ok = false
		if batch.node.visible != (want > 0): ok = false
	if total != expected * per_model: ok = false
	check(ok, "%s: instance counts equal registered models (%d)" % [tag, expected])

func approx(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin) < 0.002 and a.basis.x.distance_to(b.basis.x) < 0.001 and a.basis.y.distance_to(b.basis.y) < 0.001 and a.basis.z.distance_to(b.basis.z) < 0.001

func drawn(entry: Dictionary) -> Transform3D:
	if not is_real(): return entry.xf
	return crowd.batch_list[entry.batch].mm.get_instance_transform(entry.index)

func verify_layout() -> bool:
	var real := is_real()
	for batch in crowd.batch_list:
		if batch == null: continue
		if batch.owners.size() != batch.count: return false
		if batch.mm.visible_instance_count != batch.count: return false
		for i in batch.owners.size():
			var entry: Dictionary = batch.owners[i]
			if entry.index != i: return false
			var rec: Dictionary = crowd.models.get(entry.model, {})
			if rec.is_empty() or not rec.entries.has(entry): return false
			if not entry.on:
				if entry.xf != hidden_xf(): return false
				if real and batch.mm.get_instance_transform(i).basis.x != Vector3.ZERO: return false
				continue
			var model: Node3D = rec.model
			if not is_instance_valid(model) or not model.is_visible_in_tree(): return false
			var expected: Transform3D = model.global_transform * entry.rel
			if not entry.xf.is_equal_approx(expected): return false
			if real and not approx(batch.mm.get_instance_transform(i), expected): return false
	return true

func covers_all() -> bool:
	for batch in crowd.batch_list:
		if batch == null: continue
		var box: AABB = batch.node.custom_aabb
		if batch.count == 0:
			if batch.node.visible: return false
			continue
		for entry in batch.owners:
			if not entry.on: continue
			if not box.encloses(entry.xf * batch.box): return false
	return true

func tight() -> bool:
	for batch in crowd.batch_list:
		if batch == null: continue
		if batch.node.custom_aabb.size.x > 1.5 * COLS * spacing: return false
	return true

func run_checks():
	var tree := get_tree()
	if not make_template():
		check(false, "bake source model")
		tree.quit(1)
		return
	# 500 copies without a crowd.
	spawn(500)
	check(all_visible() and all_unowned(), "500 without crowd: previews visible, unowned")
	crowd = Crowd.new()
	crowd.name = "Crowd"
	add_child(crowd)
	check(crowd.models.size() == 500, "500 picked up by late crowd (%d)" % crowd.models.size())
	check(all_owned(crowd) and all_hidden(), "500 owned and previews hidden")
	check_counts(500, "500")
	check(verify_layout(), "500 instances match model transforms")
	check(crowd.batch_list.size() == per_model, "one batch per model surface (%d)" % crowd.batch_list.size())
	check(crowd.get_child_count() == crowd.batch_list.size(), "only batch nodes under the crowd")
	remove_child(crowd)
	await tree.process_frame
	check(all_visible() and all_unowned(), "500 previews visible after removing crowd")
	check(crowd.models.is_empty() and crowd.get_child_count() == 0, "crowd cleared on exit")
	crowd.free()
	crowd = null
	free_models()
	# 1000 copies, late crowd, timed registration.
	spawn(1000)
	check(all_visible() and all_unowned(), "1000 without crowd: previews visible, unowned")
	var start := Time.get_ticks_usec()
	crowd = Crowd.new()
	crowd.name = "Crowd"
	add_child(crowd)
	var register_ms := (Time.get_ticks_usec() - start) * 0.001
	print("registration 1000 models: %.2f ms" % register_ms)
	check(register_ms < 150.0, "registration of 1000 models under 150 ms")
	check(crowd.models.size() == 1000, "1000 registered")
	check(all_owned(crowd) and all_hidden(), "1000 owned and previews hidden")
	check_counts(1000, "1000")
	check(verify_layout(), "1000 instances match model transforms")
	var headroom := true
	for batch in crowd.batch_list:
		if batch.mm.instance_count < 1000 or batch.mm.instance_count > 2048: headroom = false
	check(headroom, "multimesh reallocated with headroom (%d for 1000)" % crowd.batch_list[0].mm.instance_count)
	var sync_start := Time.get_ticks_usec()
	for i in 300: crowd._process(1.0 / 60.0)
	var sync_ms := (Time.get_ticks_usec() - sync_start) / 300000.0
	print("sync 1000 unchanged models: %.3f ms/frame" % sync_ms)
	check(sync_ms < 0.5, "per-frame sync for 1000 unchanged models under 0.5 ms")
	check(verify_layout(), "unchanged frames keep transforms")
	check(covers_all() and tight(), "custom AABB covers every drawn instance")
	# Moved model follows on the next sync.
	var mover: Node3D = models[123]
	var mover_entry: Dictionary = crowd.models[mover.get_instance_id()].entries[0]
	var before: Transform3D = drawn(mover_entry)
	mover.position.x += spacing * 2.0
	mover.rotation.y += 0.7
	crowd._process(1.0 / 60.0)
	check(drawn(mover_entry) != before and approx(drawn(mover_entry), mover.global_transform * mover_entry.rel) and verify_layout(), "moved model updates its instances")
	# Model visibility and parent visibility.
	var ghost: Node3D = models[456]
	var ghost_entry: Dictionary = crowd.models[ghost.get_instance_id()].entries[0]
	ghost.visible = false
	crowd._process(1.0 / 60.0)
	check(not ghost_entry.on and drawn(ghost_entry).basis.x == Vector3.ZERO and verify_layout(), "hidden model instances collapse")
	ghost.position.x += spacing * 2.0
	crowd._process(1.0 / 60.0)
	ghost.visible = true
	crowd._process(1.0 / 60.0)
	check(ghost_entry.on and verify_layout(), "shown model returns at its new position")
	holder.visible = false
	crowd._process(1.0 / 60.0)
	var off := true
	for batch in crowd.batch_list:
		for entry in batch.owners:
			if entry.on: off = false
	check(off and verify_layout(), "hiding the parent hides every model")
	holder.visible = true
	crowd._process(1.0 / 60.0)
	check(mover_entry.on and verify_layout(), "showing the parent restores every model")
	# Double register and competing managers.
	check(crowd.register(models[7]) == true and crowd.models.size() == 1000, "register twice is harmless")
	var second = Crowd.new()
	add_child(second)
	check(second.register(models[7]) == false and second.models.is_empty(), "another crowd rejects a taken model")
	second.enabled = false
	check(second.register(models[8]) == false, "disabled crowd rejects models")
	second.free()
	check(crowd.models.size() == 1000 and verify_layout(), "first crowd untouched by second")
	# Activation removes only that model's instances.
	var victim: Node3D = models[42]
	victim.activate()
	var old_preview := victim.get_node_or_null("EditorPreview") as Node3D
	check(victim.activated and crowd.models.size() == 999, "activation unregisters the model")
	check(not victim.has_meta(&"fracture_crowd") and (old_preview == null or old_preview.is_queued_for_deletion()), "activated model released")
	models.erase(victim)
	check_counts(999, "after activation")
	check(verify_layout(), "999 instances left after activation")
	check(all_hidden() and all_owned(crowd), "other 999 previews hidden and owned")
	check(crowd.register(victim) == false, "activated model cannot register")
	# Leaving the tree unregisters.
	var leaver: Node3D = models[10]
	holder.remove_child(leaver)
	models.erase(leaver)
	leaver.free()
	check(crowd.models.size() == 998 and verify_layout(), "model leaving tree unregisters")
	check_counts(998, "after leaving tree")
	# Odd cases: freed model, empty preview, missing preview.
	var dummy := Node3D.new()
	var dummy_preview := Node3D.new()
	dummy_preview.name = "EditorPreview"
	var dummy_mesh := MeshInstance3D.new()
	dummy_mesh.mesh = BoxMesh.new()
	dummy_preview.add_child(dummy_mesh)
	dummy.add_child(dummy_preview)
	add_child(dummy)
	dummy.position = Vector3(0, 50, 0)
	check(crowd.register(dummy) == true and not dummy_preview.visible and crowd.models.size() == 999, "foreign structured node accepted")
	dummy.free()
	crowd._process(1.0 / 60.0)
	check(crowd.models.size() == 998 and verify_layout(), "freed model pruned quietly")
	check_counts(998, "after pruning freed model")
	var empty_root := Node3D.new()
	var empty_preview := Node3D.new()
	empty_preview.name = "EditorPreview"
	empty_root.add_child(empty_preview)
	add_child(empty_root)
	check(crowd.register(empty_root) == true and not empty_preview.visible and crowd.models.size() == 999, "preview without meshes accepted")
	check(verify_layout() and sum_visible() == 998 * per_model, "empty preview adds no instances")
	empty_root.free()
	crowd._process(1.0 / 60.0)
	check(crowd.models.size() == 998, "empty model pruned quietly")
	var bare_root := Node3D.new()
	add_child(bare_root)
	check(crowd.register(bare_root) == false and crowd.models.size() == 998, "model without preview rejected")
	bare_root.free()
	# Removing the crowd restores every remaining preview.
	remove_child(crowd)
	await tree.process_frame
	check(all_visible() and all_unowned(), "998 previews restored after crowd removal")
	check(crowd.models.is_empty() and crowd.get_child_count() == 0, "crowd drops all records and batch nodes on exit")
	# Re-entry and models that join on their own.
	add_child(crowd)
	check(crowd.models.size() == 998 and all_owned(crowd) and all_hidden(), "crowd re-entering re-registers existing models")
	free_models()
	check(crowd.models.is_empty(), "freeing models unregisters them")
	spawn(60)
	check(crowd.models.size() == 60 and all_owned(crowd) and all_hidden(), "models added after crowd join by themselves")
	check_counts(60, "60")
	check(verify_layout(), "60 instances match model transforms")
	remove_child(crowd)
	crowd.free()
	crowd = null
	free_models()
	# Grow-only box, staggered shrink, batch release.
	spawn(1000)
	crowd = Crowd.new()
	crowd.name = "Crowd"
	add_child(crowd)
	check(crowd.models.size() == 1000 and all_hidden() and covers_all() and tight(), "box: 1000 registered inside a tight box")
	var keep: Node3D = models[0]
	var keep_entry: Dictionary = crowd.models[keep.get_instance_id()].entries[0]
	var keep_batch: Dictionary = crowd.batch_list[keep_entry.batch]
	var keep_box: AABB = keep_entry.xf * keep_batch.box
	var generous: AABB = keep_batch.node.custom_aabb
	for i in range(1, 1000): crowd.unregister(models[i])
	check(crowd.models.size() == 1 and keep_batch.mm.visible_instance_count == keep_batch.owners.size() and keep_batch.node.visible and covers_all(), "box: 999 unregistered, last instance still covered")
	check(keep_batch.node.custom_aabb == generous and keep_batch.shrink, "box: removal left the box alone and asked for a shrink")
	# A shrink is skipped on every frame where a model activated.
	var guard := 0
	while guard < 130:
		crowd._activation_frame = Engine.get_process_frames()
		await tree.process_frame
		guard += 1
	check(keep_batch.shrink and keep_batch.node.custom_aabb == generous, "box: no shrink while a model activates every frame")
	var frames := 0
	while keep_batch.shrink and frames < 130:
		await tree.process_frame
		frames += 1
	check(frames <= 120 and not keep_batch.shrink and keep_batch.node.custom_aabb.is_equal_approx(keep_box) and covers_all(), "box: shrink reached the exact box within 120 frames (%d)" % frames)
	# A model that moves far away grows the box again.
	keep.position.x += spacing * 200.0
	crowd._process(1.0 / 60.0)
	check(covers_all() and keep_batch.shrink, "box: far model is inside the box")
	# Two records whose models were freed outside the tree are pruned in the same frame.
	var loose_a := template.instantiate() as Node3D
	var loose_b := template.instantiate() as Node3D
	crowd.register(loose_a)
	crowd.register(loose_b)
	check(crowd.models.size() == 3, "box: two out-of-tree models registered")
	loose_a.free()
	loose_b.free()
	crowd._process(1.0 / 60.0)
	check(crowd.models.size() == 1 and verify_layout(), "box: two stale records pruned in one frame")
	# A model that leaves the tree draws itself again and rejoins when it comes back.
	holder.remove_child(keep)
	var keep_preview := keep.get_node("EditorPreview") as Node3D
	check(keep_preview.visible and crowd.models.is_empty(), "box: leaving the tree shows the preview")
	holder.add_child(keep)
	check(not keep_preview.visible and crowd.models.size() == 1, "box: coming back rejoins the crowd")
	# Empty batches are released after two seconds.
	holder.remove_child(keep)
	var waited := Time.get_ticks_msec()
	while Time.get_ticks_msec() - waited < 5000:
		OS.delay_msec(50)
		await tree.process_frame
	var live := 0
	for batch in crowd.batch_list:
		if batch != null: live += 1
	check(live == 0 and crowd.batches.is_empty() and crowd.get_child_count() == 0 and not crowd.is_processing(), "box: unused batches released")
	holder.add_child(keep)
	check(crowd.models.size() == 1 and covers_all(), "box: batch rebuilt after release")
	remove_child(crowd)
	crowd.free()
	crowd = null
	free_models()
	# Real models: a shrink never lands on a frame where a model activated, and cannot be starved.
	spawn(2000)
	crowd = Crowd.new()
	crowd.name = "Crowd"
	add_child(crowd)
	# Models 0..1000 leave the crowd; the rest are activated one per frame from 1001 on, so the
	# rows that stay behind shrink the box in z.
	for i in range(0, 1001): crowd.unregister(models[i])
	var live_batch: Dictionary = crowd.batch_list[0]
	var live_generous: AABB = live_batch.node.custom_aabb
	var guarded := true
	for i in 130:
		models[1001 + i].activate()
		await tree.process_frame
		if live_batch.node.custom_aabb != live_generous: guarded = false
	check(guarded and live_batch.shrink, "real models: no shrink while one activates every frame")
	# Five skipped slots (600 frames) at most: the fallback rebuilds on the fifth.
	var starved := 0
	while live_batch.shrink and starved < 500:
		models[1131 + starved].activate()
		await tree.process_frame
		starved += 1
	check(not live_batch.shrink and live_batch.node.custom_aabb.size.z < live_generous.size.z * 0.6 and covers_all(), "real models: a steady stream of activations cannot starve the shrink (%d frames)" % starved)
	remove_child(crowd)
	crowd.free()
	crowd = null
	free_models()
	await tree.process_frame
	print("crowd test: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	tree.quit(failures)

func wait_frames(n: int):
	for i in n: await get_tree().process_frame

func capture(path: String):
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(ProjectSettings.globalize_path(path))

func compare(a: Image, b: Image) -> Dictionary:
	if a.get_size() != b.get_size(): return {"max": 1.0, "mean": 1.0, "size": "%s vs %s" % [a.get_size(), b.get_size()]}
	var max_diff := 0.0
	var total := 0.0
	var count := 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			var d := maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), maxf(absf(ca.b - cb.b), absf(ca.a - cb.a))))
			if d > max_diff: max_diff = d
			total += d
			count += 1
	return {"max": snappedf(max_diff, 0.0001), "mean": snappedf(total / count, 0.000001), "samples": count}

func run_shots():
	var tree := get_tree()
	if not make_template():
		check(false, "bake source model")
		tree.quit(1)
		return
	yaw = 0.12
	pitch = 0.86
	zoom = 1.0
	spawn(1000)
	orbit()
	await wait_frames(8)
	await capture("user://crowd_ref.png")
	var start := Time.get_ticks_usec()
	crowd = Crowd.new()
	crowd.name = "Crowd"
	add_child(crowd)
	var register_ms := (Time.get_ticks_usec() - start) * 0.001
	await wait_frames(8)
	await capture("user://crowd_test.png")
	var sync_start := Time.get_ticks_usec()
	for i in 120: crowd._process(1.0 / 60.0)
	var sync_ms := (Time.get_ticks_usec() - sync_start) / 120000.0
	var ref := Image.load_from_file(ProjectSettings.globalize_path("user://crowd_ref.png"))
	var test := Image.load_from_file(ProjectSettings.globalize_path("user://crowd_test.png"))
	var report := compare(ref, test)
	print("render compare: ", report, " batches=", crowd.batch_list.size(), " instances=", sum_visible(), " models=", crowd.models.size())
	print("rendered registration 1000 models: %.2f ms, sync: %.3f ms/frame" % [register_ms, sync_ms])
	check(crowd.models.size() == 1000 and all_hidden(), "1000 models drawn by the crowd on screen")
	check(verify_layout(), "rendered multimesh transforms match the models")
	check(report.max < 0.02, "crowd render matches the uncrowded reference")
	tree.quit(failures)
