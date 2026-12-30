extends Node
# Add as a child of a RigidBody3D or VehicleBody3D.
const Damage = preload("damage.gd")
var vehicle: RigidBody3D
var incoming := Vector3.ZERO
var recent := {}
var hits := 0

func _ready():
	vehicle=get_parent() as RigidBody3D
	if not vehicle:
		set_physics_process(false)
		return
	vehicle.max_contacts_reported=maxi(vehicle.max_contacts_reported,16)
	vehicle.contact_monitor=true
	vehicle.body_shape_entered.connect(contact)

@export var predictive_ramming := true
@export_range(0.0, 3.0, 0.05) var resistance := 1.0
@export_range(0.0,0.3,0.01) var minimum_loss_fraction := 0.08
@export var cumulative_impacts := true
@export_range(0.5,5.0,0.1) var recovery_seconds := 2.8
var chain_speed:=0.0
var chain_weight:=0.0
var gap:=0.0
var heading:=Vector3.ZERO
var loss := 0.0
var restart_delay:=0.0

func clear_chain():
	chain_weight=0.0
	gap=0.0
	chain_speed=0.0
	heading=Vector3.ZERO

func impact_loss(speed:float, alignment:float, ordinary:float, direction:Vector3)->float:
	if not cumulative_impacts or resistance<=0: return ordinary
	if gap>=recovery_seconds or chain_weight==0 or heading.dot(direction)<0.5:
		clear_chain()
		chain_speed=speed
	else:
		# Short gaps retain momentum loss. Longer gaps fade continuously to a single hit.
		chain_weight*=1.0-smoothstep(recovery_seconds*0.55,recovery_seconds,gap)
	chain_weight+=alignment
	gap=0.0
	heading=direction
	if chain_weight<=1.0: return ordinary
	var fraction:=clampf(1.0-0.30*(chain_weight-1.0),0.0,1.0)
	var target:=chain_speed*fraction
	return maxf(ordinary,(speed-loss-target)*minf(resistance,1.0))

var bumper: CollisionShape3D
var probe:=BoxShape3D.new()

func reset_impacts():
	hits=0
	restart_delay=0.0
	clear_chain()
	loss=0
	recent.clear()
	incoming=Vector3.ZERO

func _physics_process(dt):
	restart_delay=maxf(0,restart_delay-dt)
	incoming=vehicle.linear_velocity
	if not predictive_ramming: return
	var v:=Vector3(incoming.x,0,incoming.z)
	var speed:=v.length()
	gap+=dt
	if gap>=recovery_seconds: clear_chain()
	if speed<0.001 or (heading!=Vector3.ZERO and v.dot(heading)<0):
		clear_chain()
		loss=0
		return
	if speed<1.5:
		apply_loss(v,dt)
		return
	if not is_instance_valid(bumper):
		for child in vehicle.get_children():
			if child is CollisionShape3D and child.shape is BoxShape3D:
				bumper=child
				break
	if bumper and not bumper.disabled:
		var q:=PhysicsShapeQueryParameters3D.new()
		var size:Vector3=bumper.shape.size
		probe.size=Vector3(size.x,maxf(0.01,size.y-0.10),size.z)
		q.margin=0.025
		q.shape=probe
		q.transform=bumper.global_transform
		q.transform.origin+=v*dt*1.35
		q.collision_mask=vehicle.collision_mask
		q.exclude=[vehicle.get_rid()]
		for result in vehicle.get_world_3d().direct_space_state.intersect_shape(q,32):
			var body=result.collider
			if not body is StaticBody3D: continue
			var obj=body.get_parent()
			if not obj or not obj.has_method("permits_ram") or not obj.permits_ram(): continue
			var id:int=obj.get_instance_id()
			if recent.has(id) and Time.get_ticks_msec()-recent[id]<230: continue
			var box:AABB=obj.bounds
			var local:Vector3=obj.to_local(vehicle.global_position)
			var point:Vector3=obj.to_global(local.clamp(box.position,box.end))
			var normal:Vector3=(vehicle.global_position-point).normalized()
			var closing:=maxf(0,-v.dot(normal))
			var power:float=closing*sqrt(vehicle.mass)*0.72
			var threshold:float=obj.break_impulse/maxf(0.001,obj.impact_response)
			# Large structures and weak impacts still use ordinary contact physics.
			if obj.impact_response<=0 or power<threshold or box.size.length()>4.5: continue
			if not obj.receive_impact("impact",point,v.normalized(),power,body,box.size.length()+0.1): continue
			recent[id]=Time.get_ticks_msec()
			hits+=1
			vehicle.add_collision_exception_with(body)
			for chunk in obj.chunks.values():
				if is_instance_valid(chunk): vehicle.add_collision_exception_with(chunk)
			# Dissipate fracture work plus momentum transferred to the prop.
			var prop_mass:=clampf(box.get_volume()*(65.0 if obj.wood or obj.substance in [2,3] else 120.0),15,450)
			var remaining:=sqrt(maxf(0,speed*speed-2.0*threshold*24.0/vehicle.mass))
			remaining*=vehicle.mass/(vehicle.mass+prop_mass)
			var reduction:=maxf(speed*minimum_loss_fraction,speed-remaining)
			loss=minf(speed,loss+impact_loss(speed,closing/speed,resistance*reduction*closing/speed,v.normalized()))
	apply_loss(v,dt)

func apply_loss(v:Vector3,dt:float):
	var speed:=v.length()
	if loss>0:
		var step:=minf(speed,minf(loss,dt*32.0))
		vehicle.linear_velocity-=v.normalized()*step
		loss-=step
		if speed-step<0.001:
			restart_delay=0.35
			loss=0
			clear_chain()

func contact(_rid: RID,body: Node,_index: int,_local: int):
	if not body is PhysicsBody3D or incoming.length()<1.5: return
	var obj=body.get_parent()
	if not obj or not obj.has_method("receive_impact"): return
	var id=obj.get_instance_id()
	var now=Time.get_ticks_msec()
	if now-recent.get(id,-1000)<230: return
	recent[id]=now
	var box: AABB=obj.bounds
	var point: Vector3=obj.to_global(obj.to_local(vehicle.global_position).clamp(box.position,box.end))
	var normal=(vehicle.global_position-point).normalized()
	apply.call_deferred(body,point,incoming,normal)

func apply(body,point,velocity,normal):
	if is_instance_valid(body) and Damage.ram(body,point,velocity,vehicle.mass,normal): hits+=1







