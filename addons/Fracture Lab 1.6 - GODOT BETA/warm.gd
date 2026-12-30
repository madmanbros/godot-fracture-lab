extends Node
# Builds the collision hulls and the support graph of baked models ahead of time, a few
# milliseconds per frame, so the first hit on an object does not stall the game.
# Add one node to a level; models find it through the group "fracture_warm".
# Call warm_all() to finish at once (for example behind a loading screen) or await finished.
# finished is emitted once per batch of work. Awaiting it after the batch is already done never
# returns: check is_ready() first.
# Order: one library at a time, all of its hulls (initial pieces, then secondary) before the next
# library starts. A library's secondary hulls are therefore ready before a later library's initial ones.

signal finished

# Milliseconds of hull building per frame. 0 builds nothing until warm_all() is called; raising it
# later takes effect with the next library that registers.
@export_range(0.0, 8.0, 0.1) var budget_ms := 1.5
@export var enabled := true

const Support = preload("support.gd")
# Shapes per warm holder. Adding to one body gets slower with every shape it already holds.
const HOLDER_SHAPES := 128

var _queue: Array = []
var _seen := {}
var _holder: StaticBody3D
var _library: Resource
var _cursor := 0
var _warmed := 0
var _done := false

func _ready() -> void:
	add_to_group(&"fracture_warm")
	set_process(false)
	if not enabled: return
	for model in get_tree().get_nodes_in_group(&"fracture_models"):
		if model.has_method("join_services"): model.join_services()

func _exit_tree() -> void:
	_drop_holder()

# A model hands over its library when it enters the tree.
func register(library: Resource) -> void:
	if not enabled or library == null: return
	var id := library.get_instance_id()
	if _seen.has(id) and _seen[id].get_ref() != null: return
	_seen[id] = weakref(library)
	_queue.append(library)
	_done = false
	set_process(true)

func pending() -> int:
	return _queue.size() + (1 if _library != null else 0)

func warmed() -> int:
	return _warmed

# True when every library registered so far has been warmed.
func is_ready() -> bool:
	return _queue.is_empty() and _library == null

func _process(_dt: float) -> void:
	if budget_ms <= 0.0:
		# Nothing is built until warm_all() is called, so the frame callback is not needed.
		set_process(false)
		return
	var start := Time.get_ticks_usec()
	var limit := int(budget_ms * 1000.0)
	while true:
		if _library == null:
			if _queue.is_empty():
				_finish()
				return
			_library = _queue.pop_front()
			_cursor = 0
			if _library.support == null:
				_library.support = Support.for_library(_library)
		var hulls: Array = _library.hulls
		while _cursor < hulls.size():
			if _holder == null:
				# In the tree with no layers, so the physics engine builds the hulls but nothing collides.
				_holder = StaticBody3D.new()
				_holder.name = "WarmHolder"
				_holder.collision_layer = 0
				_holder.collision_mask = 0
				add_child(_holder)
			var token := _holder.create_shape_owner(_holder)
			_holder.shape_owner_add_shape(token, hulls[_cursor])
			_cursor += 1
			# Measured on a 3000-hull library: 0.04 ms per shape for the first two hundred, 0.40 ms for
			# the last two hundred. A holder takes a bounded number of shapes, then a new one starts.
			# Checked before the budget, so a holder never takes more than HOLDER_SHAPES.
			if _cursor % HOLDER_SHAPES == 0: _drop_holder()
			if Time.get_ticks_usec() - start >= limit: return
		_warmed += 1
		_library = null
		_drop_holder()

# Build everything that is still queued right now, ignoring the frame budget.
func warm_all() -> void:
	var saved := budget_ms
	budget_ms = 1000000.0
	while pending() > 0:
		_process(0.0)
	budget_ms = saved
	if not _queue.is_empty() or _library != null: return
	_finish()

# Emitted once per batch of work: warm_all() reaches the same empty queue as the frame loop.
func _finish() -> void:
	if _done: return
	_done = true
	_drop_holder()
	set_process(false)
	finished.emit()

func _drop_holder() -> void:
	if _holder == null: return
	_holder.queue_free()
	_holder = null