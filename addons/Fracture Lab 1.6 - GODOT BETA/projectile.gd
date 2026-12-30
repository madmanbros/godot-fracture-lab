extends RigidBody3D
var target: Node3D
var spent := false
var incoming := Vector3.ZERO

func _integrate_forces(state: PhysicsDirectBodyState3D):
	if spent: return
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i)
		if other and other.has_meta("part") and is_instance_valid(target):
			var impulse := state.get_contact_impulse(i)
			if impulse.length() < incoming.length()*mass*0.4:
				impulse = -incoming*mass
			var at := state.get_contact_collider_position(i)
			target.call_deferred("strike",other.get_meta("part"),target.to_local(at),target.global_basis.inverse()*(-impulse),impulse.length())
			spent = true
			return


	incoming = state.linear_velocity

# Sweep the next tick as a backup for thin colliders missed by contact reporting.
func _physics_process(dt):
	if spent or not is_instance_valid(target): return
	var q := PhysicsRayQueryParameters3D.create(global_position,global_position+linear_velocity*dt+linear_velocity.normalized()*get_child(0).shape.radius,3)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider.has_meta("part"): return
	target.call_deferred("strike",hit.collider.get_meta("part"),target.to_local(hit.position),target.global_basis.inverse()*linear_velocity,mass*linear_velocity.length())
	spent = true


