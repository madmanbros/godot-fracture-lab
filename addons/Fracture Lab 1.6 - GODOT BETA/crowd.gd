extends Node3D
# Intact-copy batch renderer.
#
# Add one node to a level. Every intact Fracture Lab model finds it through the
# group "fracture_crowd". Models also join the group "fracture_models" and call
# join_services() when a manager appears after they were added.
#
# register(model)   -> bool   Take over drawing the intact model: hide its
#                              "EditorPreview" child and draw those meshes as
#                              one MultiMeshInstance3D per distinct (mesh,
#                              surface) shared by every model. Returns false for
#                              activated models, models owned by another crowd,
#                              models without a preview and when disabled.
# unregister(model) -> void   Stop drawing the model. Called on activation and
#                              when the model leaves the tree.
#
# On _exit_tree restore visibility for every model still registered and erase
# the meta, so removing the manager never leaves invisible objects.
#
# Culling: each batch node carries one custom AABB. It is exact for the first instance and grows
# when an instance is added, moved or shown again. Removals leave it alone, so a batch is never
# walked on the frame a model breaks. It is tightened by a full walk only when a moved instance
# or a halved count made it generous, at most once per 120 frames per batch, and never on a frame
# where a model activated. A generous box costs no draw work, because a MultiMesh is culled as a whole.

@export var enabled := true

const GROWTH := 2
const MIN_CAPACITY := 16

var models := {}      # model instance id -> record
var records := []     # slot -> record
var tracked := []     # slot -> model; untyped, because a pruned slot can hold a freed object for a moment
var seen: Array[Transform3D] = []  # slot -> last synced model transform
var shown: Array[bool] = []        # slot -> last synced tree visibility
var batches := {}     # source Mesh -> batch cache
var batch_list := []  # every batch, for AABB refresh and inspection
var batch_nodes := [] # every MultiMeshInstance3D created here
var hidden := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
var _activation_frame := -1
var _swept := 0

func _enter_tree():
	add_to_group(&"fracture_crowd")
	# _ready does the first join; a later re-entry joins again.
	if is_node_ready(): join_all()

func _ready():
	add_to_group(&"fracture_crowd")
	join_all()

func join_all():
	if not is_inside_tree(): return
	for node in get_tree().get_nodes_in_group(&"fracture_models"):
		if node.has_method("join_services"): node.join_services()
	set_process(not _idle())

func _exit_tree():
	for id in models:
		var rec: Dictionary = models[id]
		var model = rec.model
		if is_instance_valid(model):
			detach_owner(model)
			var preview = rec.preview
			if is_instance_valid(preview): preview.show()
		rec.entries.clear()
	models.clear()
	records.clear()
	tracked.clear()
	seen.clear()
	shown.clear()
	for node in batch_nodes:
		if is_instance_valid(node): node.queue_free()
	batch_nodes.clear()
	batch_list.clear()
	batches.clear()
	set_process(false)

func register(model: Node3D) -> bool:
	if not enabled or not is_inside_tree() or not is_instance_valid(model): return false
	if model.get("activated") == true: return false
	var id := model.get_instance_id()
	if models.has(id): return true
	if model.has_meta(&"fracture_crowd"):
		var who = model.get_meta(&"fracture_crowd")
		if is_instance_valid(who) and who != self: return false
	var preview := model.get_node_or_null("EditorPreview") as Node3D
	if not preview: return false
	var xf: Transform3D = model.global_transform if model.is_inside_tree() else model.transform
	var on: bool = model.is_inside_tree() and model.is_visible_in_tree()
	var copies := []
	gather(preview, preview.transform, copies)
	var slot := records.size()
	var rec := {"id": id, "slot": slot, "model": model, "preview": preview, "entries": []}
	var entries := []
	for item in copies:
		var copy: MeshInstance3D = item[0]
		var rel: Transform3D = item[1]
		var mesh: Mesh = copy.mesh
		var world: Transform3D = xf * rel if on else hidden
		var shadow := int(copy.cast_shadow)
		var forced: Material = copy.material_override
		for s in mesh.get_surface_count():
			var mat: Material = forced if forced else copy.get_active_material(s)
			var batch = lookup(mesh, s, mat, shadow)
			if batch == null: continue
			var count: int = batch.count
			if count >= batch.capacity: grow(batch, maxi(batch.capacity * GROWTH, count + 1))
			var entry := {"batch": batch.id, "index": count, "rel": rel, "model": id, "on": on, "xf": world}
			entries.append(entry)
			batch.owners.append(entry)
			batch.count = count + 1
			var mm: MultiMesh = batch.mm
			mm.set_instance_transform(count, world)
			mm.visible_instance_count = count + 1
			if count == 0:
				batch.node.visible = true
				batch.empty_since = 0
			if on:
				# The box grows with every instance that is added; nothing shrinks it on removal.
				var world_box: AABB = world * batch.box
				batch.extent = world_box if batch.shown == 0 else batch.extent.merge(world_box)
				batch.node.custom_aabb = batch.extent
				batch.shown += 1
			if batch.count > batch.peak: batch.peak = batch.count
	rec.entries = entries
	models[id] = rec
	records.append(rec)
	tracked.append(model)
	seen.append(xf)
	shown.append(on)
	preview.hide()
	model.set_meta(&"fracture_crowd", self)
	set_process(true)
	return true

func unregister(model: Node3D) -> void:
	if not is_instance_valid(model): return
	var id := model.get_instance_id()
	if not models.has(id): return
	var rec: Dictionary = models[id]
	var preview = rec.preview
	if model.get("activated") == true: _activation_frame = Engine.get_process_frames()
	remove_record(id)
	detach_owner(model)
	# The model draws itself again until a crowd takes it back, so leaving the tree never hides it.
	if is_instance_valid(preview): preview.show()

func detach_owner(model: Node3D) -> void:
	if not model.has_meta(&"fracture_crowd"): return
	var who = model.get_meta(&"fracture_crowd")
	if is_instance_valid(who) and who == self: model.remove_meta(&"fracture_crowd")

# Copies relative to the model: preview transform and every copy transform.
func gather(node: Node, xf: Transform3D, out: Array) -> void:
	for child in node.get_children():
		var next := xf
		if child is Node3D:
			var n := child as Node3D
			if not n.visible: continue
			next = xf * n.transform
		if child is MeshInstance3D:
			var view := child as MeshInstance3D
			if view.mesh and view.mesh.get_surface_count() > 0: out.append([view, next])
		gather(child, next, out)

# Fast path for the shared case: same material and shadow as the first copy.
func lookup(mesh: Mesh, surface: int, mat: Material, shadow: int):
	var cache = batches.get(mesh)
	if cache == null:
		cache = {"shadow": shadow, "mats": [], "list": [], "ready": PackedByteArray(), "extra": {}}
		batches[mesh] = cache
	if shadow == cache.shadow and surface < cache.ready.size() and cache.ready[surface] == 1 and cache.mats[surface] == mat:
		return cache.list[surface]
	var key := Vector3i(surface, shadow, mat.get_instance_id() if mat else 0)
	var extra: Dictionary = cache.extra
	if extra.has(key): return extra[key]
	var batch = make_batch(mesh, surface, mat, shadow)
	if batch == null:
		extra[key] = null
		return null
	if shadow == cache.shadow:
		var size: int = cache.ready.size()
		if surface >= size:
			cache.mats.resize(surface + 1)
			cache.list.resize(surface + 1)
			cache.ready.resize(surface + 1)
		cache.mats[surface] = mat
		cache.list[surface] = batch
		cache.ready[surface] = 1
	else:
		extra[key] = batch
	return batch

func make_batch(mesh: Mesh, surface: int, mat: Material, shadow: int):
	var tool := SurfaceTool.new()
	tool.create_from(mesh, surface)
	var single := tool.commit()
	if not single: return null
	if mat: single.surface_set_material(0, mat)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = single
	mm.instance_count = MIN_CAPACITY
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = "Batch%d_%d" % [mesh.get_instance_id(), surface]
	node.multimesh = mm
	node.top_level = true
	node.cast_shadow = shadow
	node.visible = false
	add_child(node)
	node.transform = Transform3D.IDENTITY
	# extent is the box the node is culled by: exact for the first instance, grown by later ones, tightened by rebuild().
	var batch := {"id": batch_list.size(), "node": node, "mm": mm, "mesh": single, "box": single.get_aabb(), "count": 0, "capacity": MIN_CAPACITY, "owners": [], "src": mesh, "surface": surface, "shadow": shadow, "key": Vector3i(surface, shadow, mat.get_instance_id() if mat else 0), "extent": AABB(), "shown": 0, "peak": 0, "shrink": false, "skips": 0, "empty_since": 0}
	batch_list.append(batch)
	batch_nodes.append(node)
	return batch

# MultiMesh instance_count is fixed, so growing reallocates and copies.
func grow(batch: Dictionary, capacity: int) -> void:
	var old: MultiMesh = batch.mm
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = old.mesh
	mm.instance_count = capacity
	mm.visible_instance_count = batch.count
	for i in batch.count: mm.set_instance_transform(i, old.get_instance_transform(i))
	batch.mm = mm
	batch.capacity = capacity
	batch.node.multimesh = mm

# Swap-remove keeps live instances dense inside visible_instance_count.
func drop_entry(entry: Dictionary) -> void:
	var batch: Dictionary = batch_list[entry.batch]
	var last: int = batch.count - 1
	batch.count = last
	batch.mm.visible_instance_count = last
	batch.node.visible = last > 0
	if entry.on: batch.shown -= 1
	if last == 0: batch.empty_since = Time.get_ticks_msec()
	elif last * 2 < batch.peak: batch.shrink = true
	if entry.index == last:
		batch.owners.pop_back()
		return
	var moved: Dictionary = batch.owners[last]
	batch.owners[entry.index] = moved
	batch.owners.pop_back()
	moved.index = entry.index
	batch.mm.set_instance_transform(entry.index, moved.xf)

func remove_record(id: int) -> void:
	var rec: Dictionary = models[id]
	models.erase(id)
	var slot: int = rec.slot
	var last: int = records.size() - 1
	if slot != last:
		var moved: Dictionary = records[last]
		records[slot] = moved
		moved.slot = slot
		tracked[slot] = tracked[last]
		seen[slot] = seen[last]
		shown[slot] = shown[last]
	records.pop_back()
	tracked.pop_back()
	seen.pop_back()
	shown.pop_back()
	for entry in rec.entries: drop_entry(entry)
	rec.entries.clear()
	if records.is_empty(): set_process(not _idle())

func _process(_delta: float) -> void:
	if not tracked.is_empty():
		var stale := []
		for i in tracked.size():
			var raw = tracked[i]
			if not is_instance_valid(raw):
				stale.append(records[i])
				continue
			var model: Node3D = raw
			var xf: Transform3D = model.global_transform
			var on: bool = model.is_visible_in_tree()
			if on == shown[i] and xf == seen[i]: continue
			var flipped: bool = on != shown[i]
			seen[i] = xf
			shown[i] = on
			if not on and not flipped: continue
			for entry in records[i].entries:
				var batch: Dictionary = batch_list[entry.batch]
				if on:
					entry.xf = xf * entry.rel
					var world_box: AABB = entry.xf * batch.box
					batch.extent = world_box if batch.shown == 0 else batch.extent.merge(world_box)
					batch.node.custom_aabb = batch.extent
					batch.shrink = true
					if not entry.on: batch.shown += 1
				else:
					entry.xf = hidden
					if entry.on: batch.shown -= 1
				entry.on = on
				batch.mm.set_instance_transform(entry.index, entry.xf)
		for rec in stale:
			rec.model = null
			remove_record(rec.id)
		# A shrink walks every instance, so it is staggered and never lands on a frame where a model activated.
		var frame := Engine.get_process_frames()
		for batch in batch_list:
			if batch == null or not batch.shrink or (frame + batch.id) % 120 != 0: continue
			if frame != _activation_frame:
				rebuild(batch)
			else:
				# A steady stream of activations must not starve the shrink for ever.
				batch.skips += 1
				if batch.skips > 4: rebuild(batch)
	var now := Time.get_ticks_msec()
	if now - _swept >= 2000:
		_swept = now
		sweep_batches(now)
		if _idle(): set_process(false)

# Exact box from the live instances.
func rebuild(batch: Dictionary) -> void:
	var box := AABB(Vector3.ZERO, Vector3.ZERO)
	var first := true
	for entry in batch.owners:
		if not entry.on: continue
		var world: AABB = entry.xf * batch.box
		box = world if first else box.merge(world)
		first = false
	batch.extent = box
	batch.node.custom_aabb = box
	batch.peak = batch.count
	batch.shrink = false
	batch.skips = 0

# A batch that has drawn nothing for two seconds gives its mesh copy and instance buffer back.
func sweep_batches(now: int) -> void:
	for id in batch_list.size():
		var batch = batch_list[id]
		if batch == null or batch.count > 0: continue
		if batch.empty_since == 0: batch.empty_since = now
		elif now - batch.empty_since >= 2000: free_batch(id)

func free_batch(id: int) -> void:
	var batch: Dictionary = batch_list[id]
	batch_list[id] = null
	batch_nodes.erase(batch.node)
	if is_instance_valid(batch.node): batch.node.queue_free()
	var cache = batches.get(batch.src)
	if cache == null: return
	if cache.shadow == batch.shadow and batch.surface < cache.ready.size() and cache.ready[batch.surface] == 1 and cache.list[batch.surface] == batch:
		cache.ready[batch.surface] = 0
		cache.list[batch.surface] = null
		cache.mats[batch.surface] = null
	else:
		cache.extra.erase(batch.key)
	var left := false
	for flag in cache.ready:
		if flag == 1:
			left = true
			break
	if not left:
		for value in cache.extra.values():
			if value != null:
				left = true
				break
	if not left: batches.erase(batch.src)

# Nothing left to track and no batch waiting to be swept.
func _idle() -> bool:
	if not records.is_empty(): return false
	for batch in batch_list:
		if batch != null: return false
	return true
