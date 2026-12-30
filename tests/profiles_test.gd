extends Node3D
const Profiles=preload("res://addons/Fracture Lab 1.6 - GODOT BETA/profiles.gd")
const Baker=preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")
var failures:=0
func check(ok:bool,what:String):
	if not ok:
		print("FAIL ",what)
		failures+=1

func volume(lib,n:int)->float:
	var sum:=0.0
	for i in n:
		var mesh:Mesh=lib.meshes[i]
		var f:=mesh.get_faces()
		var v:=0.0
		for j in range(0,f.size(),3):
			v+=f[j].dot(f[j+1].cross(f[j+2]))/6.0
		sum+=absf(v)
	return sum

func _ready():
	var fx=preload("res://addons/Fracture Lab 1.6 - GODOT BETA/effects.gd").new()
	add_child(fx)
	var src:=MeshInstance3D.new()
	src.mesh=BoxMesh.new()
	var prev:=PackedVector3Array()
	for seed_value in [0,7253,8532]:
		var b=Baker.new()
		b.organic=seed_value!=0
		b.variation=seed_value
		var time:=Time.get_ticks_usec()
		var obj=b.generate(src,32,true,null,null,true)
		var total:=volume(obj.library,32)
		print("geometry ",seed_value," ms ",(Time.get_ticks_usec()-time)*.001," volume ",total)
		check(absf(total-1.0)<0.002,"volume")
		var children:=0.0
		for i in 32:
			var first:int=obj.library.hierarchy[i][1]
			if first<0:
				print("no split ",i)
				continue
			for c in [first,first+1]:
				var tri:PackedVector3Array=obj.library.meshes[c].get_faces()
				var signed_volume:=0.0
				for j in range(0,tri.size(),3):
					signed_volume+=tri[j].dot(tri[j+1].cross(tri[j+2]))/6.0
				children+=absf(signed_volume)
		print("child volume ",children)
		check(absf(children-1.0)<0.003,"chip volume")
		check(prev!=obj.library.centers,"different cuts")
		prev=obj.library.centers
		obj.free()
	for mode in 6:
		for mat in 7:
			var baker=Baker.new()
			baker.organic=true
			var obj=baker.generate(src,8 if mode>=2 else 0,mode>=3,null,null,mode in [2,3])
			Profiles.apply_to(obj,mode,mat)
			var pack:=PackedScene.new()
			check(pack.pack(obj)==OK,"pack")
			obj.free()
			var t=pack.instantiate()
			if "--disk" in OS.get_cmdline_user_args():
				var path:="user://fracture16_"+str(Time.get_ticks_usec())+".scn"
				check(ResourceSaver.save(pack,path)==OK,"save")
				var saved:=ResourceLoader.load(path,"PackedScene",ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
				t.free()
				t=saved.instantiate()
				DirAccess.remove_absolute(path)
			t.release_budget_ms=0
			add_child(t)
			var tag:=str([mode,mat])
			check(t.reaction==mode and t.substance==mat and t.organic,"pack "+tag)
			check(t.permits_ram()==(mode>=3),"ram "+tag)
			var p:=Vector3(0,0,0.5)
			var before:int=fx.emitted_total
			t.receive_impact("shot",p,Vector3.FORWARD,t.chip_impulse,null,0)
			if mode<2:
				check(t.library.meshes.is_empty() and not t.activated,"intact "+tag)
				check((fx.emitted_total>before)==(mode==1),"effects "+tag)
			elif mode in [2,3]: check(t.chip_count==1,"chip "+tag)
			else: check(not t.activated,"weak "+tag)
			t.receive_impact("shot",p,Vector3.FORWARD,999,null,0)
			if mode==5: check(not t.activated,"heavy shot "+tag)
			if mode==4: check(t.loose.size()>0,"full "+tag)
			t.receive_impact("explosion",p,Vector3.UP,600,null,3)
			if mode==2: check(t.parts.size()>=8,"core "+tag)
			elif mode>=3: check(t.loose.size()>0 and t.parts.is_empty(),"blast "+tag)
			else: check(not t.activated,"protected "+tag)
			t.free()
			await get_tree().process_frame
	src.free()
	print("42 PROFILES failures ",failures)
	get_tree().quit(failures)


