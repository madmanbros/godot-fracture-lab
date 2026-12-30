extends Node3D
# Break particles: a soft dust puff and a few hard chips whenever a piece comes
# loose. Add one node to a level; models find it through "fracture_effects" and
# call burst() once for every piece that becomes loose.
#
# var particles_per_object: int   Upper bound of particles one model may emit
#                                 over its breaking life. 0 disables effects.
# burst(model, at, direction)     at and direction are in world space.
#
# Budget rule: every burst earns a share of what is left,
#   share = remaining_budget / (remaining_pieces + 1)
# where remaining_pieces is model.parts.size() (after the piece was removed),
# or initial_count - bursts - 1 for models without parts. The share goes into a
# fractional credit; whole credits become particles, so for example a 30-piece
# model with 24 particles emits one puff on its first loose piece and roughly
# one particle per 1.25 breaks across a full collapse. The very first burst is
# always granted at least one particle (a small puff), charged against later
# credit, and the last expected piece spends whatever remains. A model can
# therefore never emit more than particles_per_object, while a full collapse
# uses exactly that many.
#
# Rendering: all live dust puffs are one billboard MultiMesh and all chips are
# one small box MultiMesh, so the whole system costs two draw calls and works
# unchanged in the Compatibility renderer. Live particles are capped by
# max_particles; once full, burst() returns without spending model budget.
# The buffers are sized once in _ready, so raising max_particles afterwards is
# clamped to that size; call resize(n) while nothing is alive to rebuild them.

var particles_per_object := 24
var max_particles := 2000:
	set(value):
		max_particles = maxi(1, value)
		if _built: max_particles = mini(max_particles, _cap)

const DEFAULT_TINT := Color(0.58,0.55,0.5)
const GRAVITY := 10.5
const DUST_DRAG := 2.2
const STRIDE := 16

var dust_count := 0
var chip_count := 0
var emitted_total := 0

# instance id -> {ref: WeakRef, budget: int, used: int, credit: float, bursts: int, emits: int}
var _budgets := {}
var _built := false
var _cap := 0
var _dust_node: MultiMeshInstance3D
var _chip_node: MultiMeshInstance3D
var _dust_mm: MultiMesh
var _chip_mm: MultiMesh
var _dust_buf := PackedFloat32Array()
var _chip_buf := PackedFloat32Array()

# Dust: position, velocity, age, life, base size, growth, colour (alpha = base opacity).
var _d_pos := PackedVector3Array()
var _d_vel := PackedVector3Array()
var _d_age := PackedFloat32Array()
var _d_life := PackedFloat32Array()
var _d_size := PackedFloat32Array()
var _d_grow := PackedFloat32Array()
var _d_col := PackedColorArray()

# Chips: position, velocity, age, life, Euler rotation, spin, size, colour.
var _c_pos := PackedVector3Array()
var _c_vel := PackedVector3Array()
var _c_age := PackedFloat32Array()
var _c_life := PackedFloat32Array()
var _c_rot := PackedVector3Array()
var _c_spin := PackedVector3Array()
var _c_size := PackedVector3Array()
var _c_col := PackedColorArray()
var _sweep_tick := 0


func _ready():
	add_to_group(&"fracture_effects")
	_build()


func _build() -> void:
	if _built or not is_inside_tree(): return
	_built = true
	var cap := maxi(1, max_particles)
	_cap = cap
	max_particles = cap
	_d_pos.resize(cap); _d_vel.resize(cap); _d_age.resize(cap); _d_life.resize(cap)
	_d_size.resize(cap); _d_grow.resize(cap); _d_col.resize(cap)
	_c_pos.resize(cap); _c_vel.resize(cap); _c_age.resize(cap); _c_life.resize(cap)
	_c_rot.resize(cap); _c_spin.resize(cap); _c_size.resize(cap); _c_col.resize(cap)
	_dust_buf.resize(cap * STRIDE)
	_chip_buf.resize(cap * STRIDE)

	var dust_mat := StandardMaterial3D.new()
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	dust_mat.billboard_keep_scale = true
	dust_mat.vertex_color_use_as_albedo = true
	dust_mat.albedo_texture = _puff_texture()
	dust_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	dust_mat.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2(1,1)
	quad.material = dust_mat

	var chip_mat := StandardMaterial3D.new()
	chip_mat.vertex_color_use_as_albedo = true
	chip_mat.roughness = 0.86
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = chip_mat

	var reach := AABB(Vector3(-2048,-2048,-2048), Vector3(4096,4096,4096))
	_dust_mm = _make_multimesh(cap, quad)
	_dust_node = _make_view(_dust_mm, "Dust", reach)
	_chip_mm = _make_multimesh(cap, box)
	_chip_node = _make_view(_chip_mm, "Chips", reach)
	set_process(false)


# Rebuild the particle buffers for n live particles. Refused while any particle is alive.
func resize(n: int) -> bool:
	n = maxi(1, n)
	if not _built:
		max_particles = n
		return true
	if n == _cap: return true
	if dust_count > 0 or chip_count > 0: return false
	_cap = n
	max_particles = n
	_d_pos.resize(n); _d_vel.resize(n); _d_age.resize(n); _d_life.resize(n)
	_d_size.resize(n); _d_grow.resize(n); _d_col.resize(n)
	_c_pos.resize(n); _c_vel.resize(n); _c_age.resize(n); _c_life.resize(n)
	_c_rot.resize(n); _c_spin.resize(n); _c_size.resize(n); _c_col.resize(n)
	_dust_buf.resize(n * STRIDE)
	_chip_buf.resize(n * STRIDE)
	_dust_mm.instance_count = n
	_dust_mm.visible_instance_count = 0
	_chip_mm.instance_count = n
	_chip_mm.visible_instance_count = 0
	return true


# Round, mottled white alpha mask; the per-particle colour supplies the tint.
func _puff_texture() -> ImageTexture:
	var n := 64
	var image := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (x + 0.5) / n * 2.0 - 1.0
			var v := (y + 0.5) / n * 2.0 - 1.0
			var falloff := clampf(1.0 - sqrt(u * u + v * v), 0.0, 1.0)
			falloff = falloff * falloff * (3.0 - 2.0 * falloff)
			var curl := 0.5 + 0.28 * sin(u * 5.0 + v * 3.0) + 0.22 * sin(v * 7.0 - u * 4.0)
			image.set_pixel(x, y, Color(1, 1, 1, falloff * clampf(0.52 + 0.48 * curl, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)


func _make_multimesh(cap: int, mesh: Mesh) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = cap
	mm.visible_instance_count = 0
	return mm


func _make_view(mm: MultiMesh, node_name: String, reach: AABB) -> MultiMeshInstance3D:
	var view := MultiMeshInstance3D.new()
	view.name = node_name
	view.multimesh = mm
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.custom_aabb = reach
	view.visible = false
	add_child(view)
	return view


# World-space entry point, called once per loose piece. "model" is untyped so a
# reference to an already freed model is ignored instead of failing the call.
func surface_hit(model, at:Vector3, direction:Vector3):
	var n:=mini(8,mini(particles_per_object,max_particles-dust_count-chip_count))
	if model.effect_limit>=0: n=mini(n,model.effect_limit)
	if n<=0: return
	if not _built: _build()
	if not _built: return
	var tint:Color=preload("profiles.gd").TINT[model.substance] if model.substance>=0 else model.library.tint
	var origin:=to_local(at)
	var dir:=global_basis.inverse()*direction.normalized()
	for i in n:
		if i<2 and model.substance not in [1,6]: _add_dust(origin,dir,tint,0.55)
		else: _add_chip(origin,dir,tint,0.65)
	emitted_total+=n
	set_process(true)

func burst(model, at: Vector3, direction: Vector3) -> void:
	if particles_per_object <= 0 or not is_instance_valid(model): return
	var id: int = model.get_instance_id()
	var rec = _budgets.get(id)
	if rec != null:
		if rec.ref.get_ref() != model:
			rec = null
		elif rec.used >= rec.budget:
			return
	if not _built:
		_build()
		if not _built: return
	var lib = model.get("library")
	if not is_instance_valid(lib): return
	var tint = lib.get("tint")
	if not (tint is Color): tint = DEFAULT_TINT
	var limit:=particles_per_object
	if "substance" in model and model.substance>=0:
		tint=tint.lerp(preload("profiles.gd").TINT[model.substance],0.55)
		if model.effect_limit>=0: limit=mini(limit,model.effect_limit)
		if limit==0: return
	if rec == null:
		# The budget is fixed when the model first breaks, so changing the global
		# setting later only affects models that have not emitted yet.
		var ref := weakref(model)
		rec = {"ref": ref, "budget": limit, "used": 0, "credit": 0.0, "bursts": 0, "emits": 0}
		_budgets[id] = rec
		var hook := _forget.bind(id, ref)
		if not model.tree_exited.is_connected(hook): model.tree_exited.connect(hook, CONNECT_ONE_SHOT)

	var done: int = rec.bursts
	var left: int = int(rec.budget) - int(rec.used)
	var rest := 7
	var parts = model.get("parts")
	if parts is Dictionary:
		rest = parts.size()
	else:
		var initial = model.get("initial_count")
		if (initial is int or initial is float) and int(initial) > 0:
			rest = maxi(int(initial) - done - 1, 0)
	var share: float = float(left) / float(rest + 1)
	var credit: float = float(rec.credit) + share
	var want := 0
	if rest == 0:
		want = left
		credit = 0.0
	else:
		want = maxi(0, int(floor(credit + 0.0001)))
		if done == 0 and want < 1: want = 1
		if want > left: want = left
	var actual := mini(want, _cap - dust_count - chip_count)
	if actual > 0:
		var origin := at
		var dir := direction
		if is_inside_tree():
			origin = to_local(at)
			dir = global_basis.inverse() * direction
		var squared := dir.length_squared()
		dir = dir / sqrt(squared) if squared > 0.000001 else Vector3.ZERO
		var scale := 1.0
		var bounds = lib.get("bounds")
		if bounds is AABB:
			var span: float = (bounds as AABB).size.length()
			if span > 0.2: scale = clampf(span / 1.8, 0.75, 2.2)
		# At least one puff, plus one chip as soon as the packet allows; roughly
		# a quarter of a larger packet becomes hard chips (6 chips of 24).
		var chips := 0
		if actual >= 2: chips = maxi(1, actual / 4)
		var dust := actual - chips
		for i in dust: _add_dust(origin, dir, tint, scale)
		for i in chips: _add_chip(origin, dir, tint, scale)
		emitted_total += actual
		rec.emits = int(rec.emits) + 1
		if not is_processing(): set_process(true)
	rec.credit = credit - actual
	rec.bursts = done + 1
	rec.used = int(rec.used) + actual


func _add_dust(origin: Vector3, dir: Vector3, tint: Color, scale: float) -> void:
	var i := dust_count
	dust_count = i + 1
	_d_pos[i] = origin + Vector3(randf_range(-0.22,0.22), randf_range(-0.13,0.16), randf_range(-0.22,0.22)) * scale + dir * randf_range(0.04,0.28) * scale
	_d_vel[i] = dir * randf_range(0.20,0.60) + _rand_unit() * randf_range(0.22,0.65) + Vector3.UP * randf_range(0.12,0.45)
	_d_age[i] = 0.0
	_d_life[i] = randf_range(0.72,1.0)
	_d_size[i] = randf_range(0.20,0.48) * scale
	_d_grow[i] = randf_range(1.8,2.8)
	var c := tint.lightened(randf_range(0.06,0.24))
	c.a = randf_range(0.26,0.44)
	_d_col[i] = c


func _add_chip(origin: Vector3, dir: Vector3, tint: Color, scale: float) -> void:
	var i := chip_count
	chip_count = i + 1
	_c_pos[i] = origin + Vector3(randf_range(-0.12,0.12), randf_range(-0.06,0.12), randf_range(-0.12,0.12)) * scale + dir * 0.05
	_c_vel[i] = dir * randf_range(1.8,4.6) + _rand_unit() * randf_range(0.5,1.6) + Vector3.UP * randf_range(0.6,2.0)
	_c_age[i] = 0.0
	_c_life[i] = randf_range(0.65,0.95)
	_c_rot[i] = Vector3(randf_range(-PI,PI), randf_range(-PI,PI), randf_range(-PI,PI))
	_c_spin[i] = Vector3(randf_range(-10.0,10.0), randf_range(-10.0,10.0), randf_range(-10.0,10.0))
	_c_size[i] = Vector3(randf_range(0.035,0.075), randf_range(0.012,0.030), randf_range(0.05,0.11)) * scale
	var c := tint.darkened(randf_range(0.02,0.16))
	c.a = 1.0
	_c_col[i] = c


func _rand_unit() -> Vector3:
	var v := Vector3(randf_range(-1.0,1.0), randf_range(-0.5,1.0), randf_range(-1.0,1.0))
	var squared := v.length_squared()
	return v / sqrt(squared) if squared > 0.0001 else Vector3.UP


func _process(delta: float) -> void:
	if dust_count == 0 and chip_count == 0:
		_dust_node.visible = false
		_chip_node.visible = false
		set_process(false)
		_sweep()
		return
	var dt := minf(delta, 0.05)
	if dt <= 0.0: return
	if dust_count > 0: _step_dust(dt)
	if chip_count > 0: _step_chips(dt)
	_dust_node.visible = dust_count > 0
	_chip_node.visible = chip_count > 0
	if dust_count > 0:
		_dust_mm.visible_instance_count = dust_count
		_dust_mm.buffer = _dust_buf
	if chip_count > 0:
		_chip_mm.visible_instance_count = chip_count
		_chip_mm.buffer = _chip_buf
	_sweep_tick += 1
	if _sweep_tick >= 180:
		_sweep_tick = 0
		_sweep()


func _step_dust(dt: float) -> void:
	var drag := exp(-DUST_DRAG * dt)
	var i := 0
	while i < dust_count:
		var age: float = _d_age[i] + dt
		if age >= _d_life[i]:
			dust_count -= 1
			if i != dust_count:
				_d_pos[i] = _d_pos[dust_count]; _d_vel[i] = _d_vel[dust_count]
				_d_age[i] = _d_age[dust_count]; _d_life[i] = _d_life[dust_count]
				_d_size[i] = _d_size[dust_count]; _d_grow[i] = _d_grow[dust_count]
				_d_col[i] = _d_col[dust_count]
			continue
		_d_age[i] = age
		var vel: Vector3 = _d_vel[i] * drag
		vel.y += 0.30 * dt
		_d_vel[i] = vel
		var pos: Vector3 = _d_pos[i] + vel * dt
		_d_pos[i] = pos
		var t: float = age / _d_life[i]
		var size: float = _d_size[i] * (1.0 + _d_grow[i] * t)
		var c: Color = _d_col[i]
		var fade: float = 1.0 - t
		c.a = c.a * minf(1.0, t * 7.5) * fade * fade
		var o := i * STRIDE
		_dust_buf[o] = size; _dust_buf[o+1] = 0.0; _dust_buf[o+2] = 0.0; _dust_buf[o+3] = pos.x
		_dust_buf[o+4] = 0.0; _dust_buf[o+5] = size; _dust_buf[o+6] = 0.0; _dust_buf[o+7] = pos.y
		_dust_buf[o+8] = 0.0; _dust_buf[o+9] = 0.0; _dust_buf[o+10] = size; _dust_buf[o+11] = pos.z
		_dust_buf[o+12] = c.r; _dust_buf[o+13] = c.g; _dust_buf[o+14] = c.b; _dust_buf[o+15] = c.a
		i += 1


func _step_chips(dt: float) -> void:
	var i := 0
	while i < chip_count:
		var age: float = _c_age[i] + dt
		if age >= _c_life[i]:
			chip_count -= 1
			if i != chip_count:
				_c_pos[i] = _c_pos[chip_count]; _c_vel[i] = _c_vel[chip_count]
				_c_age[i] = _c_age[chip_count]; _c_life[i] = _c_life[chip_count]
				_c_rot[i] = _c_rot[chip_count]; _c_spin[i] = _c_spin[chip_count]
				_c_size[i] = _c_size[chip_count]; _c_col[i] = _c_col[chip_count]
			continue
		_c_age[i] = age
		var vel: Vector3 = _c_vel[i]
		vel.y -= GRAVITY * dt
		_c_vel[i] = vel
		var pos: Vector3 = _c_pos[i] + vel * dt
		_c_pos[i] = pos
		var rot: Vector3 = _c_rot[i] + _c_spin[i] * dt
		_c_rot[i] = rot
		var basis := Basis.from_euler(rot)
		var size: Vector3 = _c_size[i]
		var c: Color = _c_col[i]
		var t: float = age / _c_life[i]
		c.a = clampf((1.0 - t) * 6.0, 0.0, 1.0)
		var o := i * STRIDE
		_chip_buf[o] = basis.x.x * size.x; _chip_buf[o+1] = basis.y.x * size.y; _chip_buf[o+2] = basis.z.x * size.z; _chip_buf[o+3] = pos.x
		_chip_buf[o+4] = basis.x.y * size.x; _chip_buf[o+5] = basis.y.y * size.y; _chip_buf[o+6] = basis.z.y * size.z; _chip_buf[o+7] = pos.y
		_chip_buf[o+8] = basis.x.z * size.x; _chip_buf[o+9] = basis.y.z * size.y; _chip_buf[o+10] = basis.z.z * size.z; _chip_buf[o+11] = pos.z
		_chip_buf[o+12] = c.r; _chip_buf[o+13] = c.g; _chip_buf[o+14] = c.b; _chip_buf[o+15] = c.a
		i += 1


# A model left the tree (or was freed): erase its budget if this is still the
# same model that owns the record, not a newer one that reused the instance id.
func _forget(id: int, ref: WeakRef) -> void:
	var rec = _budgets.get(id)
	if rec != null and rec.ref == ref: _budgets.erase(id)


func _sweep() -> void:
	for id in _budgets.keys():
		var rec: Dictionary = _budgets[id]
		if not is_instance_valid(rec.ref.get_ref()):
			_budgets.erase(id)


# Read-only helpers used by tests and budget displays.
func emitted_for(model) -> int:
	if not is_instance_valid(model): return 0
	var rec = _budgets.get(model.get_instance_id())
	if rec == null or rec.ref.get_ref() != model: return 0
	return int(rec.used)


func live_count() -> int:
	return dust_count + chip_count


func tracked_models() -> int:
	return _budgets.size()
