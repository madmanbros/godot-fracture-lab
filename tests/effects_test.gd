extends Node3D
# Headless checks:  godot --headless --fixed-fps 60 --path . tests/effects_test.tscn -- --test
# Rendered check:    godot --position -2400,0 --resolution 1280x800 --fixed-fps 60 --path . tests/effects_test.tscn -- --shot

const Effects = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/effects.gd")
const Library = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/library.gd")
const TINT := Color(0.82,0.68,0.5)

class PieceModel extends Node3D:
	var library: Resource
	var parts := {}
	var initial_count := 0

class CountModel extends Node3D:
	var library: Resource
	var initial_count := 0

var failures := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--test" in args:
		await run_tests()
		get_tree().quit(1 if failures > 0 else 0)
	elif "--shot" in args:
		await run_shot()
		get_tree().quit()


func check(ok: bool, label: String, detail := "") -> void:
	if ok:
		print("PASS  ", label, ("  [" + detail + "]") if detail != "" else "")
	else:
		failures += 1
		print("FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")


func make_fx(budget: int, cap := 2000) -> Node3D:
	var fx = Effects.new()
	fx.particles_per_object = budget
	fx.max_particles = cap
	add_child(fx)
	return fx


func make_piece_model(remaining: int, tint := TINT) -> PieceModel:
	var lib = Library.new()
	lib.tint = tint
	var m := PieceModel.new()
	m.library = lib
	m.initial_count = remaining
	for i in remaining:
		m.parts[str(i)] = true
	add_child(m)
	return m


func make_count_model(pieces: int, tint := TINT) -> CountModel:
	var lib = Library.new()
	lib.tint = tint
	var m := CountModel.new()
	m.library = lib
	m.initial_count = pieces
	add_child(m)
	return m


# Mirrors structure.release(): the piece leaves "parts" right before burst().
func piece_burst(fx: Node3D, m: PieceModel, at := Vector3(0,1,0), dir := Vector3(0.4,0.3,1.0)) -> void:
	if not m.parts.is_empty():
		m.parts.erase(m.parts.keys()[-1])
	fx.burst(m, at, dir)


func run_tests() -> void:
	print("=== effects tests ===")
	seed(20261229)
	test_budget_and_collapse()
	test_spread_and_tint()
	test_count_fallback()
	test_budget_zero()
	test_missing_library()
	test_global_cap()
	test_cap_clamp()
	test_many_models()
	await test_cleanup_and_freed()
	test_lifetime()
	await test_timing()
	if failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("TESTS FAILED: ", failures)


func test_budget_and_collapse() -> void:
	print("-- budget and collapse")
	# [budget, pieces]
	var cases := [[1,1],[2,2],[4,30],[7,5],[12,12],[24,30],[24,1000],[50,30],[100,200],[24,5]]
	for entry in cases:
		var budget: int = entry[0]
		var pieces: int = entry[1]
		var fx = make_fx(budget)
		var m = make_piece_model(pieces)
		var peak := 0
		for i in pieces:
			piece_burst(fx, m)
			var used: int = fx.emitted_for(m)
			peak = maxi(peak, used)
			if used > budget:
				check(false, "budget %d / pieces %d exceeded at piece %d" % [budget, pieces, i], "used=%d" % used)
				break
		for i in 6:
			piece_burst(fx, m)
		var used_end: int = fx.emitted_for(m)
		check(peak <= budget and used_end == budget, "budget %d over %d pieces: never exceeds, full collapse uses all" % [budget, pieces], "peak=%d end=%d" % [peak, used_end])
		check(fx.emitted_total == budget, "budget %d / pieces %d: emitted_total matches" % [budget, pieces], "total=%d" % fx.emitted_total)
		fx.free()
		m.free()


func test_spread_and_tint() -> void:
	print("-- spread and tint")
	# One loose piece of a 30-piece model: parts holds the 29 still attached.
	var fx = make_fx(24)
	var m = make_piece_model(29)
	fx.burst(m, Vector3(1,2,3), Vector3(0.3,0.2,1.0))
	var first: int = fx.emitted_for(m)
	check(first >= 1 and first <= 2, "one loose piece of a 30-piece model emits a small puff", "used=%d" % first)
	check(fx.live_count() == first and fx.dust_count == first and fx.chip_count == 0, "small puff is dust", "live=%d dust=%d chips=%d" % [fx.live_count(), fx.dust_count, fx.chip_count])
	var c: Color = fx._d_col[0]
	var low: Color = TINT.lightened(0.06)
	var high: Color = TINT.lightened(0.24)
	var tinted := c.r >= low.r - 0.001 and c.r <= high.r + 0.001 and c.g >= low.g - 0.001 and c.g <= high.g + 0.001 and c.b >= low.b - 0.001 and c.b <= high.b + 0.001
	check(tinted, "dust is tinted from library.tint", "col=%s" % str(c))
	check(fx._d_pos[0].distance_to(Vector3(1,2,3)) < 0.75, "world position lands around the burst point in local space", "pos=%s" % str(fx._d_pos[0]))
	# Finish the collapse over the remaining 29 pieces.
	for i in 29:
		piece_burst(fx, m)
	check(fx.emitted_for(m) == 24, "collapse of 30-piece model spends exactly 24", "used=%d" % fx.emitted_for(m))
	fx.free()
	m.free()
	# A single burst from an empty model is the final piece and may spend the rest.
	var fx2 = make_fx(24)
	var m2 = make_piece_model(0)
	fx2.burst(m2, Vector3(0,1,0), Vector3(0.2,0.4,1.0))
	check(fx2.emitted_for(m2) == 24 and fx2.dust_count == 18 and fx2.chip_count == 6, "final packet splits into dust puffs and chips", "used=%d dust=%d chips=%d" % [fx2.emitted_for(m2), fx2.dust_count, fx2.chip_count])
	fx2.free()
	m2.free()


func test_count_fallback() -> void:
	print("-- models without parts")
	var fx = make_fx(24)
	var m = make_count_model(30)
	var ok := true
	for i in 30:
		fx.burst(m, Vector3(0,1,0), Vector3(0.2,0.3,1))
		if fx.emitted_for(m) > 24:
			ok = false
			break
	check(ok and fx.emitted_for(m) == 24, "initial_count fallback: 30 bursts spend exactly 24", "used=%d" % fx.emitted_for(m))
	fx.free()
	m.free()
	# No pieces and no initial_count: fallback assumes 8 breaks, still bounded.
	var fx2 = make_fx(24)
	var wrapped = make_count_model(0)
	for i in 80:
		fx2.burst(wrapped, Vector3(0,1,0), Vector3.UP)
		if fx2.emitted_for(wrapped) > 24:
			check(false, "unknown piece count fallback exceeded budget")
			break
	check(fx2.emitted_for(wrapped) == 24, "unknown piece count fallback stays bounded and spends budget", "used=%d" % fx2.emitted_for(wrapped))
	fx2.free()
	wrapped.free()


func test_budget_zero() -> void:
	print("-- budget zero")
	var fx = make_fx(0)
	var m = make_piece_model(0)
	for i in 100:
		piece_burst(fx, m)
	check(fx.live_count() == 0 and fx.emitted_total == 0, "budget 0 emits nothing", "live=%d total=%d" % [fx.live_count(), fx.emitted_total])
	check(fx.tracked_models() == 0 and fx.emitted_for(m) == 0, "budget 0 tracks no models")
	fx.free()
	m.free()


func test_missing_library() -> void:
	print("-- missing library and odd models")
	var fx = make_fx(24)
	var bare = Node3D.new()
	add_child(bare)
	fx.burst(bare, Vector3.ZERO, Vector3.UP)
	check(fx.emitted_total == 0 and fx.tracked_models() == 0, "model without library property is ignored")
	bare.free()
	var no_lib = CountModel.new()
	no_lib.initial_count = 10
	add_child(no_lib)
	for i in 5:
		fx.burst(no_lib, Vector3.ZERO, Vector3.UP)
	check(fx.emitted_total == 0 and fx.tracked_models() == 0, "model with null library is ignored")
	no_lib.free()
	var generic := CountModel.new()
	generic.library = Resource.new()
	generic.initial_count = 4
	add_child(generic)
	fx.burst(generic, Vector3(0,1,0), Vector3.ZERO)
	check(fx.emitted_total > 0 and fx.emitted_for(generic) > 0, "library without tint falls back and zero direction still emits", "used=%d" % fx.emitted_for(generic))
	generic.free()
	fx.free()


func test_global_cap() -> void:
	print("-- global cap")
	var fx = make_fx(5000, 2000)
	var m = make_piece_model(1000)
	var peak := 0
	var over := false
	for i in 1000:
		piece_burst(fx, m, Vector3(0,1,0), Vector3(0.2,0.3,1))
		peak = maxi(peak, fx.live_count())
		if fx.live_count() > 2000:
			over = true
			break
	for i in 5000:
		fx.burst(m, Vector3(0,1,0), Vector3(0.2,0.3,1))
	check(not over and peak <= 2000, "1000-piece collapse with huge budget never exceeds 2000 live particles", "peak=%d" % peak)
	check(fx.live_count() == 2000 and fx.emitted_total == 2000, "global cap is reached and holds under 5000 extra calls", "live=%d total=%d" % [fx.live_count(), fx.emitted_total])
	check(fx.emitted_for(m) <= 5000, "model budget still respected after cap blocks", "used=%d" % fx.emitted_for(m))
	fx.free()
	m.free()


func test_cap_clamp() -> void:
	print("-- cap raised after the build")
	var fx = make_fx(5000, 2000)
	var m = make_piece_model(0)
	fx.max_particles = 4000
	check(fx.max_particles == 2000, "raising max_particles after the build is clamped to the built size", "max=%d" % fx.max_particles)
	fx.burst(m, Vector3(0,1,0), Vector3(0.2,0.3,1))
	check(fx.live_count() == 2000, "a burst that wants 5000 stays inside the built buffers", "live=%d" % fx.live_count())
	for i in 25: fx._process(0.05)
	check(fx.live_count() == 0, "particles fade out")
	check(fx.resize(3000), "resize while idle is allowed")
	fx.max_particles = 4000
	check(fx.max_particles == 3000, "after a resize the clamp follows the new size", "max=%d" % fx.max_particles)
	var m2 = make_piece_model(0)
	fx.burst(m2, Vector3(0,1,0), Vector3(0.2,0.3,1))
	check(fx.live_count() == 3000, "resized buffers hold 3000 particles", "live=%d" % fx.live_count())
	check(not fx.resize(1000), "resize is refused while particles are alive")
	for i in 25: fx._process(0.05)
	check(fx.resize(1000) and fx.max_particles == 1000, "resize down while idle")
	fx.free()
	m.free()
	m2.free()


func test_many_models() -> void:
	print("-- many models, one frame")
	var fx = make_fx(24)
	var models: Array = []
	for n in 300:
		models.append(make_piece_model(29))
	var over := false
	for m in models:
		for i in 30:
			piece_burst(fx, m)
			if fx.emitted_for(m) > 24:
				over = true
	check(not over, "300 models x 30 pieces in one frame never exceed their own budget")
	check(fx.live_count() <= 2000 and fx.emitted_total <= 2000, "300-model collapse stays within the global cap", "live=%d total=%d" % [fx.live_count(), fx.emitted_total])
	fx.free()
	for m in models: m.free()


func test_cleanup_and_freed() -> void:
	print("-- cleanup and freed models")
	var fx = make_fx(24)
	var models: Array = []
	for n in 40:
		var m = make_piece_model(0) if n % 2 == 0 else make_count_model(30)
		fx.burst(m, Vector3(0,1,0), Vector3(0.2,0.3,1))
		models.append(m)
	check(fx.tracked_models() == 40, "40 models tracked", "tracked=%d" % fx.tracked_models())
	for i in range(0, 20):
		models[i].free()
	check(fx.tracked_models() == 20, "tree_exited cleans freed models immediately", "tracked=%d" % fx.tracked_models())
	var freed_ref = models[0]
	fx.burst(freed_ref, Vector3.ZERO, Vector3.UP)
	check(fx.tracked_models() == 20, "burst with a freed reference is ignored")
	for i in range(20, 40):
		models[i].queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check(fx.tracked_models() == 0, "queue_free'd models are cleaned after the frame", "tracked=%d" % fx.tracked_models())
	# A new live model can reuse the same ids afterwards.
	var fresh = make_piece_model(0)
	fx.burst(fresh, Vector3(0,1,0), Vector3.UP)
	check(fx.emitted_for(fresh) == 24, "fresh model after cleanup gets its full budget", "used=%d" % fx.emitted_for(fresh))
	fresh.free()
	fx.free()


func test_lifetime() -> void:
	print("-- lifetime and fade")
	var fx = make_fx(24)
	var m = make_count_model(1)
	fx.burst(m, Vector3(0,1,0), Vector3(0.2,0.4,1))
	check(fx.live_count() == 24, "full burst starts with 24 live particles", "live=%d" % fx.live_count())
	fx._process(0.05)
	var live_early: int = fx.live_count()
	check(live_early == 24, "all particles alive shortly after emission", "live=%d" % live_early)
	var alpha_early: float = fx._d_col[0].a
	check(alpha_early > 0.0, "dust is visible while young", "alpha=%.3f" % alpha_early)
	for i in 25:
		fx._process(0.05)
	check(fx.live_count() == 0 and fx.dust_count == 0 and fx.chip_count == 0, "everything fades out within 1.3 seconds", "live=%d" % fx.live_count())
	check(not fx.is_processing(), "effects go idle when no particles remain")
	check(not fx._dust_node.visible and not fx._chip_node.visible, "multimesh views hide when idle")
	fx.free()
	m.free()


func test_timing() -> void:
	print("-- timing")
	var fx = make_fx(24)
	var m = make_piece_model(0)
	fx.burst(m, Vector3(0,1,0), Vector3(0.2,0.3,1))
	check(fx.emitted_for(m) == 24, "timing model budget exhausted")
	for i in 2000:
		fx.burst(m, Vector3.ZERO, Vector3.UP)
	var best := INF
	var calls := 100000
	for trial in 3:
		var start := Time.get_ticks_usec()
		for i in calls:
			fx.burst(m, Vector3.ZERO, Vector3.UP)
		var per_call: float = float(Time.get_ticks_usec() - start) / float(calls)
		best = minf(best, per_call)
	check(best < 2.0, "exhausted burst under 2 microseconds", "%.3f us/call (best of 3, %d calls each)" % [best, calls])
	fx.free()
	m.free()
	# Accepted bursts: collapses of 60 models x 30 pieces with budget 24
	# (1800 bursts, 1440 particles per batch, below the global cap).
	var fx2 = make_fx(24)
	var total_calls := 0
	var total_us := 0
	for rep in 3:
		var models: Array = []
		for n in 60:
			models.append(make_piece_model(29))
		var batch_start := Time.get_ticks_usec()
		for m2 in models:
			for i in 30:
				piece_burst(fx2, m2)
		total_us += Time.get_ticks_usec() - batch_start
		total_calls += 60 * 30
		if rep == 0:
			var complete := 0
			for m2 in models:
				if fx2.emitted_for(m2) == 24: complete += 1
			check(complete == 60, "all 60 timing models spent budget 24", "complete=%d" % complete)
		for i in 25:
			fx2._process(0.05)
		for m2 in models: m2.free()
	var accepted_us: float = float(total_us) / float(total_calls)
	print("TIMING  accepted collapse burst avg %.3f us over %d calls (includes particle adds)" % [accepted_us, total_calls])
	fx2.free()
	# Simulation cost at the global cap: one burst fills 2000 live particles.
	var fx3 = make_fx(5000, 2000)
	var m3 = make_piece_model(0)
	fx3.burst(m3, Vector3(0,1,0), Vector3(0.2,0.3,1))
	check(fx3.live_count() == 2000, "cap filled for simulation timing", "live=%d" % fx3.live_count())
	var sim_start := Time.get_ticks_usec()
	for i in 30:
		fx3._process(1.0 / 60.0)
	var sim_ms: float = float(Time.get_ticks_usec() - sim_start) / 30.0 / 1000.0
	print("TIMING  2000 live particles: %.3f ms per simulated frame (processing turns off when idle)" % sim_ms)
	fx3.free()
	m3.free()


# ----------------------------------------------------------------------------
# Rendered check
# ----------------------------------------------------------------------------

func check_buffer_layout() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = 1
	var basis := Basis.from_euler(Vector3(0.4,0.7,-0.3))
	var size := Vector3(2,3,4)
	var origin := Vector3(5,6,7)
	var color := Color(0.2,0.4,0.6,0.8)
	var buf := PackedFloat32Array()
	buf.resize(16)
	buf[0] = basis.x.x * size.x; buf[1] = basis.y.x * size.y; buf[2] = basis.z.x * size.z; buf[3] = origin.x
	buf[4] = basis.x.y * size.x; buf[5] = basis.y.y * size.y; buf[6] = basis.z.y * size.z; buf[7] = origin.y
	buf[8] = basis.x.z * size.x; buf[9] = basis.y.z * size.y; buf[10] = basis.z.z * size.z; buf[11] = origin.z
	buf[12] = color.r; buf[13] = color.g; buf[14] = color.b; buf[15] = color.a
	mm.buffer = buf
	var t := mm.get_instance_transform(0)
	var expected := Basis(basis.x * size.x, basis.y * size.y, basis.z * size.z)
	var got_color := mm.get_instance_color(0)
	var color_ok := absf(got_color.r - color.r) < 0.002 and absf(got_color.g - color.g) < 0.002 and absf(got_color.b - color.b) < 0.002 and absf(got_color.a - color.a) < 0.002
	var ok := t.origin.is_equal_approx(origin) and t.basis.is_equal_approx(expected) and color_ok
	check(ok, "rendered renderer: multimesh buffer layout (rows, colors)", "got origin=%s basis=%s color=%s" % [str(t.origin), str(t.basis), str(got_color)])


func run_shot() -> void:
	print("=== effects shot ===")
	check_buffer_layout()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("1c252b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("cfdde4")
	env.ambient_light_energy = 0.55
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42,-28,0)
	sun.light_energy = 0.95
	sun.shadow_enabled = true
	add_child(sun)
	var floor_view := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(10,10)
	floor_view.mesh = plane
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("566469")
	floor_mat.roughness = 0.95
	floor_view.material_override = floor_mat
	add_child(floor_view)
	var back := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(8,4,0.12)
	back.mesh = slab
	back.position = Vector3(0,2,-1.7)
	var back_mat := StandardMaterial3D.new()
	back_mat.albedo_color = Color("2e3b42")
	back_mat.roughness = 0.9
	back.material_override = back_mat
	add_child(back)
	var camera := Camera3D.new()
	camera.fov = 46
	camera.position = Vector3(0.0,1.32,2.65)
	add_child(camera)
	camera.look_at(Vector3(0.0,1.06,0.0))
	camera.current = true

	var fx = make_fx(24)
	seed(4242)
	var model = make_piece_model(0, Color(0.82,0.66,0.45))
	# One full packet: 18 soft puffs and 6 hard chips, thrown up and to the right.
	fx.burst(model, Vector3(-0.05,1.14,0.0), Vector3(0.38,0.42,0.55))
	for i in 9:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var err := image.save_png("user://effects_test.png")
	print("SHOT saved user://effects_test.png err=", err, " size=", image.get_size(), " live=", fx.live_count(), " dust=", fx.dust_count, " chips=", fx.chip_count)
