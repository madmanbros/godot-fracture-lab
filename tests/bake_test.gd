extends Node3D
# Bake save and load round trip. A generated model saved to a scene and loaded back must keep its
# library, its bake settings and its behaviour. A library without the baked support arrays must
# get the same support graph from the runtime fallback.
const Baker = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")
const PATH := "user://silent_destruction_bake_test.scn"
const COUNT := 40

var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func bake(count: int, chip: bool) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_file("res://models/Crate.glb", state)
	var src := doc.generate_scene(state) as Node3D
	var obj: Node3D = Baker.new().generate(src, count, true, null, null, chip)
	src.free()
	return obj

func same_lists(a: Array, b: Array) -> bool:
	if a.size() != b.size(): return false
	for i in a.size():
		var x: PackedInt32Array = a[i]
		var y: PackedInt32Array = b[i]
		if x != y: return false
	return true

func top_id(m) -> String:
	var best := ""
	var highest := -INF
	for id in m.parts:
		var y: float = m.parts[id].box.get_center().y
		if y > highest:
			highest = y
			best = id
	return best

# Strikes the highest attached piece with full strength. Returns [attached pieces, loose pieces].
func break_top(m) -> Array:
	m.release_budget_ms = 0.0
	m.activate()
	var id := top_id(m)
	m.strike(id, m.parts[id].box.get_center(), Vector3.DOWN, 100.0)
	return [m.parts.size(), m.loose.size()]

func finish() -> void:
	print("BAKE TEST ", "PASS" if failures == 0 else "FAIL %d" % failures)
	get_tree().quit(failures)

func _ready() -> void:
	if FileAccess.file_exists(PATH): DirAccess.remove_absolute(PATH)
	var baker := Baker.new()
	var obj := bake(COUNT, true)
	check(obj != null and obj.library != null, "the baker generates a model with a library")
	if obj == null or obj.library == null:
		finish()
		return
	obj.automatic_services=true
	obj.click_to_break = true
	obj.invulnerable = false
	obj.break_impulse = 90.0
	obj.chip_impulse = 9.0
	var lib: Resource = obj.library
	check(lib.adj.size() == COUNT and lib.forest.size() == COUNT and lib.anchored.size() == COUNT, "the baked library carries its support arrays (%d/%d/%d)" % [lib.adj.size(), lib.forest.size(), lib.anchored.size()])
	check(lib.links.size() == COUNT and lib.anchors.size() > 0, "every piece has a link entry and there are anchors (%d/%d)" % [lib.links.size(), lib.anchors.size()])
	check(baker.save_model(obj, PATH) == OK and ResourceLoader.exists(PATH), "the model saves to a scene")
	var scene: PackedScene = load(PATH)
	var loaded = scene.instantiate() if scene else null
	check(loaded != null and loaded.library != null, "the scene loads with a library")
	if loaded == null or loaded.library == null:
		obj.free()
		finish()
		return
	var l: Resource = loaded.library
	check(l.meshes.size() == lib.meshes.size() and l.centers.size() == lib.centers.size() and l.hierarchy.size() == lib.hierarchy.size() and l.hulls.size() == lib.hulls.size() and l.batches.size() == lib.batches.size(), "meshes, centres, hierarchy, hulls and batches survive (%d/%d/%d/%d/%d)" % [l.meshes.size(), l.centers.size(), l.hierarchy.size(), l.hulls.size(), l.batches.size()])
	check(l.links.size() == lib.links.size() and l.anchors.size() == lib.anchors.size(), "links and anchors survive (%d/%d)" % [l.links.size(), l.anchors.size()])
	check(l.adj.size() == lib.adj.size() and l.forest == lib.forest and l.anchored == lib.anchored, "the support arrays survive")
	check(l.bounds.is_equal_approx(lib.bounds), "the bounds survive")
	check(l.intact_shape is ConcavePolygonShape3D and l.intact_shape.get_faces().size() == lib.intact_shape.get_faces().size(), "the intact collision shape survives (%d faces)" % l.intact_shape.get_faces().size())
	check(l.tint.is_equal_approx(lib.tint), "the tint survives (%s)" % str(l.tint))
	check(loaded.click_to_break and not loaded.invulnerable and is_equal_approx(loaded.break_impulse, 90.0) and is_equal_approx(loaded.chip_impulse, 9.0) and loaded.chipping and loaded.allow_secondary and loaded.initial_count == COUNT, "the bake settings survive")
	var second = scene.instantiate()
	check(second.library == loaded.library, "two instances of the scene share one library")
	second.free()
	add_child(loaded)
	await get_tree().process_frame
	check(loaded.automatic_services and get_tree().get_nodes_in_group("fracture_debris").size()==1 and get_tree().get_nodes_in_group("fracture_warm").size()==1,"automatic level services")
	await get_tree().physics_frame
	var normal := break_top(loaded)
	check(normal[1] >= 1 and normal[0] < COUNT, "the loaded model breaks (%d attached, %d loose)" % [normal[0], normal[1]])
	loaded.free()
	# A library baked before the support arrays existed: the runtime fallback must give the same graph.
	var fresh: PackedScene = ResourceLoader.load(PATH, "", ResourceLoader.CACHE_MODE_IGNORE)
	var old = fresh.instantiate()
	var old_lib: Resource = old.library
	old_lib.adj = []
	old_lib.forest = PackedInt32Array()
	old_lib.anchored = PackedByteArray()
	add_child(old)
	await get_tree().physics_frame
	var fallback := break_top(old)
	check(old.support != null and old.support.count == COUNT, "the fallback graph covers every piece (%d)" % (old.support.count if old.support != null else -1))
	check(same_lists(old.support.adj, lib.adj) and old.support.forest == lib.forest and old.support.anchored == lib.anchored, "the fallback graph equals the baked graph")
	check(fallback == normal, "the old library breaks the same way (%s against %s)" % [str(fallback), str(normal)])
	old.free()
	obj.free()
	DirAccess.remove_absolute(PATH)
	check(not FileAccess.file_exists(PATH), "the test scene is removed again")
	finish()

