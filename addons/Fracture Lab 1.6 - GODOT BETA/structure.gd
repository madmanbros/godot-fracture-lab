extends Node3D
var parts := {}
var loose := []
const Profiles=preload("profiles.gd")
const Mode=Profiles.Mode
@export_storage var reaction:int=-1
@export_storage var organic:=false
@export_storage var variation:=7253
@export_storage var substance:int=-1
@export_storage var effect_limit:int=-1

func permits_ram()->bool:
	return not invulnerable and reaction not in [Mode.STATIC,Mode.COSMETIC,Mode.CHIP]

func cosmetic(point:Vector3,direction:Vector3):
	var fx=service(&"fracture_effects")
	if fx and fx.has_method("surface_hit"):
		var near:=to_local(point).clamp(bounds.position,bounds.end)
		fx.surface_hit(self,to_global(near),-direction)

func resists(kind:String, energy:float)->bool:
	if invulnerable or energy<=0 or reaction==Mode.STATIC: return true
	return reaction==Mode.HEAVY and (kind=="shot" or energy<maxf(140,break_impulse))

@export var automatic_services := false
var stationary_count := 0
var rubble_root: Node3D
@export_flags_3d_physics var rubble_floor_mask := 1

# Remove physics but keep the exact textured mesh under the lifetime of the prop.
func park_rubble(body: RigidBody3D):
	var part: Dictionary=debris.get(body.get_meta("part",""),{})
	if not part.is_empty():
		if not rubble_root:
			rubble_root=Node3D.new()
			rubble_root.name="StationaryRubble"
			add_child(rubble_root)
		var view: MeshInstance3D=part.view
		view.reparent(rubble_root,true)
		stationary_count+=1
		# Emergency budget retirement can catch a piece in flight. Drop it
		# visually to terrain instead of leaving it suspended in midair.
		if not body.sleeping:
			var start:=view.global_position
			var q:=PhysicsRayQueryParameters3D.create(start+Vector3.UP*0.05,start+Vector3.DOWN*100.0,rubble_floor_mask,[body.get_rid()])
			var hit:=get_world_3d().direct_space_state.intersect_ray(q)
			if hit:
				var box:AABB=view.global_transform*view.get_aabb()
				var drop:float=box.position.y-hit.position.y
				if drop>0.015:
					var tween:=view.create_tween()
					tween.tween_property(view,"global_position",start-Vector3.UP*drop,minf(1.5,sqrt(drop/4.905))).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	forget(body)

var bounds := AABB()
var radius := 0.4
var wood := false
var inspect := false
var nodes := []
const Graph = preload("graph.gd")
const Cutter = preload("baker.gd")
const Support = preload("support.gd")
@export_storage var interior_material: Material
var refined := {}
var refinements := 0
@export_storage var baked: Array = []
@export_storage var centers := PackedVector3Array()
@export_storage var hierarchy := []
@export_storage var initial_count := 0
@export var allow_secondary := true
@export var click_to_break := false
@export_group("Damage")
@export_range(0,5,0.05) var shot_response := 1.0
@export_range(0,5,0.05) var explosion_response := 1.0
@export_range(0,5,0.05) var impact_response := 1.0
@export var invulnerable := false
@export_range(1.0,10000.0,1.0,"or_greater") var break_impulse := 80.0
@export var chipping := false
@export_range(0.1,1000.0,0.1,"or_greater") var chip_impulse := 8.0
@export_range(1,4,1) var chip_depth := 2
@export_group("Release")
# Milliseconds per frame, shared by every model, spent activating models and turning detached
# pieces into rigid bodies. A hit on an intact model that arrives when the frame has used its
# budget is applied on a later physics tick. 0 releases everything at once.
@export_range(0.0,20.0,0.5) var release_budget_ms := 4.0
@export var debris_shadows := true
@export_group("Physics")
var chipped := {}
var chip_count := 0
@export_flags_3d_physics var fixed_layer := 1
@export_flags_3d_physics var rubble_layer := 2
@export_flags_3d_physics var collide_with := 3

@export_storage var library: Resource
var intact_body: StaticBody3D
var chunks := {}
var batch_views := {}
var nodes_owned := false
# Support graph, addressed by piece index. alive: the piece is still attached. cert: its chain
# of parents down to an anchor is intact. parent: the next piece towards the ground.
var support: RefCounted
var alive := PackedByteArray()
var cert := PackedByteArray()
var parent := PackedInt32Array()
var mark := PackedInt32Array()
var anchored := PackedByteArray()
var owned_adj := {}
var unsettled := PackedInt32Array()
var stamp := 0
var pending: Array = []
# Hits that arrived on a frame with no budget left; they are replayed on a later physics tick.
var queued: Array = []
# One release budget per frame for every model: the time they have all spent spawning this frame.
static var _slice_frame := -1
static var _slice_spent := 0
static var _slice_forced := false
const CHUNK := 32
func prepare_batches():
	for i in library.batches.size():
		var view := MeshInstance3D.new()
		view.mesh = library.batches[i]
		batch_views[i] = view
		add_child(view)

func unbatch(index: int):
	if not library or index>=initial_count: return
	var group: int = index/library.WIDTH
	if not batch_views.has(group): return
	batch_views[group].hide()
	batch_views[group].queue_free()
	batch_views.erase(group)
	for i in range(group*library.WIDTH,(group+1)*library.WIDTH):
		if parts.has(str(i)): attach_view(parts[str(i)])

func attach_view(p: Dictionary):
	if p.view: return
	var view := MeshInstance3D.new()
	view.set_meta("part",str(p.index))
	view.mesh = p.mesh
	view.position = p.center
	add_child(view)
	p.view = view
	p.body = view

var activated := false
var activation_ms := 0.0
const INTACT := "@intact"

# A model that is taken out of the tree and put back keeps its state but has to rejoin the services.
func _enter_tree():
	if is_node_ready():
		join_services()
		_retrack()

func _retrack():
	var budget := service(&"fracture_debris")
	if budget == null: return
	for b in loose:
		if is_instance_valid(b): budget.track(self, b)

func _ready():
	if automatic_services and not Engine.is_editor_hint(): ensure_services.call_deferred()
	set_process_unhandled_input(click_to_break)
	set_physics_process(false)
	secondary = allow_secondary
	if library:
		bounds = library.bounds
		arm(library.intact_shape)
	elif not baked.is_empty():
		# Older scenes hold their mesh arrays directly.
		var box := AABB()
		for index in initial_count:
			var part_box: AABB = baked[index].get_aabb()
			part_box.position += centers[index]
			box = part_box if index==0 else box.merge(part_box)
		bounds = box
		if has_node("EditorPreview"):
			var shape := BoxShape3D.new()
			shape.size = box.size
			arm(shape,box.get_center())
		else: activate()
	add_to_group(&"fracture_models")
	join_services()

# Optional level services are found by group, so the addon needs no autoload.
func service(group: StringName) -> Node:
	if not is_inside_tree(): return null
	return get_tree().get_first_node_in_group(group)

func ensure_services():
	if not is_inside_tree(): return
	var level:=get_tree().current_scene
	if not level: return
	if reaction==Mode.STATIC: return
	if not service(&"fracture_effects"): level.add_child(preload("effects.gd").new())
	if reaction==Mode.COSMETIC: return
	if not service(&"fracture_debris"):
		var manager:=preload("debris.gd").new()
		manager.max_bodies=300
		level.add_child(manager)
		for model in get_tree().get_nodes_in_group(&"fracture_models"):
			if model.has_method("_retrack"): model._retrack()
	if not service(&"fracture_warm"):
		level.add_child(preload("warm.gd").new())

func join_services():
	var crowd := service(&"fracture_crowd")
	if crowd: crowd.register(self)
	var warm := service(&"fracture_warm")
	if warm and library and reaction not in [Mode.STATIC,Mode.COSMETIC]: warm.register(library)
func _exit_tree():
	if not is_inside_tree(): return
	var tree := get_tree()
	if not activated:
		var crowd := tree.get_first_node_in_group(&"fracture_crowd")
		if crowd: crowd.unregister(self)
	var budget := tree.get_first_node_in_group(&"fracture_debris")
	if budget: budget.untrack(self)

# Called by a debris budget when it despawns a loose piece.
func forget(body: RigidBody3D):
	loose.erase(body)
	debris.erase(body.get_meta("part",""))
	body.queue_free()

# What the model still owes: hits queued for a later tick and detached pieces waiting for their rigid body.
func releasing() -> int:
	return pending.size() + queued.size()

# Detached pieces that are still waiting for their rigid body. They are drawn and still collide.
func waiting_bodies() -> int:
	return pending.size()

func arm(shape: Shape3D, offset:=Vector3.ZERO):
	radius = bounds.size.length()*0.24
	intact_body = StaticBody3D.new()
	intact_body.name = "Intact"
	intact_body.set_meta("part",INTACT)
	intact_body.collision_layer = fixed_layer
	intact_body.collision_mask = collide_with
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = offset
	intact_body.add_child(collider)
	add_child(intact_body)

func activate():
	if activated or reaction in [Mode.STATIC,Mode.COSMETIC]: return
	var start := Time.get_ticks_usec()
	# Set first: the crowd reads this flag to know that the frame must not carry a shrink.
	activated = true
	var crowd := service(&"fracture_crowd")
	if crowd: crowd.unregister(self)
	if intact_body:
		intact_body.collision_layer = 0
		intact_body.collision_mask = 0
		intact_body.queue_free()
		intact_body = null
	var original := get_node_or_null("EditorPreview") as Node3D
	if original:
		original.hide()
		original.queue_free()
	spawn_parts()
	link_parts()
	activation_ms = (Time.get_ticks_usec()-start)*0.001
	charge(Time.get_ticks_usec()-start)

func spawn_parts():
	if library:
		baked = library.meshes
		centers = library.centers
		hierarchy = library.hierarchy
		prepare_batches()
	# The shared hierarchy stays read-only until this instance makes its first local cut.
	nodes = hierarchy
	nodes_owned = false
	for index in initial_count: read_piece(index,true)

func accepts(power: float) -> bool:
	return not invulnerable and reaction!=Mode.STATIC and (reaction==Mode.COSMETIC or power>=break_impulse or (chipping and power>=chip_impulse))

func nearest(point: Vector3) -> String:
	var best := INF
	var tie := INF
	var id := ""
	for k in parts:
		var box: AABB = parts[k].box
		var d := point.distance_squared_to(point.clamp(box.position,box.end))
		if d>best: continue
		var t := 0.00001*point.distance_squared_to(box.get_center())
		if d<best or t<tie:
			best=d
			tie=t
			id=k
	return id

func hit_world(body: PhysicsBody3D, at: Vector3, impulse: Vector3):
	if invulnerable: return
	if body and body.get_parent()==self and body.has_meta("part"):
		strike(body.get_meta("part"),to_local(at),global_basis.inverse()*impulse,impulse.length())

# World-space entry point for raycast weapons. Strength uses gameplay units.
func damage_world(at: Vector3, direction: Vector3, strength: float, collider: Object = null):
	if invulnerable: return
	if resists("shot",strength) or not accepts(strength): return
	var point := to_local(at)
	var id := INTACT
	if is_instance_valid(collider) and collider is PhysicsBody3D and collider.get_parent()==self and collider.has_meta("part"):
		id = collider.get_meta("part")
	strike(id,point,global_basis.inverse()*direction,strength)

func blast_world(at: Vector3, meters: float, strength:=320.0):
	if invulnerable: return
	if resists("explosion",strength) or not accepts(strength) or meters<=0: return
	var p := to_local(at)
	if p.distance_to(p.clamp(bounds.position,bounds.end))>meters and not activated: return
	if _busy():
		queued.append([1,p,meters,strength])
		set_physics_process(true)
		return
	_explode(p,meters,strength)

func _explode(p: Vector3, meters: float, strength: float):
	if meters<=0: return
	if reaction==Mode.COSMETIC:
		cosmetic(to_global(p),Vector3.DOWN)
		return
	if p.distance_to(p.clamp(bounds.position,bounds.end))>meters and not activated: return
	activate()
	var previous := radius
	radius = maxf(0.001, meters)
	blast(p,false,strength)
	radius = previous

# The first hit of an intact model waits for the next tick when this frame has already spent its
# budget, so one blast over a hundred intact models spreads over several frames instead of stalling one.
func _busy() -> bool:
	return not activated and release_budget_ms>0 and not budget_left()

func _unhandled_input(event):
	if not click_to_break or not (event is InputEventMouseButton): return
	if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed: return
	# One shared viewport ray even if hundreds of copies have click testing on.
	if event.has_meta("fracture_checked"): return
	event.set_meta("fracture_checked",true)
	var camera := get_viewport().get_camera_3d()
	if camera==null: return
	var origin := camera.project_ray_origin(event.position)
	var dir := camera.project_ray_normal(event.position)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(origin,origin+dir*camera.far))
	if hit and hit.collider.has_meta("part"):
		var model = hit.collider.get_parent()
		if not model.has_method("damage_world") or not model.click_to_break: return
		var strength := 12.0 if event.shift_pressed else (35.0 if event.ctrl_pressed else 100.0)
		model.damage_world(hit.position,dir,strength,hit.collider)
var debris := {}
var secondary := true
var split_count := 0

func material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.92
	return m

func read_piece(index: int, attached: bool) -> Dictionary:
	var mesh: ArrayMesh
	var center: Vector3
	if refined.has(index):
		mesh = refined[index][0]
		center = refined[index][1]
		refined.erase(index)
	else:
		mesh = baked[index]
		center = centers[index]
	if library and index<library.hulls.size():
		return make_body(index,attached,mesh,center,PackedVector3Array(),library.hulls[index])
	var pts := PackedVector3Array()
	for surface in mesh.get_surface_count():
		pts.append_array(mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX])
	return make_body(index,attached,mesh,center,pts)

func make_body(index: int, attached: bool, mesh: ArrayMesh, center: Vector3, points: PackedVector3Array, cached: Shape3D=null) -> Dictionary:
	var box := mesh.get_aabb()
	box.position += center
	var id := str(index)
	if attached:
		if index>=initial_count: bounds = bounds.merge(box)
		if not cached:
			var shape_new := ConvexPolygonShape3D.new()
			shape_new.margin = 0.001
			shape_new.points = points
			cached = shape_new
		# Attached pieces are spread over several small static bodies, so adding or
		# removing one never rebuilds the collision of the whole model.
		var chunk := chunk_for(index)
		var token := chunk.create_shape_owner(self)
		chunk.shape_owner_set_transform(token,Transform3D(Basis.IDENTITY,center))
		chunk.shape_owner_add_shape(token,cached)
		var data := {"index":index,"body":null,"view":null,"mesh":mesh,"center":center,"box":box,"token":token,"hull":cached,"chunk":chunk,"color":null}
		if not library or index>=initial_count or not batch_views.has(index/library.WIDTH): attach_view(data)
		parts[id]=data
		return data
	var b := RigidBody3D.new()
	b.set_meta("part",id)
	b.collision_layer = rubble_layer
	b.collision_mask = collide_with
	b.position = center
	b.mass = clampf(box.get_volume()*(Profiles.DENSITY[substance] if substance>=0 else (400 if wood else 1100)),0.3,36)
	var view := MeshInstance3D.new()
	view.mesh = mesh
	if not debris_shadows: view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.add_child(view)
	var shape := CollisionShape3D.new()
	if cached: shape.shape = cached
	else:
		var hull := ConvexPolygonShape3D.new()
		hull.margin = 0.001
		hull.points = points
		shape.shape = hull
	b.add_child(shape)
	add_child(b)
	return {"index":index,"body":b,"box":box,"view":view,"color":null}

func chunk_for(index: int) -> StaticBody3D:
	var slot := index/CHUNK
	var body: StaticBody3D = chunks.get(slot)
	if body==null:
		body = StaticBody3D.new()
		body.name = "Attached%d" % slot
		body.set_meta("part",INTACT)
		body.collision_layer = fixed_layer
		body.collision_mask = collide_with
		add_child(body)
		chunks[slot] = body
	return body

func link_parts():
	radius = bounds.size.length()*0.24
	if library and not library.links.is_empty():
		# The int-indexed graph is built once per library and shared by every instance.
		if library.support == null:
			library.support = Support.for_library(library)
		support = library.support
	else:
		var local_links := {}
		var local_anchors: Array = []
		Graph.link_parts(parts, bounds, local_anchors, local_links)
		support = Support.build(local_links, local_anchors, initial_count)
	alive.resize(initial_count)
	alive.fill(1)
	cert.resize(initial_count)
	cert.fill(1)
	mark.resize(initial_count)
	anchored = support.anchored.duplicate()
	parent = support.forest.duplicate()
	owned_adj = {}
	unsettled = PackedInt32Array()
	stamp = 0
	for i in initial_count:
		if parent[i] < 0 and anchored[i] == 0:
			# Never reached from the ground: it falls with the first hit.
			cert[i] = 0
			unsettled.append(i)

func link_list_int(index: int) -> PackedInt32Array:
	if owned_adj.has(index): return owned_adj[index]
	return support.adj[index]

func own_links_int(index: int) -> PackedInt32Array:
	if not owned_adj.has(index): owned_adj[index] = link_list_int(index).duplicate()
	return owned_adj[index]

func connected() -> Dictionary:
	var seen := {}
	var queue := PackedInt32Array()
	for i in alive.size():
		if anchored[i] == 1 and alive[i] == 1: queue.append(i)
	var head := 0
	while head < queue.size():
		var x := queue[head]
		head += 1
		var id := str(x)
		if seen.has(id): continue
		seen[id] = true
		for y in link_list_int(x):
			if alive[y] == 1 and not seen.has(str(y)): queue.append(y)
	return seen
func toggle():
	activate()
	inspect = not inspect
	if library:
		for group in batch_views.keys(): unbatch(group*library.WIDTH)
	for p in parts.values(): show_part(p)

func show_part(p: Dictionary):
	if inspect and not p.color: p.color = material(Color.from_hsv(fmod(p.index*0.618,1.0),0.53,0.87))
	p.view.material_override = p.color if inspect else null

func retire(p: Dictionary, spawned := false):
	# A batch mesh draws all its pieces at once and cannot leave one out, so the group ends when its
	# first piece leaves and the others get their own views. Every path that removes a piece comes through here.
	if p.view==null:
		var t0 := Time.get_ticks_usec()
		unbatch(p.index)
		charge(Time.get_ticks_usec()-t0)
	# A piece that spawns at once takes its view from the loose body, so a piece drawn by a batch view needs none here.
	if p.view!=null or not spawned:
		if p.view==null: attach_view(p)
		p.body.hide()
		p.body.queue_free()
	if p.has("token"):
		var chunk: StaticBody3D = p.chunk
		chunk.remove_shape_owner(p.token)
		if chunk.get_shape_owners().is_empty():
			chunks.erase(p.index/CHUNK)
			chunk.queue_free()
	else:
		p.body.collision_layer=0
		p.body.collision_mask=0

func release(id: String, speed: Vector3):
	if invulnerable: return
	var p: Dictionary = parts[id]
	parts.erase(id)
	detach(p.index)
	# A batch mesh draws all its pieces at once and cannot leave one out, so the group ends when its first
	# piece leaves and the others get their own views. No piece is ever drawn twice or left behind.
	if p.view==null:
		var t0 := Time.get_ticks_usec()
		unbatch(p.index)
		charge(Time.get_ticks_usec()-t0)
	# The first piece of a frame always gets its body at once, so a lone strike still answers immediately
	# even when activation or cutting already used the budget.
	if budget_left() or not _slice_forced:
		spawn_budgeted(id,p,speed)
		if release_budget_ms>0: _slice_forced = true
	else:
		# Its batch group has just ended, so it needs a view of its own until its body exists.
		if p.view==null: attach_view(p)
		pending.append([id,p,speed])
		set_physics_process(true)

# A piece leaves the support graph. Everything that hung from it loses its certificate
# until settle() finds another way down to the ground.
func detach(index: int):
	alive[index] = 0
	var stack := PackedInt32Array()
	for y in link_list_int(index):
		if parent[y]==index and alive[y]==1 and cert[y]==1: stack.append(y)
	while not stack.is_empty():
		var last := stack.size()-1
		var x := stack[last]
		stack.resize(last)
		if cert[x]==0: continue
		cert[x] = 0
		unsettled.append(x)
		for y in link_list_int(x):
			if parent[y]==x and alive[y]==1 and cert[y]==1: stack.append(y)
func budget_left() -> bool:
	if release_budget_ms<=0: return true
	var now := Engine.get_process_frames()
	if now!=_slice_frame:
		_slice_frame = now
		_slice_spent = 0
		_slice_forced = false
	return _slice_spent < release_budget_ms*1000.0

# Activation and cutting are charged to the same frame budget as spawning.
func charge(usec: int) -> void:
	if release_budget_ms<=0: return
	var now := Engine.get_process_frames()
	if now!=_slice_frame:
		_slice_frame = now
		_slice_spent = 0
		_slice_forced = false
	_slice_spent += usec

func _physics_process(_dt):
	if pending.is_empty() and queued.is_empty():
		set_physics_process(false)
		return
	budget_left()
	_release_pending()
	# A queued hit is replayed when the budget allows, then its pieces are released before the next hit.
	while not queued.is_empty() and budget_left():
		var call: Array = queued.pop_front()
		match call[0]:
			0: _hit(call[1],call[2],call[3],call[4])
			1: _explode(call[1],call[2],call[3])
			2: blast(call[1],call[2]<0,call[3])
			3: _impact(call[1],call[2],call[3],call[4],call[5].get_ref() if call[5]!=null else null,call[6])
		_release_pending()
	if pending.is_empty() and queued.is_empty(): set_physics_process(false)

# The first piece of a frame is always released, so an over-budget frame cannot stall the queue.
func _release_pending() -> void:
	while not pending.is_empty() and (not _slice_forced or budget_left()):
		var entry: Array = pending.pop_front()
		spawn_budgeted(entry[0],entry[1],entry[2])
		if release_budget_ms>0: _slice_forced = true

# Every spawn is charged to the frame's shared budget, so a hundred models breaking in one
# frame cost one budget, not one each.
func spawn_budgeted(id: String, p: Dictionary, speed: Vector3) -> void:
	var t0 := Time.get_ticks_usec()
	spawn_loose(id,p,speed)
	if release_budget_ms>0: _slice_spent += Time.get_ticks_usec()-t0

func spawn_loose(id: String, p: Dictionary, speed: Vector3):
	if p.has("token"):
		retire(p,true)
		p = make_body(p.index,false,p.mesh,p.center,PackedVector3Array(),p.hull)
	var b: RigidBody3D = p.body
	p.view.material_override = null
	b.linear_velocity = global_basis*speed
	b.angular_velocity = Vector3(randf_range(-2,2),randf_range(-2,2),randf_range(-2,2))
	loose.append(b)
	debris[id] = p
	var fx := service(&"fracture_effects")
	if fx: fx.burst(self, b.global_position, (global_basis*speed).normalized())
	var budget := service(&"fracture_debris")
	if budget: budget.track(self, b)

func subdivide(id: String, kick: Vector3):
	if invulnerable: return
	if not debris.has(id): return
	var old: Dictionary = debris[id]
	var parent: RigidBody3D = old.body
	if not is_instance_valid(parent):
		debris.erase(id)
		return
	var child := int(nodes[old.index][1])
	if not secondary or child<0:
		parent.apply_central_impulse(global_basis*kick*parent.mass)
		return
	var a := read_piece(child,false)
	var b := read_piece(child+1,false)
	var sum: float = a.body.mass+b.body.mass
	var spin := parent.angular_velocity
	var transform_old := parent.transform
	var origin: Vector3 = old.box.get_center()
	debris.erase(id)
	loose.erase(parent)
	parent.hide()
	parent.collision_layer = 0
	parent.collision_mask = 0
	for entry in [a,b]:
		var obj: RigidBody3D = entry.body
		var step: Vector3 = transform_old.basis*(obj.position-origin)
		obj.transform = Transform3D(transform_old.basis,transform_old.origin+step)
		obj.mass = maxf(0.01,parent.mass*obj.mass/sum)
		obj.linear_velocity = parent.linear_velocity+spin.cross(global_basis*step)+global_basis*(step.normalized()*0.72+kick)
		obj.angular_velocity = spin+step.normalized()*1.8
		loose.append(obj)
		debris[str(entry.index)] = entry
	var budget := service(&"fracture_debris")
	if budget:
		budget.drop(self, parent)
		budget.track(self, a.body)
		budget.track(self, b.body)
	parent.queue_free()
	split_count += 1

# Only parts next to something that just came loose can lose their support, so search
# outward from those instead of walking the whole model after every hit.
# Only pieces that lost their certificate can fall. Flood support back in from the pieces
# next to them that are still certified; whatever the flood cannot reach has no way down.
func settle():
	if invulnerable or unsettled.is_empty(): return
	stamp += 1
	var base := stamp
	var seeds := PackedInt32Array()
	for x in unsettled:
		if alive[x]==0: continue
		for y in link_list_int(x):
			if alive[y]==1 and cert[y]==1 and mark[y]!=base:
				mark[y] = base
				seeds.append(y)
	var head := 0
	while head < seeds.size():
		var s := seeds[head]
		head += 1
		for x in link_list_int(s):
			if alive[x]==1 and cert[x]==0:
				cert[x] = 1
				parent[x] = s
				seeds.append(x)
	var k := 0
	while k < unsettled.size():
		var x := unsettled[k]
		k += 1
		if alive[x]==1 and cert[x]==0: release(str(x),Vector3.DOWN*0.1)
	unsettled = PackedInt32Array()
func refine_leaf(entry: Dictionary) -> int:
	# Bounded per instance. Do not write to the saved mesh or shared hierarchy.
	if refinements>=512: return -1
	unbatch(entry.index)
	var t0 := Time.get_ticks_usec()
	var cutter := Cutter.new()
	cutter.organic=organic
	if organic: cutter.rng.seed=variation+entry.index*1777
	var result := cutter.refine(entry.view,entry.body.position,interior_material)
	charge(Time.get_ticks_usec()-t0)
	if result.size()!=2: return -1
	if not nodes_owned:
		nodes = hierarchy.duplicate(true)
		nodes_owned = true
	var first := nodes.size()
	nodes[entry.index][1] = first
	for item in result:
		refined[nodes.size()] = item
		nodes.append([0,-1])
	refinements+=1
	return first

func replace_links(old: String, child: int):
	# A cut changes only the links incident on its parent.
	var old_index := int(old)
	var neighbors: PackedInt32Array = link_list_int(old_index)
	var a := child
	var b := child+1
	owned_adj[a] = PackedInt32Array([b])
	owned_adj[b] = PackedInt32Array([a])
	var box_a: AABB = parts[str(a)].box.grow(0.013)
	var box_b: AABB = parts[str(b)].box.grow(0.013)
	for other in neighbors:
		if not parts.has(str(other)): continue
		var list: PackedInt32Array = own_links_int(other)
		var at := list.find(old_index)
		if at>=0: list.remove_at(at)
		var other_box: AABB = parts[str(other)].box
		if other_box.intersects(box_a):
			list.append(a)
			owned_adj[a].append(other)
		if other_box.intersects(box_b):
			list.append(b)
			owned_adj[b].append(other)

# A freshly cut piece joins the graph. It is certified at once when it touches the ground
# or a piece that is still certified; otherwise settle() decides.
func graph_add(index: int):
	if index>=alive.size():
		alive.resize(index+1)
		cert.resize(index+1)
		parent.resize(index+1)
		mark.resize(index+1)
		anchored.resize(index+1)
	alive[index] = 1
	cert[index] = 0
	parent[index] = -1
	anchored[index] = 0
	if parts[str(index)].box.position.y<=bounds.position.y+0.018:
		anchored[index] = 1
		cert[index] = 1
		return
	for y in link_list_int(index):
		if y<alive.size() and alive[y]==1 and cert[y]==1:
			parent[index] = y
			cert[index] = 1
			break
	if cert[index]==0: unsettled.append(index)
func chip(id: String, point: Vector3, direction: Vector3, power: float):
	if invulnerable or reaction in [Mode.STATIC,Mode.COSMETIC,Mode.FULL,Mode.HEAVY]: return
	if reaction==Mode.CHIP and chip_count>=maxi(4,initial_count/2):
		cosmetic(to_global(point),global_basis*direction)
		return
	var levels := chip_depth if power<break_impulse*0.35 else 1
	var did_split := false
	for level in levels:
		var current: Dictionary = parts[id]
		var child := int(nodes[current.index][1])
		if child<0: child = refine_leaf(current)
		if child<0: break
		var old_id := id
		retire(current)
		parts.erase(id)
		detach(current.index)
		chipped.erase(id)
		var best := INF
		for index in [child,child+1]:
			var p := read_piece(index,true)
			if inspect: show_part(p)
			var box: AABB = p.box
			var score := point.distance_squared_to(point.clamp(box.position,box.end))+0.001*point.distance_squared_to(box.get_center())
			if score<best:
				best=score
				id=str(index)
			chipped[str(index)]=true
		replace_links(old_id,child)
		graph_add(child)
		graph_add(child+1)
		did_split=true
	if reaction==Mode.CHIP and not did_split: return
	if not did_split and not chipped.has(id) and parts[id].box.size.length()>0.05: return
	chipped.erase(id)
	chip_count+=1
	release(id,-direction*minf(1.7,0.45+power/40.0)+Vector3.UP*0.32)
	if reaction!=Mode.CHIP: settle()

func strike(id: String, point: Vector3, direction: Vector3, power: float):
	if resists("shot",power) or not accepts(power): return
	if reaction==Mode.COSMETIC:
		cosmetic(to_global(point),global_basis*direction)
		return
	if _busy():
		queued.append([0,id,point,direction,power])
		set_physics_process(true)
		return
	_hit(id,point,direction,power)

func _hit(id: String, point: Vector3, direction: Vector3, power: float):
	if invulnerable: return
	if not activated: activate()
	if id==INTACT: id=nearest(point)
	if reaction==Mode.CHIP or power<break_impulse:
		if chipping and power>=chip_impulse and parts.has(id):
			chip(id,point,direction.normalized(),power)
		return
	if reaction==Mode.FULL and substance in [0,1] and parts.has(id):
		blast(point,true,power)
		return
	var dir := direction.normalized()
	if debris.has(id):
		subdivide(id,dir*minf(2,power/75))
		return
	if not parts.has(id): return
	var away: Vector3 = parts[id].box.get_center()-point
	release(id,dir*minf(4,power/42)+away.normalized()*0.5+Vector3.UP*0.65)
	settle()

func blast(point: Vector3, all:=false, strength:=320.0):
	if resists("explosion",strength) or (not all and not accepts(strength)): return
	if reaction==Mode.COSMETIC:
		cosmetic(to_global(point),Vector3.DOWN)
		return
	if not activated:
		if not all and point.distance_to(point.clamp(bounds.position,bounds.end))>radius: return
		if _busy():
			queued.append([2,point,-1.0 if all else radius,strength])
			set_physics_process(true)
			return
		activate()
	if reaction==Mode.CHIP:
		_hit(INTACT,point,Vector3.DOWN,strength)
		return
	if not all and strength<break_impulse:
		damage_world(to_global(point),Vector3.UP,strength)
		return
	if not all:
		for id in debris.keys():
			var p: Dictionary = debris[id]
			if not is_instance_valid(p.body):
				debris.erase(id)
				continue
			var delta: Vector3 = p.body.position-point
			var local_hit: Vector3 = p.body.transform.affine_inverse()*point
			var ext: Vector3 = p.box.size/2
			if local_hit.distance_to(local_hit.clamp(-ext,ext))<radius:
				subdivide(id,delta.normalized()*1.4+Vector3.UP)
	for id in parts.keys():
		var p: Dictionary = parts[id]
		var d := point.distance_to(point.clamp(p.box.position,p.box.end))
		if all or d<radius:
			var dir: Vector3 = (p.box.get_center()-point).normalized()
			release(id,dir*(2.2 if all else 4.0-2.0*d/radius)+Vector3.UP*1.7)
	settle()

func receive_impact(kind: String, point: Vector3, direction: Vector3, power: float, body=null, reach:=0.0) -> bool:
	if invulnerable: return false
	var factor: float={"shot":shot_response,"explosion":explosion_response,"impact":impact_response}.get(kind,0.0)
	var energy:=power*factor
	if resists(kind,energy) or not accepts(energy): return false
	if reaction==Mode.COSMETIC:
		cosmetic(point,direction)
		return true
	if _busy():
		queued.append([3,kind,point,direction,energy,weakref(body),reach])
		set_physics_process(true)
		return true
	_impact(kind,point,direction,energy,body,reach)
	return true

func _impact(kind: String, point: Vector3, direction: Vector3, energy: float, body, reach: float):
	if invulnerable: return
	if kind=="explosion":
		_explode(to_local(point),reach,energy)
	elif kind=="impact" and reaction!=Mode.CHIP and energy>=break_impulse:
		var before:=loose.size()
		var first_pending:=pending.size()
		_explode(to_local(point),reach,energy)
		var kick:=direction*minf(energy/55.0,13.0)
		for i in range(before,loose.size()):
			loose[i].linear_velocity+=kick
		# Pieces still waiting for their rigid body take the kick with them.
		for i in range(first_pending,pending.size()):
			pending[i][2]+=global_basis.inverse()*kick
	else:
		var id := INTACT
		if is_instance_valid(body) and body is PhysicsBody3D and body.get_parent()==self and body.has_meta("part"):
			id = body.get_meta("part")
		_hit(id,to_local(point),global_basis.inverse()*direction,energy)


