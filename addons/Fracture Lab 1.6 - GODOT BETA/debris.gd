extends Node
# Global loose-body budget.
#
# Add one node to a level. Models find it through the group "fracture_debris".
#
# var max_bodies: int        Global cap on tracked loose bodies. 0 = unlimited.
# var tracked: int           Bodies currently under budget control.
# var despawned: int         Bodies removed through model.forget().
# track(model, body)         A piece became loose.
# drop(model, body)          The model removed or replaced that body (do not free it).
# untrack(model)             The model is leaving the tree; forget all of its bodies.
#
# Over budget, sleeping or slow bodies are preferred within a 32-entry scan; if none
# is calm, the oldest eligible body is used. A body must be tracked for about 0.75 s
# before it can be chosen. Despawns run in _process (at most 128 per frame), never
# inside track(), so model bookkeeping is not mutated during a damage loop. Tokens
# stay in track order; removed or freed entries are skipped lazily.
#
# The age rule alone cannot bound a burst, because a collapse can spawn thousands of
# pieces in under a second. Past a hard limit of max_bodies plus 25 percent (at least
# 32 more) the oldest bodies are removed regardless of age, at most 512 per frame.

const MIN_AGE := 0.75
const MIN_AGE_USEC := 750000
const SLOW_LINEAR_SQ := 0.36
const SLOW_ANGULAR_SQ := 2.25
const SCAN_LIMIT := 32
const DESPAWN_PER_FRAME := 128

# The hard limit is max_bodies plus this share of it, and at least this many bodies on top.
@export_range(0.0, 1.0, 0.05) var overflow := 0.25
@export_range(0, 1024, 1) var min_overflow := 32

class Entry:
	var token := 0
	var model: Node3D
	var body: RigidBody3D
	var model_id := 0
	var body_id := 0
	var at := 0
	var frame := 0

var max_bodies := 0:
	set(value):
		max_bodies = maxi(0, value)
		if not _busy: _reschedule()
@export var keep_rubble := true
var _cursor := 0
var tracked := 0
var despawned := 0

var _entries := {}
var _bodies := {}
var _ownership := {}
var _ring := []
var _head := 0
var _next := 1
var _busy := false

func _ready():
	add_to_group(&"fracture_debris")
	for model in get_tree().get_nodes_in_group(&"fracture_models"):
		if model.has_method(&"join_services"): model.join_services()
	_reschedule()

func _process(_delta: float) -> void:
	if keep_rubble and tracked>0:
		# Bounded round-robin inspection, including when below the cap.
		var frame:=Engine.get_physics_frames()
		for i in mini(32,_ring.size()-_head):
			if _cursor<_head or _cursor>=_ring.size(): _cursor=_head
			var token:int=_ring[_cursor]
			_cursor+=1
			var e:Entry=_entries.get(token)
			if not e: continue
			if not _alive(e): _remove(token)
			elif frame-e.frame>=Engine.physics_ticks_per_second and e.body.sleeping:
				_despawn(token)
		_advance()
		_tidy()
	if max_bodies > 0 and tracked > max_bodies:
		_enforce(DESPAWN_PER_FRAME, false)
		var hard := hard_limit()
		if tracked > hard:
			_enforce(mini(tracked - hard, DESPAWN_PER_FRAME * 4), true)
	_reschedule()

func hard_limit() -> int:
	return max_bodies + maxi(min_overflow, int(max_bodies * overflow))

func track(model, body) -> void:
	if not is_instance_valid(model) or not is_instance_valid(body): return
	if model.is_queued_for_deletion() or body.is_queued_for_deletion(): return
	var bid: int = body.get_instance_id()
	var old: int = _bodies.get(bid, -1)
	if old != -1:
		var prior: Entry = _entries.get(old)
		if prior != null and prior.body == body:
			if prior.model == model: return
			_remove(old)
		else:
			_bodies.erase(bid)
	var entry := Entry.new()
	entry.token = _next
	_next += 1
	entry.model = model
	entry.body = body
	entry.model_id = model.get_instance_id()
	entry.body_id = bid
	entry.at = Time.get_ticks_usec()
	entry.frame = Engine.get_physics_frames()
	_entries[entry.token] = entry
	_bodies[bid] = entry.token
	var owned = _ownership.get(entry.model_id)
	if owned == null:
		owned = {}
		_ownership[entry.model_id] = owned
	owned[entry.token] = true
	_ring.append(entry.token)
	tracked += 1
	_reschedule()

func drop(_model, body) -> void:
	if not is_instance_valid(body):
		_sweep()
		return
	var token: int = _bodies.get(body.get_instance_id(), -1)
	if token != -1:
		var entry: Entry = _entries.get(token)
		if entry != null and entry.body == body: _remove(token)
	_tidy()
	_reschedule()

func untrack(model) -> void:
	if not is_instance_valid(model):
		_sweep()
		return
	var owned = _ownership.get(model.get_instance_id())
	if owned != null:
		for token in owned.keys(): _remove(token)
	_tidy()
	_reschedule()

func _reschedule() -> void:
	if not is_inside_tree(): return
	var over := (keep_rubble and tracked>0) or (max_bodies > 0 and tracked > max_bodies)
	if is_processing() != over: set_process(over)

func _enforce(limit: int, force: bool) -> void:
	if _busy or max_bodies <= 0 or tracked <= max_bodies: return
	_busy = true
	var frame := Engine.get_physics_frames()
	var now := Time.get_ticks_usec()
	var frames := maxi(1, roundi(Engine.physics_ticks_per_second * MIN_AGE))
	var cap := max_bodies
	var done := 0
	while tracked > cap and done < limit:
		var token := _pick(frame, now, frames, force)
		if token == 0: break
		_despawn(token)
		done += 1
	_busy = false
	_tidy()
	_reschedule()

func _pick(frame: int, now: int, frames: int, force: bool) -> int:
	for attempt in 2:
		_advance()
		if _head >= _ring.size(): return 0
		var fallback := 0
		var live := 0
		var scanned := 0
		var i := _head
		while i < _ring.size() and scanned < SCAN_LIMIT:
			scanned += 1
			var token: int = _ring[i]
			i += 1
			var entry: Entry = _entries.get(token)
			if entry == null: continue
			if not _alive(entry):
				_remove(token)
				continue
			if not force and frame - entry.frame < frames and now - entry.at < MIN_AGE_USEC: break
			live += 1
			if fallback == 0: fallback = token
			if _calm(entry.body): return token
		if fallback != 0: return fallback
		# Only dead entries were in reach: compact the ring and look once more.
		if live == 0 and scanned >= SCAN_LIMIT: _filter()
	return 0

func _despawn(token: int) -> void:
	var entry: Entry = _entries.get(token)
	if entry == null: return
	_remove(token)
	var model := entry.model
	var body := entry.body
	if not is_instance_valid(model) or not is_instance_valid(body): return
	if model.is_queued_for_deletion() or body.is_queued_for_deletion(): return
	if keep_rubble and model.has_method(&"park_rubble"):
		model.park_rubble(body)
	elif model.has_method(&"forget"):
		model.forget(body)
	else:
		body.queue_free()
	despawned += 1

func _advance() -> void:
	var size := _ring.size()
	while _head < size and not _entries.has(_ring[_head]):
		_head += 1

func _tidy() -> void:
	var size := _ring.size()
	if _head >= size:
		_ring.clear()
		_head = 0
		return
	if _head > 0 and (_head >= 1024 or _head * 2 >= size):
		_ring = _ring.slice(_head)
		_head = 0
		size = _ring.size()
	if size - _head > _entries.size() * 2 + 64:
		_filter()

func _filter() -> void:
	var kept := []
	for i in range(_head, _ring.size()):
		var token: int = _ring[i]
		if _entries.has(token): kept.append(token)
	_ring = kept
	_head = 0

func _remove(token: int) -> void:
	var entry: Entry = _entries.get(token)
	if entry == null: return
	_entries.erase(token)
	if _bodies.get(entry.body_id, -1) == token: _bodies.erase(entry.body_id)
	var owned = _ownership.get(entry.model_id)
	if owned != null:
		owned.erase(token)
		if owned.is_empty(): _ownership.erase(entry.model_id)
	tracked = maxi(0, tracked - 1)

func _sweep() -> void:
	for token in _entries.keys():
		var entry: Entry = _entries[token]
		if not _alive(entry): _remove(token)
	_tidy()
	_reschedule()

func _alive(entry: Entry) -> bool:
	if not is_instance_valid(entry.model) or not is_instance_valid(entry.body): return false
	return not entry.model.is_queued_for_deletion() and not entry.body.is_queued_for_deletion()

func _calm(body: RigidBody3D) -> bool:
	if body.sleeping: return true
	return body.linear_velocity.length_squared() <= SLOW_LINEAR_SQ and body.angular_velocity.length_squared() <= SLOW_ANGULAR_SQ
