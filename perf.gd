extends Node3D
# Performance gate for Fracture Lab 1.6.
#   headless: Godot --headless --fixed-fps 60 --path <project> perf.tscn
#   rendered: Godot --fixed-fps 60 --position -2400,0 --resolution 1280x800 --path <project> perf.tscn -- --perf-render
#   slower hardware: add  -- --perf-scale=1.5  (multiplies every millisecond limit)
# Every measurement prints: PERF <scenario> <variant> <key>=<value> ...
# A limit name is <scenario>.<variant>.<key>; * matches any run of characters.
# Each measurement matching a limit is checked (value <= max). Exit code = failed checks.
# A failed frame-gap check (worst_ms, worst_run_ms, worst_after_ms, first_ms, phys_worst_ms) makes the
# scenario run again at once, up to three runs in all: one slow frame can come from the machine.
# Each frame-gap check is judged on its best value, every other check on the first run only.
# PERF summary prints the retries; more than MAX_RETRIES across the gate fails it.
# A noisy machine (preflight) still prints every measurement and check, and exits 99.
# PARENT: tune the limits below. Nothing else needs editing to change a budget.
# Calibrated on a quiet machine: 1.5 x the worst of fifteen runs for timings, and one 60 Hz frame for
# frame-gap checks (16.7 ms) while the worst measured frame is under 12 ms, otherwise 1.5 x the worst.
# Counts (tracked, tracked_max, draw_calls) are exact.
const LIMITS := {
	"intact_1000.*.avg_ms": 0.32,
	"intact_1000.*.p95_ms": 0.43,
	"intact_1000.*.worst_ms": 10.0,
	"activate.*_50.call_ms": 6.1,
	"activate.*_250.call_ms": 16.0,
	"activate.*_1000.call_ms": 61.3,
	"strike.*_50.call_ms": 0.55,
	"strike.*_50.worst_ms": 8.0,
	"strike.*_250.call_ms": 0.66,
	"strike.*_250.worst_ms": 8.0,
	"strike.*_1000.call_ms": 0.46,
	"strike.*_1000.worst_ms": 12.0,
	"chip.*_50.call_ms": 3.67,
	"chip.*_250.call_ms": 4.59,
	"chip.*_1000.call_ms": 3.48,
	"blast.*_50.call_ms": 5.91,
	"blast.*_50.worst_ms": 8.0,
	"blast.*_250.call_ms": 6.38,
	"blast.*_250.worst_ms": 12.0,
	"blast.*_1000.call_ms": 10.57,
	"blast.*_1000.worst_ms": 16.7,
	"collapse.*_50.call_ms": 4.78,
	"collapse.*_50.worst_ms": 8.0,
	"collapse.*_250.call_ms": 5.96,
	"collapse.*_250.worst_ms": 15.0,
	"collapse.*_1000.call_ms": 11.63,
	"collapse.*_1000.worst_ms": 16.7,
	"one_by_one.Beacon_250.worst_strike_ms": 2.57,
	"one_by_one.Beacon_250.total_ms": 324.0,
	"one_by_one.Beacon_250.worst_run_ms": 15.0,
	"one_by_one.Beacon_250.worst_after_ms": 15.0,
	"one_by_one.Beacon_1000.worst_strike_ms": 1.89,
	"one_by_one.Beacon_1000.total_ms": 3748.0,
	# One run of fifteen measured 16.7 ms here; the other fourteen measured about 6 ms.
	"one_by_one.Beacon_1000.worst_run_ms": 25.0,
	"one_by_one.Beacon_1000.worst_after_ms": 16.7,
	"activate.*_50_warm.call_ms": 0.60,
	"activate.*_250_warm.call_ms": 2.58,
	"activate.*_1000_warm.call_ms": 10.46,
	"strike.*_1000_warm.call_ms": 0.45,
	"strike.*_1000_warm.worst_ms": 15.0,
	"blast.*_1000_warm.worst_ms": 16.7,
	"field_blast.none.call_ms": 6.97,
	"field_blast.none.worst_ms": 28.9,
	"field_blast.none.phys_worst_ms": 9.0,
	"field_blast.none.drain_frames": 57.0,
	"field_blast.capped.call_ms": 7.49,
	"field_blast.capped.worst_ms": 22.4,
	"field_blast.capped.phys_worst_ms": 8.0,
	"field_blast.capped.tracked_max": 1300.0,
	"field_blast.capped.drain_frames": 53.0,
	"debris_cap.*.worst_ms": 20.65,
	"debris_cap.*.settle_frames": 74.0,
	"debris_cap.*.tracked": 300.0,
	"debris_cap.*.tracked_max": 400.0,
	"field_one_by_one.*.first_ms": 16.0,
	"field_one_by_one.*.p99_ms": 9.33,
	"field_one_by_one.*.worst_ms": 16.7,
	"render_intact.field.draw_calls": 40.0,
	"render_collapse.Beacon_1000.draw_calls": 6000.0
}
const Baker = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")
const ADDON := "res://addons/Fracture Lab 1.6 - GODOT BETA/"
const MODELS := ["Beacon", "Crate", "Seat"]
const COUNTS := [50, 250, 1000]
const FIELD_SIZE := 1000
const FIELD_COLS := 40
const WARM := 2
const Damage = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/damage.gd")

const RETRY_METRICS := ["worst_ms", "worst_run_ms", "worst_after_ms", "first_ms", "phys_worst_ms"]
const MAX_RETRIES := 1
const QUIET_RATIO := 1.5

var templates := {}
var results := {}
var retries := 0
var limit_scale := 1.0
var emitted := PackedStringArray()   # keys written by emit() during the current scenario run
var spacing := 1.0
var early: Node
var late: Node

# Stamps the first and last physics callback of a frame, so script callbacks can be told apart
# from the physics engine step.
class Stamp:
	extends Node
	var late := false
	var first_phys := 0
	var last_phys := 0
	func _ready() -> void:
		process_physics_priority = 1000 if late else -1000
	func _physics_process(_dt: float) -> void:
		if late: last_phys = Time.get_ticks_usec()
		else: first_phys = Time.get_ticks_usec()

func _ready() -> void:
	early = Stamp.new()
	late = Stamp.new()
	late.late = true
	add_child(early)
	add_child(late)
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--perf-scale="): continue
		var text := arg.get_slice("=", 1)
		if text.is_valid_float() and text.to_float() > 0.0:
			limit_scale = text.to_float()
			print("PERF scale=%s" % limit_scale)
		else:
			push_warning("perf: ignoring " + arg)
	if "--perf-render" in OS.get_cmdline_user_args(): await run_render()
	else: await run_gate()

func fmt(value) -> String:
	if value is float: return "%.3f" % value
	return str(value)

func ms(usec: int) -> float:
	return usec * 0.001

func average(values: PackedFloat32Array) -> float:
	var total := 0.0
	for v in values: total += v
	return total / maxf(1.0, values.size())

func percentile(values: PackedFloat32Array, q: float) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[clampi(int(ceil(sorted.size() * q)) - 1, 0, sorted.size() - 1)]

func emit(scenario: String, variant: String, values: Dictionary) -> void:
	var parts := PackedStringArray()
	for key in values:
		var full: String = scenario + "." + variant + "." + key
		results[full] = values[key]
		emitted.append(full)
		parts.append("%s=%s" % [key, fmt(values[key])])
	print("PERF %s %s %s" % [scenario, variant, " ".join(parts)])

func template(model: String, count: int) -> PackedScene:
	var key := "%s_%d" % [model, count]
	if templates.has(key): return templates[key]
	var scene: PackedScene
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file("res://models/" + model + ".glb", state) == OK:
		var src := doc.generate_scene(state) as Node3D
		if src:
			var baker := Baker.new()
			var obj = baker.generate(src, count, true, null, null, true)
			src.free()
			if obj:
				scene = PackedScene.new()
				if scene.pack(obj) != OK: scene = null
				obj.free()
			else:
				push_error("bake failed: " + baker.error)
	templates[key] = scene
	return scene

func add_service(name: String, group: StringName, methods: Array) -> Node:
	var path: String = ADDON + name + ".gd"
	if not ResourceLoader.exists(path): return null
	var script = load(path)
	if script == null or not script.can_instantiate(): return null
	var node = script.new()
	if not node is Node: return null
	for method in methods:
		if not node.has_method(method):
			node.free()
			return null
	node.name = name
	add_child(node)
	if not node.is_in_group(group):
		node.free()
		return null
	return node

func count_bodies(node: Node) -> int:
	var total := 1 if node is PhysicsBody3D else 0
	for child in node.get_children(): total += count_bodies(child)
	return total

func make_floor(visible: bool) -> void:
	var body := StaticBody3D.new()
	body.name = "Floor"
	var collider := CollisionShape3D.new()
	collider.shape = WorldBoundaryShape3D.new()
	body.add_child(collider)
	add_child(body)
	if not visible: return
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(400, 400)
	plane.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("919b9c")
	mat.roughness = 1.0
	plane.material_override = mat
	add_child(plane)

func make_field(t: PackedScene, count: int, cols: int) -> Node3D:
	var field := Node3D.new()
	field.name = "Field"
	add_child(field)
	var probe = t.instantiate()
	var bounds: AABB = probe.library.bounds
	spacing = maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z)) * 1.55
	probe.free()
	var rows := count / cols
	for i in count:
		var item = t.instantiate()
		var box: AABB = item.library.bounds
		var center: Vector3 = box.get_center()
		center.y = box.position.y
		item.position = Vector3(i % cols - (cols - 1) * 0.5, 0, i / cols - (rows - 1) * 0.5) * spacing - center
		field.add_child(item)
	return field

func watch_worst(frames: int, from: int) -> float:
	var worst := 0.0
	var last := from
	for i in frames:
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, ms(now - last))
		last = now
	return worst

func measure_intact(variant: String, crowd: bool) -> void:
	if crowd and add_service("crowd", &"fracture_crowd", ["register", "unregister"]) == null: return
	var field := make_field(template("Beacon", 50), FIELD_SIZE, FIELD_COLS)
	for i in WARM: await get_tree().physics_frame
	var samples := PackedFloat32Array()
	var last := Time.get_ticks_usec()
	var worst := 0.0
	for i in 120:
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		var frame := ms(now - last)
		last = now
		samples.append(frame)
		worst = maxf(worst, frame)
	emit("intact_1000", variant, {
		"avg_ms": average(samples),
		"p95_ms": percentile(samples, 0.95),
		"worst_ms": worst,
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"bodies": count_bodies(self),
		"active": int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
	})
	field.free()
	if crowd:
		var node := get_node_or_null("crowd")
		if node: node.free()
	await get_tree().physics_frame

func fresh(t: PackedScene, activate_it := true):
	var m = t.instantiate()
	add_child(m)
	if activate_it: m.activate()
	return m

func upper_part(m) -> String:
	var mid: float = m.bounds.get_center().y
	var best := -INF
	var found := ""
	var fallback := ""
	var high := -INF
	for key in m.parts:
		var box: AABB = m.parts[key].box
		var y: float = box.get_center().y
		if y > high:
			high = y
			fallback = key
		if y >= mid and y > best:
			best = y
			found = key
	return found if found != "" else fallback

# The highest attached piece: what the field demo's one-by-one mode strikes.
func top_piece(m) -> String:
	var best := ""
	var highest := -INF
	for id in m.parts:
		var y: float = m.parts[id].box.get_center().y
		if y > highest:
			highest = y
			best = id
	return best

# The limit for a name; --perf-scale multiplies the ones measured in milliseconds.
func limit_value(name: String) -> float:
	var value: float = LIMITS[name]
	if name.ends_with("_ms"): return value * limit_scale
	return value

# The limit a measurement is checked against, or -1 when none covers it.
func limit_of(key: String) -> float:
	for name in LIMITS:
		if key.match(name): return limit_value(name)
	return -1.0

# Runs a scenario, and again right away when a frame-gap check fails. Up to three runs: each
# frame-gap check is judged on its best value, every other check on the first run only. The retry
# happens here, so the scenario finds the same nodes and services as the first run did.
func run_scenario(name: String, scenario: Callable) -> void:
	var first := {}
	var best := {}
	var runs := 0
	while true:
		emitted.clear()
		await scenario.call()
		runs += 1
		for key in emitted:
			var value: float = results[key]
			if not first.has(key): first[key] = value
			var limit := limit_of(key)
			if limit < 0.0 or not RETRY_METRICS.has(key.get_slice(".", 2)): continue
			if not best.has(key) or value < best[key]: best[key] = value
		var failed := PackedStringArray()
		for key in best:
			var b: float = best[key]
			if not (is_finite(b) and b <= limit_of(key)): failed.append(key)
		if failed.is_empty() or runs >= 3: break
		retries += 1
		print("PERF retry %d %s %s" % [retries, name, " ".join(failed)])
	for key in first:
		results[key] = best[key] if best.has(key) else first[key]

func scenario_activate(t: PackedScene, variant: String) -> void:
	var m = t.instantiate()
	add_child(m)
	var start := Time.get_ticks_usec()
	m.activate()
	var end := Time.get_ticks_usec()
	emit("activate", variant, {"call_ms": ms(end - start)})
	m.free()
	await get_tree().physics_frame

func scenario_strike(t: PackedScene, variant: String) -> void:
	var m = fresh(t)
	var id: String = upper_part(m)
	var point: Vector3 = m.parts[id].box.get_center()
	var start := Time.get_ticks_usec()
	m.strike(id, point, Vector3.DOWN, 100.0)
	var end := Time.get_ticks_usec()
	var worst: float = await watch_worst(30, end)
	emit("strike", variant, {"call_ms": ms(end - start), "worst_ms": worst})
	m.free()
	await get_tree().physics_frame

func scenario_chip(t: PackedScene, variant: String) -> void:
	var m = fresh(t)
	m.chipping = true
	var id: String = upper_part(m)
	var point: Vector3 = m.parts[id].box.get_center()
	var start := Time.get_ticks_usec()
	m.strike(id, point, Vector3.DOWN, 12.0)
	var end := Time.get_ticks_usec()
	emit("chip", variant, {"call_ms": ms(end - start)})
	m.free()
	await get_tree().physics_frame

func scenario_blast(t: PackedScene, variant: String) -> void:
	var m = fresh(t)
	var center: Vector3 = m.bounds.get_center()
	var start := Time.get_ticks_usec()
	m.blast(center)
	var end := Time.get_ticks_usec()
	var worst: float = await watch_worst(30, end)
	emit("blast", variant, {"call_ms": ms(end - start), "worst_ms": worst, "loose": m.loose.size()})
	m.free()
	await get_tree().physics_frame

func scenario_collapse(t: PackedScene, variant: String) -> void:
	var m = fresh(t)
	var center: Vector3 = m.bounds.get_center()
	var start := Time.get_ticks_usec()
	m.blast(center, true)
	var end := Time.get_ticks_usec()
	var worst: float = await watch_worst(90, end)
	emit("collapse", variant, {"call_ms": ms(end - start), "worst_ms": worst, "loose": m.loose.size()})
	var reset_start := Time.get_ticks_usec()
	m.free()
	var next = t.instantiate()
	add_child(next)
	var reset_end := Time.get_ticks_usec()
	emit("reset", variant, {"call_ms": ms(reset_end - reset_start)})
	next.free()
	await get_tree().physics_frame

func scenario_one_by_one(t: PackedScene, variant: String) -> void:
	var m = fresh(t)
	var order: Array = m.parts.keys()
	var cursor := 0
	var worst_strike := 0.0
	var worst_run := 0.0
	var strikes := 0
	var start := Time.get_ticks_usec()
	var last := start
	var finish := start
	while not m.parts.is_empty():
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		worst_run = maxf(worst_run, ms(now - last))
		last = now
		var id := ""
		while cursor < order.size():
			var candidate = order[cursor]
			cursor += 1
			if m.parts.has(candidate):
				id = str(candidate)
				break
		if id == "":
			order = m.parts.keys()
			cursor = 1
			id = str(order[0]) if not order.is_empty() else ""
		if id == "": break
		var point: Vector3 = m.parts[id].box.get_center()
		var a := Time.get_ticks_usec()
		m.strike(id, point, Vector3.DOWN, 100.0)
		var b := Time.get_ticks_usec()
		worst_strike = maxf(worst_strike, ms(b - a))
		strikes += 1
		finish = b
	var total := ms(finish - start)
	var after: float = await watch_worst(120, Time.get_ticks_usec())
	emit("one_by_one", variant, {
		"worst_strike_ms": worst_strike,
		"total_ms": total,
		"worst_run_ms": worst_run,
		"worst_after_ms": after,
		"loose": m.loose.size(),
		"strikes": strikes,
	})
	m.free()
	await get_tree().physics_frame

# Twenty identical busy loops: if the slowest is far above the median, the machine is not quiet
# enough for the limits to mean anything.
func preflight() -> bool:
	var samples := PackedFloat32Array()
	for i in 21:
		var a := Time.get_ticks_usec()
		var x := 0
		for j in 200000: x += j % 7
		if i > 0: samples.append(ms(Time.get_ticks_usec() - a))
	var sorted := samples.duplicate()
	sorted.sort()
	var median: float = sorted[sorted.size() / 2]
	var worst: float = sorted[sorted.size() - 1]
	var ratio := worst / maxf(0.001, median)
	print("PERF preflight busy_ms_median=%.3f busy_ms_worst=%.3f ratio=%.2f %s jolt_max_bodies=%s jolt_max_body_pairs=%s jolt_max_contact_constraints=%s jolt_temp_mb=%s" % [median, worst, ratio, "ok" if ratio <= QUIET_RATIO else "noisy", ProjectSettings.get_setting("physics/jolt_physics_3d/limits/max_bodies"), ProjectSettings.get_setting("physics/jolt_physics_3d/limits/max_body_pairs"), ProjectSettings.get_setting("physics/jolt_physics_3d/limits/max_contact_constraints"), ProjectSettings.get_setting("physics/jolt_physics_3d/limits/temporary_memory_buffer_size")])
	return ratio <= QUIET_RATIO

func wait_warm() -> void:
	var warm = get_node_or_null("warm")
	if warm == null: return
	while warm.pending() > 0: await get_tree().physics_frame

# The first hits of a model whose library the warm node has finished.
func scenario_warm(t: PackedScene, variant: String) -> void:
	var m = t.instantiate()
	add_child(m)
	await wait_warm()
	var a0 := Time.get_ticks_usec()
	m.activate()
	var a1 := Time.get_ticks_usec()
	emit("activate", variant + "_warm", {"call_ms": ms(a1 - a0)})
	var id: String = upper_part(m)
	var point: Vector3 = m.parts[id].box.get_center()
	var s0 := Time.get_ticks_usec()
	m.strike(id, point, Vector3.DOWN, 100.0)
	var s1 := Time.get_ticks_usec()
	var worst: float = await watch_worst(30, s1)
	emit("strike", variant + "_warm", {"call_ms": ms(s1 - s0), "worst_ms": worst})
	var b0 := Time.get_ticks_usec()
	m.blast(m.bounds.get_center())
	var b1 := Time.get_ticks_usec()
	worst = await watch_worst(30, b1)
	emit("blast", variant + "_warm", {"call_ms": ms(b1 - b0), "worst_ms": worst, "loose": m.loose.size()})
	m.free()
	await get_tree().physics_frame

# One explosion over the middle of the 1000-object field: every intact model in reach activates
# and breaks in the same frame.
func scenario_field_blast(variant: String, cap: int) -> void:
	var debris = get_node_or_null("debris")
	if debris: debris.max_bodies = cap
	var field := make_field(template("Beacon", 50), FIELD_SIZE, FIELD_COLS)
	for i in WARM: await get_tree().physics_frame
	await wait_warm()
	var reach := spacing * 8.0
	var origin := Vector3(0.0, spacing * 0.5, 0.0)
	var order: Array = field.get_children()
	order.sort_custom(func(a, b): return a.position.length_squared() < b.position.length_squared())
	var hit_models: Array = order.slice(0, 100)
	await get_tree().physics_frame
	var start := Time.get_ticks_usec()
	for item in hit_models:
		item.blast_world(origin, reach, 2000.0)
	var end := Time.get_ticks_usec()
	var last := start
	var samples := PackedFloat32Array()
	var first := 0.0
	var worst := 0.0
	var phys_worst := 0.0
	var tracked_max := 0
	var drained := -1
	var loose := 0
	for f in 900:
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		var frame := ms(now - last)
		last = now
		samples.append(frame)
		worst = maxf(worst, frame)
		phys_worst = maxf(phys_worst, ms(late.last_phys - early.first_phys))
		if f == 0: first = frame
		var waiting := 0
		loose = 0
		for item in hit_models:
			waiting += item.releasing()
			loose += item.loose.size()
		if debris: tracked_max = maxi(tracked_max, debris.tracked)
		if waiting == 0:
			drained = f
			break
	emit("field_blast", variant, {
		"hit": hit_models.size(),
		"call_ms": ms(end - start),
		"first_ms": first,
		"worst_ms": worst,
		"p50_ms": percentile(samples, 0.5),
		"p90_ms": percentile(samples, 0.9),
		"p99_ms": percentile(samples, 0.99),
		"phys_worst_ms": phys_worst,
		"drain_frames": drained,
		"loose": loose,
		"tracked_max": tracked_max,
	})
	field.free()
	if debris: debris.max_bodies = 0
	await get_tree().physics_frame

# A 1000-piece collapse under a 300-body budget: the count must come back under the cap.
func scenario_debris_cap() -> void:
	var debris = get_node_or_null("debris")
	var t := template("Beacon", 1000)
	if debris == null or t == null: return
	debris.max_bodies = 300
	var m = fresh(t)
	m.blast(m.bounds.get_center(), true)
	var last := Time.get_ticks_usec()
	var worst := 0.0
	var tracked_max := 0
	var settled := -1
	for f in 600:
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, ms(now - last))
		last = now
		tracked_max = maxi(tracked_max, debris.tracked)
		if m.releasing() == 0 and debris.tracked <= 300:
			settled = f
			break
	emit("debris_cap", "Beacon_1000", {
		"worst_ms": worst,
		"settle_frames": settled,
		"tracked": debris.tracked,
		"tracked_max": tracked_max,
		"despawned": debris.despawned,
		"loose": m.loose.size(),
	})
	m.free()
	debris.max_bodies = 0
	await get_tree().physics_frame

# The 1000-object field with every object at 1000 pieces, drawn by the crowd and warmed: one object
# is taken apart piece by piece, one strike per physics frame, as the field demo's one-by-one mode does.
func scenario_field_one_by_one(variant: String) -> void:
	var t := template("Beacon", 1000)
	var crowd := add_service("crowd", &"fracture_crowd", ["register", "unregister"])
	var warm := add_service("warm", &"fracture_warm", ["register", "pending"])
	if t == null or crowd == null or warm == null:
		if crowd != null: crowd.free()
		if warm != null: warm.free()
		return
	var field := make_field(t, FIELD_SIZE, FIELD_COLS)
	for i in WARM: await get_tree().physics_frame
	await wait_warm()
	var target = field.get_child(262)
	var samples := PackedFloat32Array()
	var last := Time.get_ticks_usec()
	var first := 0.0
	var worst := 0.0
	var strikes := 0
	var made := 0
	for f in 6000:
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		var frame := ms(now - last)
		last = now
		if made > 0:
			samples.append(frame)
			worst = maxf(worst, frame)
			if made == 1: first = frame
			made = 0
		if target.releasing() > 0: continue
		if target.activated and target.parts.is_empty(): break
		var id := top_piece(target)
		var point: Vector3
		if id == "":
			point = target.bounds.get_center() + Vector3(0.0, target.bounds.size.y * 0.5, 0.0)
			id = "@intact"
		else:
			var box: AABB = target.parts[id].box
			point = box.get_center() + Vector3(0.0, box.size.y * 0.5, 0.0)
		target.strike(id, point, Vector3.DOWN, 100.0)
		strikes += 1
		made = strikes
	emit("field_one_by_one", variant, {
		"first_ms": first,
		"p50_ms": percentile(samples, 0.5),
		"p90_ms": percentile(samples, 0.9),
		"p99_ms": percentile(samples, 0.99),
		"worst_ms": worst,
		"strikes": strikes,
		"loose": target.loose.size(),
	})
	field.free()
	crowd.free()
	warm.free()
	await get_tree().physics_frame

func run_gate() -> void:
	var quiet := preflight()
	make_floor(false)
	await run_scenario("intact_1000.none", measure_intact.bind("none", false))
	await run_scenario("intact_1000.crowd", measure_intact.bind("crowd", true))
	await run_scenario("field_one_by_one.Beacon_1000", scenario_field_one_by_one.bind("Beacon_1000"))
	add_service("effects", &"fracture_effects", ["burst"])
	add_service("debris", &"fracture_debris", ["track", "drop", "untrack"])
	for model in MODELS:
		for count in COUNTS:
			var t := template(model, count)
			if t == null: continue
			var variant := "%s_%d" % [model, count]
			await run_scenario("activate." + variant, scenario_activate.bind(t, variant))
			await run_scenario("strike." + variant, scenario_strike.bind(t, variant))
			await run_scenario("chip." + variant, scenario_chip.bind(t, variant))
			await run_scenario("blast." + variant, scenario_blast.bind(t, variant))
			await run_scenario("collapse." + variant, scenario_collapse.bind(t, variant))
	for count in [250, 1000]:
		var t := template("Beacon", count)
		if t: await run_scenario("one_by_one.Beacon_%d" % count, scenario_one_by_one.bind(t, "Beacon_%d" % count))
	if add_service("warm", &"fracture_warm", ["register", "pending"]) != null:
		for model in MODELS:
			for count in COUNTS:
				var t := template(model, count)
				if t:
					var variant := "%s_%d" % [model, count]
					# One run emits the activate, strike and blast measurements; a retry runs all three again.
					await run_scenario("warm." + variant, scenario_warm.bind(t, variant))
	await run_scenario("field_blast.none", scenario_field_blast.bind("none", 0))
	await run_scenario("field_blast.capped", scenario_field_blast.bind("capped", 1000))
	await run_scenario("debris_cap.Beacon_1000", scenario_debris_cap)
	await finish(quiet)

func display_stats(frames: int) -> Dictionary:
	var samples := PackedFloat32Array()
	var last := Time.get_ticks_usec()
	var worst := 0.0
	for i in frames:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var frame := ms(now - last)
		last = now
		samples.append(frame)
		worst = maxf(worst, frame)
	return {
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"avg_ms": average(samples),
		"p95_ms": percentile(samples, 0.95),
		"worst_ms": worst,
	}

func run_render() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("c2d0d5")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fffbf6")
	env.ambient_light_energy = 0.37
	var camera := Camera3D.new()
	camera.fov = 43
	camera.far = 5000
	camera.environment = env
	add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -32, 0)
	sun.light_energy = 0.49
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 180
	add_child(sun)
	make_floor(true)
	add_service("crowd", &"fracture_crowd", ["register", "unregister"])
	var field := make_field(template("Beacon", 50), FIELD_SIZE, FIELD_COLS)
	var yaw := 0.12
	var pitch := 0.86
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var at := -right * spacing * 3.6
	camera.position = at + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * spacing * 42.0
	camera.look_at(at)
	for i in 4: await get_tree().process_frame
	var stats := await display_stats(120)
	stats["nodes"] = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	stats["bodies"] = count_bodies(self)
	emit("render_intact", "field", stats)
	field.free()
	for i in 2: await get_tree().process_frame
	var m = fresh(template("Beacon", 1000), false)
	var box: AABB = m.bounds
	m.position = -Vector3(box.get_center().x, box.position.y, box.get_center().z)
	m.activate()
	m.blast(m.bounds.get_center(), true)
	for i in 90: await get_tree().physics_frame
	camera.fov = 36
	var focus: Vector3 = m.position + m.bounds.get_center()
	var distance: float = 4.1 * maxf(0.06, m.bounds.size.length() * 0.49)
	camera.position = focus + distance * Vector3(sin(1.10) * cos(0.24), sin(0.24), cos(1.10) * cos(0.24))
	camera.look_at(focus)
	for i in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var shot := "user://perf_render.png"
	get_viewport().get_texture().get_image().save_png(shot)
	print("PERF render shot saved ", ProjectSettings.globalize_path(shot))
	stats = await display_stats(120)
	stats["loose"] = m.loose.size()
	emit("render_collapse", "Beacon_1000", stats)
	await finish()

func finish(quiet := true) -> void:
	for name in LIMITS:
		print("PERF limit %s=%s" % [name, fmt(limit_value(name))])
	var checks: Array = []
	for name in LIMITS:
		var maximum: float = limit_value(name)
		var matched := false
		for key in results:
			if not String(key).match(name): continue
			matched = true
			checks.append([key, maximum])
		if not matched: print("PERF skip %s" % name)
	var passed := 0
	var failed := 0
	for item in checks:
		var key: String = item[0]
		var maximum: float = item[1]
		var value: float = results[key]
		var ok: bool = is_finite(value) and value <= maximum
		print("PERF check %s value=%s limit=%s %s" % [key, fmt(value), fmt(maximum), "pass" if ok else "fail"])
		if ok: passed += 1
		else: failed += 1
	var retries_ok := retries <= MAX_RETRIES
	print("PERF retries total=%d max=%d %s" % [retries, MAX_RETRIES, "pass" if retries_ok else "fail"])
	if not retries_ok: failed += 1
	if not quiet:
		print("PERF summary pass=%d fail=%d retries=%d noisy=1" % [passed, failed, retries])
		get_tree().quit(99)
		return
	print("PERF summary pass=%d fail=%d retries=%d" % [passed, failed, retries])
	get_tree().quit(failed)
