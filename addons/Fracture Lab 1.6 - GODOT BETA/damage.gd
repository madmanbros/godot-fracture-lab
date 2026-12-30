extends RefCounted

# Shared damage dispatch for hitscan, area damage and contact events.
static func shoot(world: World3D, origin: Vector3, direction: Vector3, strength:=100.0, distance:=150.0, exclude: Array[RID]=[], mask:=0xffffffff) -> Dictionary:
	var dir := direction.normalized()
	var q := PhysicsRayQueryParameters3D.create(origin,origin+dir*distance,mask,exclude)
	var hit := world.direct_space_state.intersect_ray(q)
	if hit and hit.collider is PhysicsBody3D:
		var obj = hit.collider.get_parent()
		if obj and obj.has_method("receive_impact"):
			obj.receive_impact("shot",hit.position,dir,strength,hit.collider)
	return hit

static func explode(world: World3D, origin: Vector3, radius:=5.0, strength:=350.0, exclude: Array[RID]=[], mask:=0xffffffff) -> int:
	if radius<=0 or strength<=0: return 0
	var space := world.direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius=radius
	query.shape=sphere
	query.transform=Transform3D(Basis.IDENTITY,origin)
	query.collision_mask=mask
	query.exclude=exclude
	var hits := {}
	for contact in space.intersect_shape(query,4096):
		var body=contact.collider
		if not body is PhysicsBody3D: continue
		var obj=body.get_parent()
		if not obj or not obj.has_method("receive_impact") or hits.has(obj): continue
		var p: Vector3=obj.to_local(origin)
		var box: AABB=obj.bounds
		var near: Vector3=p.clamp(box.position,box.end)
		var d:=near.distance_to(p)
		if d>=radius: continue
		var aim: Vector3=obj.to_global(near.lerp(box.get_center(),0.18))
		var ray=space.intersect_ray(PhysicsRayQueryParameters3D.create(origin,aim,mask,exclude))
		if ray and ray.collider.get_parent()!=obj: continue
		hits[obj]=d
	for obj in hits:
		var factor: float=1.0-hits[obj]/radius
		obj.receive_impact("explosion",origin,Vector3.UP,strength*factor,null,radius)
	return hits.size()

static func ram(body: PhysicsBody3D, point: Vector3, velocity: Vector3, mass: float, normal: Vector3) -> bool:
	var obj=body.get_parent()
	if not obj or not obj.has_method("receive_impact"): return false
	var speed:=absf(velocity.dot(normal.normalized()))
	if speed<1.5: return false
	var power:=speed*sqrt(maxf(0,mass))*0.72
	return obj.receive_impact("impact",point,velocity.normalized(),power,body,clampf(speed*0.095,0.28,2.4))

