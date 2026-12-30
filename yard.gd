extends Node3D
const Damage=preload("res://addons/Fracture Lab 1.6 - GODOT BETA/damage.gd")
const Driver=preload("res://addons/Fracture Lab 1.6 - GODOT BETA/impact_driver.gd")
const Baker=preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")
const CROWD_PATH:="res://addons/Fracture Lab 1.6 - GODOT BETA/crowd.gd"
const EFFECTS_PATH:="res://addons/Fracture Lab 1.6 - GODOT BETA/effects.gd"
const DEBRIS_PATH:="res://addons/Fracture Lab 1.6 - GODOT BETA/debris.gd"
const WARM_PATH:="res://addons/Fracture Lab 1.6 - GODOT BETA/warm.gd"
const MODELS:=["Beacon","Crate","Seat","Bench"]
const PIECE_MIX:=[38,18,24,30]
const IMPULSES:=[85,65,48,105]
const DEF_OBJECTS:=25
const DEF_PIECES:=38
const DEF_PARTICLES:=24
const MAX_PARTICLES:=200
const DEBRIS_BUDGET:=300
const COLS:=5
const ROW_TOP:=12.0
const ROW_GAP:=6.0
var camera:=Camera3D.new()
var player:=CharacterBody3D.new()
var car:=RigidBody3D.new()
var driver:=Driver.new()
var gun:=Node3D.new()
var wheels: Array=[]
var prefabs: Array=[]
var targets: Array=[]
var yaw:=0.0
var pitch:=-0.08
var driving:=false
var weapon:=0
var timer:=0.0
var fire:=false
var recoil:=0.0
var hud:=Label.new()
var help:=Label.new()
var cross:=Label.new()
var stat:=Label.new()
var testing:=false
var acceleration:=0.0
var messages:=0
var picker:=FileDialog.new()
var objects:=DEF_OBJECTS
var pieces:=DEF_PIECES
var particles:=DEF_PARTICLES
var crowd: Node
var effects: Node
var debris: Node
var warm: Node
var extension: StaticBody3D
var extension_rows:=0
var settings:PanelContainer
var objects_slider:HSlider
var pieces_slider:HSlider
var particles_slider:HSlider
var objects_value:Label
var pieces_value:Label
var particles_value:Label
var panel_status:Label
var baking:=false
var bake_queued:=0
var bake_progress:=0
var bake_started:=0
var bake_ms:=0.0
var bake_count:=0
var bake_error:=""
var frames_ms:Array[float]=[]
var frames_at:Array[float]=[]
var clock:=0.0
var stat_timer:=0.0
var active_count:=0
var loose_count:=0


func cube(parent: Node, pos: Vector3, size: Vector3, color: String, lit:=false):
	var v:=MeshInstance3D.new()
	var m:=BoxMesh.new()
	m.size=size
	v.mesh=m
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=Color(color)
	if lit:
		mat.emission_enabled=true
		mat.emission=Color(color)
		mat.emission_energy_multiplier=3
	v.material_override=mat
	v.position=pos
	parent.add_child(v)
	return v

func collider(parent: Node,pos: Vector3,size: Vector3):
	var c:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=size
	c.shape=box
	c.position=pos
	parent.add_child(c)

func wall(parent: Node, pos: Vector3, size: Vector3):
	cube(parent,pos,size,"707d82")
	collider(parent,pos,size)
	cube(parent,pos+Vector3.UP*2,size+Vector3(.1,.18,.1),"ed8a38")

func boxes(parent: Node, list: Array, color: String):
	if list.is_empty(): return
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.mesh=BoxMesh.new()
	batch.instance_count=list.size()
	for i in list.size():
		var item:Array=list[i]
		batch.set_instance_transform(i,Transform3D(Basis.from_scale(item[1]),item[0]))
	var view:=MultiMeshInstance3D.new()
	view.multimesh=batch
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=Color(color)
	view.material_override=mat
	parent.add_child(view)

func label_at(l: Label,x:int,y:int,size:int):
	l.position=Vector2(x,y)
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_shadow_color",Color.BLACK)
	l.add_theme_constant_override("shadow_offset_x",2)
	l.add_theme_constant_override("shadow_offset_y",2)
	add_child(l)

func add_service(path: String, node_name: String) -> Node:
	if not ResourceLoader.exists(path): return null
	var script=load(path)
	if script==null or not script is GDScript or not script.can_instantiate(): return null
	var n=script.new()
	if not n is Node: return null
	n.name=node_name
	add_child(n)
	return n

func add_services():
	crowd=add_service(CROWD_PATH,"Crowd")
	effects=add_service(EFFECTS_PATH,"Effects")
	debris=add_service(DEBRIS_PATH,"Debris")
	warm=add_service(WARM_PATH,"Warm")
	if debris and "max_bodies" in debris: debris.max_bodies=DEBRIS_BUDGET
	if effects and "particles_per_object" in effects: effects.particles_per_object=particles

func count_of(node: Node, keys: Array) -> int:
	if node==null: return 0
	for k in keys:
		var v=node.get(k)
		if v is int or v is float: return int(v)
		if v is Array or v is Dictionary: return v.size()
	return 0

func _ready():
	testing="--yard-test" in OS.get_cmdline_user_args()
	add_services()
	add_child(camera)
	camera.fov=71
	camera.near=0.035
	var env:=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("acc6d0")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("e7edff")
	env.ambient_light_energy=0.56
	env.fog_enabled=true
	env.fog_density=0.008
	env.fog_light_color=Color("b8ced8")
	camera.environment=env
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-43,-32,0)
	sun.light_energy=.52
	sun.shadow_enabled=true
	add_child(sun)
	var ground:=StaticBody3D.new()
	ground.collision_layer=17
	add_child(ground)
	cube(ground,Vector3(0,-0.2,0),Vector3(64,0.4,102),"485258")
	collider(ground,Vector3(0,-0.2,0),Vector3(64,0.4,102))
	for i in range(-10,11):
		for x in [-15,-5,5,15]:
			cube(self,Vector3(x,0.005,i*4),Vector3(.1,.01,2.4),"e6d6a5")
	for i in range(-4,5):
		cube(self,Vector3(0,0.003,i*10),Vector3(59,.005,.041),"252e34")
	for side in [-1,1]:
		wall(ground,Vector3(31*side,2,0),Vector3(1,4,102))
		if side>0: wall(ground,Vector3(0,2,50),Vector3(64,4,1))
		for i in 12:
			cube(self,Vector3(30*side,2,i*8-44),Vector3(.9,5,1),"394650")
			cube(self,Vector3(side*40,3,i*9-50),Vector3(12,9+i%4*3,8),"72818b")
	for lane in 3:
		var sign:=Label3D.new()
		sign.text=["01   /   IMPACT","02   /   STRIKE","03   /   BLAST"][lane]
		sign.position=Vector3((lane-1)*10,2.3,-19)
		sign.font_size=95
		sign.pixel_size=.007
		add_child(sign)
		cube(self,sign.position-Vector3(0,0,.14),Vector3(8,1.4,.15),"192f38")
	add_child(player)
	collider(player,Vector3.UP*.89,Vector3(.55,1.76,.55))
	player.collision_layer=4
	player.collision_mask=1
	make_car()
	camera.add_child(gun)
	cube(gun,Vector3.ZERO,Vector3(.085,.116,.45),"17262d")
	cube(gun,Vector3(0,.01,-.28),Vector3(.061,.08,.23),"495152")
	cube(gun,Vector3(0,.078,-.07),Vector3(.032,.035,.16),"212526")
	cube(gun,Vector3(0,.074,-.355),Vector3(.012,.049,.016),"f59133",true)
	cube(gun,Vector3(0,-.074,.12),Vector3(.09,.07,.29),"b6652e")
	label_at(hud,30,24,22)
	label_at(stat,30,56,18)
	label_at(help,30,745,18)
	label_at(cross,619,378,28)
	cross.size=Vector2(42,44)
	cross.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	cross.text="+"
	build_panel()
	bake()
	
	picker.access=FileDialog.ACCESS_RESOURCES
	picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	picker.add_filter("*.scn","Fracture Lab scene")
	add_child(picker)
	picker.canceled.connect(capture)
	picker.file_selected.connect(load_target)
	reset()
	if "--endurance" in OS.get_cmdline_user_args(): endurance()
	elif testing: run_tests()
	elif "--yard-shots" in OS.get_cmdline_user_args(): shots()
	elif "--yard-bench" in OS.get_cmdline_user_args(): bench()
	elif "--yard-preview" in OS.get_cmdline_user_args(): preview()
	else: Input.mouse_mode=Input.MOUSE_MODE_CAPTURED

const Profiles=preload("addons/Fracture Lab 1.6 - GODOT BETA/profiles.gd")
var mode_choice:OptionButton
var material_choice:OptionButton
var explanation:Label
var loaded_target:PackedScene
var shuffle:Button
var pattern:OptionButton
var cut_seed:=7253

func change_pattern(_i:int):
	request_pieces(pieces)

func shuffle_cuts():
	cut_seed=randi_range(1,999999)
	pattern.select(1)
	change_pattern(1)


func choose_profile(_i:int):
	var m:=mode_choice.selected-1
	var mat:=material_choice.selected-1
	explanation.text=Profiles.HELP[m] if m>=0 else "Use the damage rules saved on each model."
	pieces_slider.editable=m not in [0,1]
	pattern.disabled=not pieces_slider.editable
	shuffle.disabled=pattern.disabled
	particles_slider.editable=m!=0
	if mat>=0 and m!=0:
		apply_particles(Profiles.PARTICLES[mat])
		particles_slider.set_value_no_signal(particles)
		if m!=1 and (bake_count!=Profiles.PIECES[mat] or baking):
			request_pieces(Profiles.PIECES[mat])
			return
	reset()

func profile_row(parent:Control,caption:String,items:Array)->OptionButton:
	var row:=HBoxContainer.new()
	parent.add_child(row)
	var title:=Label.new()
	title.text=caption
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var option:=Profiles.dropdown(["As baked"]+items,row,0)
	option.item_selected.connect(choose_profile)
	return option

func build_panel():
	settings=PanelContainer.new()
	settings.position=Vector2(790,20)
	settings.custom_minimum_size=Vector2(462,0)
	settings.visible=false
	var style:=StyleBoxFlat.new()
	style.bg_color=Color(.055,.085,.105,.94)
	style.border_color=Color("ed8a38")
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(16)
	settings.add_theme_stylebox_override("panel",style)
	add_child(settings)
	var box:=VBoxContainer.new()
	box.add_theme_constant_override("separation",8)
	settings.add_child(box)
	var title:=Label.new()
	title.text="PERFORMANCE PLAYGROUND          [P] close"
	title.add_theme_font_size_override("font_size",19)
	title.add_theme_color_override("font_color",Color("ffb066"))
	box.add_child(title)
	mode_choice=profile_row(box,"Damage",Profiles.MODES)
	material_choice=profile_row(box,"Material",Profiles.MATERIALS)
	var cuts:=HBoxContainer.new()
	box.add_child(cuts)
	pattern=Profiles.dropdown(["Fast planes","Irregular stone (Voronoi)"],cuts,0)
	pattern.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	pattern.item_selected.connect(change_pattern)
	shuffle=Button.new()
	shuffle.text="New seed"
	shuffle.pressed.connect(shuffle_cuts)
	cuts.add_child(shuffle)
	explanation=Label.new()
	explanation.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	explanation.custom_minimum_size=Vector2(420,38)
	explanation.text="Choose a preset to reset the yard. Sliders fine-tune it."
	explanation.add_theme_color_override("font_color",Color("ffbf86"))
	box.add_child(explanation)
	var row:=add_slider(box,"Objects spawned",DEF_OBJECTS,1000,5,DEF_OBJECTS)
	objects_slider=row[0]
	objects_value=row[1]
	objects_slider.value_changed.connect(func(v): objects_value.text=str(int(v)))
	objects_slider.drag_ended.connect(func(_changed): apply_objects(int(objects_slider.value)))
	row=add_slider(box,"Pieces per object",5,1000,1,DEF_PIECES)
	pieces_slider=row[0]
	pieces_value=row[1]
	pieces_slider.value_changed.connect(func(v): pieces_value.text=str(int(v)))
	pieces_slider.drag_ended.connect(func(_changed): request_pieces(int(pieces_slider.value)))
	row=add_slider(box,"Particles per object",0,MAX_PARTICLES,4,DEF_PARTICLES)
	particles_slider=row[0]
	particles_value=row[1]
	particles_slider.value_changed.connect(func(v): apply_particles(int(v)))
	panel_status=Label.new()
	panel_status.add_theme_font_size_override("font_size",16)
	panel_status.add_theme_color_override("font_color",Color("e7edff"))
	panel_status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	panel_status.custom_minimum_size=Vector2(430,42)
	box.add_child(panel_status)
	var tip:=Label.new()
	tip.text="Drag, then release to apply.  Esc releases the mouse."
	tip.add_theme_font_size_override("font_size",14)
	tip.add_theme_color_override("font_color",Color("93a4ad"))
	box.add_child(tip)

func add_slider(parent: Control, caption: String, lo: int, hi: int, step: int, val: int) -> Array:
	var head:=HBoxContainer.new()
	parent.add_child(head)
	var name_label:=Label.new()
	name_label.text=caption
	name_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size",17)
	head.add_child(name_label)
	var value:=Label.new()
	value.text=str(val)
	value.custom_minimum_size=Vector2(64,0)
	value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_size_override("font_size",17)
	value.add_theme_color_override("font_color",Color("ffb066"))
	head.add_child(value)
	var s:=HSlider.new()
	s.min_value=lo
	s.max_value=hi
	s.step=step
	s.value=val
	s.custom_minimum_size=Vector2(400,30)
	s.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(s)
	return [s,value]

func make_car():
	add_child(car)
	driver.resistance=1.55
	car.mass=1450
	car.linear_damp_mode=RigidBody3D.DAMP_MODE_REPLACE
	car.linear_damp=0.0
	car.collision_layer=8
	car.collision_mask=1
	car.axis_lock_angular_x=true
	car.axis_lock_angular_z=true
	car.continuous_cd=true
	car.physics_material_override=PhysicsMaterial.new()
	car.physics_material_override.friction=0.0
	collider(car,Vector3.ZERO,Vector3(1.94,1.24,4.1))
	car.add_child(driver)
	cube(car,Vector3(0,-.06,0),Vector3(2,.62,4.18),"cc521c")
	cube(car,Vector3(0,.55,.18),Vector3(1.78,.65,2.38),"19333e")
	cube(car,Vector3(0,.92,.16),Vector3(1.89,.13,2.48),"e06824")
	for side in [-1,1]:
		cube(car,Vector3(side*.89,.56,.27),Vector3(.09,.67,.12),"c6541f")
		cube(car,Vector3(side*.7,.02,2.1),Vector3(.46,.13,.06),"ff2820",true)
		cube(car,Vector3(side*.66,.04,-2.1),Vector3(.55,.13,.06),"ffe2a1",true)
		cube(car,Vector3(0,-.27,side*2.08),Vector3(2.08,.18,.16),"222b30")
		for z in [-1.34,1.34]:
			var w:=MeshInstance3D.new()
			var tire:=CylinderMesh.new()
			tire.top_radius=.395
			tire.bottom_radius=.395
			tire.height=.3
			w.mesh=tire
			var mat:=StandardMaterial3D.new()
			mat.albedo_color=Color("161d22")
			w.material_override=mat
			w.rotation.z=PI/2
			w.position=Vector3(side*.956,-.223,z)
			car.add_child(w)
			cube(w,Vector3(0,-side*.155,0),Vector3(.39,.03,.107),"a4b1b2")
			wheels.append(w)
	cube(car,Vector3(0,.08,2.117),Vector3(.48,.16,.02),"f4d9a1")

func bake():
	var start:=Time.get_ticks_usec()
	for i in 4:
		var r:=bake_one(i,PIECE_MIX[i])
		if r.scene==null:
			push_error("Yard bake failed for "+MODELS[i]+": "+r.error)
			prefabs.append(prefabs[0] if not prefabs.is_empty() else null)
		else:
			prefabs.append(r.scene)
	bake_ms=(Time.get_ticks_usec()-start)*.001
	bake_count=-1

func bake_one(i: int, count: int) -> Dictionary:

	var src: Node3D
	var tex: Texture2D
	if i<3:
		var doc:=GLTFDocument.new()
		var state:=GLTFState.new()
		var path:String=["res://models/Beacon.glb","res://models/Crate.glb","res://models/Seat.glb"][i]

		if doc.append_from_file(path,state)!=OK:
			return {"scene":null,"error":"Cannot read "+path}
		src=doc.generate_scene(state)
		if src==null:
			return {"scene":null,"error":"Cannot build "+path}
	else:
		src=Node3D.new()
		cube(src,Vector3.UP*.52,Vector3(2.65,1.04,.46),"b5ac99")
		for x in [-.82,.82]: cube(src,Vector3(x,.52,.24),Vector3(.19,1.03,.024),"de6723")
	var baker:=Baker.new()
	baker.organic=pattern!=null and pattern.selected==1
	baker.variation=cut_seed
	var obj=baker.generate(src,count,true,null,tex,true)
	src.free()
	if obj==null:
		return {"scene":null,"error":baker.error if baker.error!="" else "Bake failed"}
	obj.break_impulse=IMPULSES[i]
	var scene:=PackedScene.new()
	var code:=scene.pack(obj)
	obj.free()
	if code!=OK:
		return {"scene":null,"error":"Cannot pack model"}
	return {"scene":scene,"error":""}

func bake_status() -> String:
	if not baking and mode_choice and mode_choice.selected in [1,2]:
		return "Intact mesh only. No rigid fragments."
	if baking:
		return "Baking…   %d pieces   model %d / 4   %.1f s"%[pieces,bake_progress,(Time.get_ticks_usec()-bake_started)*.000001]
	if bake_error!="":
		return "Bake failed, kept the last good prefabs:  "+bake_error
	if bake_count>0:
		return "Baked %d pieces per object in %.2f s"%[bake_count,bake_ms*.001]
	if bake_count<0:
		return "Defaults baked in %.2f s  —  %d / %d / %d / %d pieces"%[bake_ms*.001,PIECE_MIX[0],PIECE_MIX[1],PIECE_MIX[2],PIECE_MIX[3]]
	return ""

func request_pieces(n: int):
	pieces=clampi(n,5,1000)
	if pieces_slider: pieces_slider.set_value_no_signal(pieces)
	pieces_value.text=str(pieces)
	if baking:
		bake_queued=pieces
		return
	rebake()

func rebake():
	baking=true
	var target:=pieces
	while target>0:
		bake_queued=0
		bake_progress=0
		bake_started=Time.get_ticks_usec()
		var fresh:Array=[]
		var fails:Array=[]
		for i in 4:
			await get_tree().process_frame
			if bake_queued>0: break
			var r:=bake_one(i,target)
			if r.scene!=null:
				fresh.append(r.scene)
			else:
				fresh.append(prefabs[i] if i<prefabs.size() else null)
				fails.append("%s: %s"%[MODELS[i],r.error])
			bake_progress=i+1
		if bake_queued>0:
			target=bake_queued
			continue
		prefabs=fresh
		bake_ms=(Time.get_ticks_usec()-bake_started)*.001
		bake_count=target
		bake_error="; ".join(fails)
		target=0
	reset()
	baking=false

func wait_bake():
	while baking: await get_tree().process_frame

func apply_objects(n: int):
	objects=clampi(n,DEF_OBJECTS,1000)
	if objects_slider: objects_slider.set_value_no_signal(objects)
	if objects_value: objects_value.text=str(objects)
	reset()

func apply_particles(n: int):
	particles=clampi(n,0,MAX_PARTICLES)
	if particles_slider: particles_slider.set_value_no_signal(particles)
	if particles_value: particles_value.text=str(particles)
	if effects and "particles_per_object" in effects: effects.particles_per_object=particles

func build_extension(rows: int):
	if extension and extension_rows==rows: return
	if extension: extension.free()
	extension_rows=rows
	extension=StaticBody3D.new()
	extension.name="Extension"
	extension.collision_layer=17
	add_child(extension)
	var far:=ROW_TOP-(rows-1)*ROW_GAP-38.0
	wall(extension,Vector3(0,2,far),Vector3(64,4,1))
	if far>=-50.0: return
	var end:=far-.5
	var mid:=(end-51.0)*.5
	var length:=-51.0-end
	cube(extension,Vector3(0,-.2,mid),Vector3(64,.4,length),"485258")
	collider(extension,Vector3(0,-.2,mid),Vector3(64,.4,length))
	for side in [-1,1]:
		cube(extension,Vector3(31*side,2,mid),Vector3(1,4,length),"707d82")
		collider(extension,Vector3(31*side,2,mid),Vector3(1,4,length))
		cube(extension,Vector3(31*side,4,(end-51.05)*.5),Vector3(1.1,4.18,-51.05-end),"ed8a38")
	var dashes:Array=[]
	var lines:Array=[]
	var columns:Array=[]
	var towers:Array=[]
	for i in range(-11,int(floor((end+1.2)/4.0)),-1):
		for x in [-15,-5,5,15]: dashes.append([Vector3(x,.005,i*4.0),Vector3(.1,.01,2.4)])
	for i in range(-5,int(floor((end+.5)/10.0)),-1):
		lines.append([Vector3(0,.003,i*10.0),Vector3(59,.005,.041)])
	for i in range(-1,int(floor((end+45.0)/8.0)),-1):
		for side in [-1,1]: columns.append([Vector3(30*side,2,i*8.0-44.0),Vector3(.9,5,1)])
	for i in range(-1,int(floor((end+48.0)/9.0)),-1):
		for side in [-1,1]: towers.append([Vector3(side*40,3,i*9.0-50.0),Vector3(12,9+posmod(i,4)*3,8)])
	boxes(extension,dashes,"e6d6a5")
	boxes(extension,lines,"252e34")
	boxes(extension,columns,"394650")
	boxes(extension,towers,"72818b")

func reset():
	for t in targets: t.free()
	targets.clear()
	var rows:=int(ceil(objects/float(COLS)))
	build_extension(rows)
	for index in objects:
		var row:=int(index/float(COLS))
		var col:=index%COLS
		var i:int=[2,1,0,3,2][(col+row)%5]
		if i>=prefabs.size() or prefabs[i]==null: continue
		var t=(loaded_target if loaded_target and i==0 else prefabs[i]).instantiate()
		var mode:=mode_choice.selected-1
		var mat:=material_choice.selected-1
		if mode>=0 or mat>=0:
			if mode<0: mode=t.reaction if t.reaction>=0 else (3 if t.chipping else 4)
			if t.initial_count==0 and mode>=2: mode=t.reaction
			if mat>=0:
				Profiles.apply_to(t,mode,mat)
			else:
				t.reaction=mode
				t.chipping=mode in [2,3]
				if mode<3: t.allow_secondary=false
			t.effect_limit=-1
		t.rubble_floor_mask=16
		t.release_budget_ms=1.5
		t.click_to_break=false
		var box:AABB=t.library.bounds
		var mid:=box.get_center()
		mid.y=box.position.y
		if i in [1,2]: t.rotation.y=1.57
		t.position=Vector3((col-2)*5,0,ROW_TOP-row*ROW_GAP)-t.basis*mid
		add_child(t)
		targets.append(t)
	player.position=Vector3(0,.04,19)
	player.velocity=Vector3.ZERO
	car.transform=Transform3D(Basis.IDENTITY,Vector3(-10,.65,27))
	PhysicsServer3D.body_set_state(car.get_rid(),PhysicsServer3D.BODY_STATE_TRANSFORM,car.transform)
	car.linear_velocity=Vector3.ZERO
	car.angular_velocity=Vector3.ZERO
	driver.reset_impacts()
	yaw=0
	pitch=-.105
	driving=false
	fire=false
	weapon=0
	gun.visible=true
	cross.visible=true
	player.collision_layer=4
	player.collision_mask=1
	view()

func capture():
	Input.mouse_mode=Input.MOUSE_MODE_CAPTURED

func toggle_panel(open: bool):
	settings.visible=open
	if open:
		fire=false
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	elif not testing and not picker.visible:
		Input.mouse_mode=Input.MOUSE_MODE_CAPTURED

func load_target(path: String):
	var scene=load(path)
	if scene is PackedScene:
		var obj=scene.instantiate()
		if obj.has_method("receive_impact") and obj.library:
			loaded_target=scene
			reset()
		obj.free()
	capture()

func _exit_tree():
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE

func enter():
	driving=not driving
	player.collision_layer=0 if driving else 4
	player.collision_mask=0 if driving else 1
	if not driving:
		player.position=car.position+car.basis.x*2.2
		player.position.y=.12
		yaw=car.rotation.y
	gun.visible=not driving
	cross.visible=not driving
	fire=false
	view()

func _input(e):
	if testing or picker.visible: return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_P:
			toggle_panel(not settings.visible)
			return
		if settings.visible:
			if e.keycode==KEY_ESCAPE:
				fire=false
				Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
			return
		match e.keycode:
			KEY_O:
				fire=false
				Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
				picker.popup_centered_ratio(0.75)
			KEY_ESCAPE:
				fire=false
				Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
			KEY_TAB: get_tree().change_scene_to_file("res://lab.tscn")
			KEY_R: reset()
			KEY_E: enter()
			KEY_1: weapon=0
			KEY_2: weapon=1
			KEY_3: weapon=2
			KEY_4: weapon=3
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED:
			if e.pressed:
				if settings.visible:
					if not settings.get_global_rect().has_point(e.position): toggle_panel(false)
				else:
					Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
			return
		fire=e.pressed
	if e is InputEventMouseMotion and not driving and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED and not settings.visible:
		yaw-=e.relative.x*.002
		pitch=clampf(pitch-e.relative.y*.002,-1.45,1.42)

func view():
	if driving:
		camera.position=car.position+car.basis.z*7+Vector3.UP*3.35
		camera.look_at(car.position-car.basis.z*5)
	else:
		camera.position=player.position+Vector3.UP*1.6
		camera.rotation=Vector3(pitch,yaw,0)
		gun.position=Vector3(.19,-.17,-.41+recoil)
		gun.rotation=Vector3(recoil,.29,0)

var frames15:Array[float]=[]
var stamp15:=0
func _process(delta):
	if stamp15>0:
		var tick:=Time.get_ticks_usec()
		frames15.append((tick-stamp15)*.001)
		stamp15=tick
	clock+=delta
	frames_ms.append(delta*1000.0)
	frames_at.append(clock)
	while frames_at.size()>1 and clock-frames_at[0]>1.0:
		frames_at.pop_front()
		frames_ms.pop_front()
	stat_timer-=delta
	if stat_timer<=0:
		stat_timer=.1
		update_counters()

func update_counters():
	var total:=0.0
	var worst:=0.0
	for v in frames_ms:
		total+=v
		if v>worst: worst=v
	var avg:=total/maxf(1.0,float(frames_ms.size()))
	var phys:=Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0
	var draws:=int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var tracked:=count_of(debris,["tracked","tracked_count","count","bodies"])
	var despawned:=count_of(debris,["despawned","despawned_count","removed"])
	stat.text="%d FPS   frame %.1f ms avg / %.1f ms worst   physics %.1f ms   %d draw calls\n%d / %d intact / activated   %d loose bodies   debris %d tracked / %d despawned"%[Engine.get_frames_per_second(),avg,worst,phys,draws,targets.size()-active_count,active_count,loose_count,tracked,despawned]
	panel_status.text=bake_status()
	if pattern.selected==1 and not pattern.disabled and not baking: panel_status.text+="   Seed %d"%cut_seed

func _physics_process(dt):
	timer-=dt
	recoil=move_toward(recoil,0,dt*.65)
	var forward:=float(Input.is_key_pressed(KEY_W))-float(Input.is_key_pressed(KEY_S))
	var right:=float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A))
	if testing: forward=acceleration
	if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED and not testing:
		forward=0
		right=0
		fire=false
	if driving:
		var speed:float=-car.linear_velocity.dot(car.basis.z)
		var goal:=forward*(27 if forward>0 else 12)
		var braking:=Input.is_key_pressed(KEY_SPACE) or driver.restart_delay>0
		var rate:=10.0 if braking else (1.7 if forward==0 else 6.0)
		if driver.loss>0 and forward*speed>0: rate=0.0
		speed=move_toward(speed,0 if braking else goal,dt*rate)
		car.angular_velocity=Vector3.UP*(-right*1.65*clampf(speed/5,-1,1))
		car.linear_velocity=-car.basis.z*speed+Vector3.UP*car.linear_velocity.y
		for wheel in wheels: wheel.rotate_x(-speed*dt/.395)
	else:
		var motion:=Vector3(right,0,-forward).normalized().rotated(Vector3.UP,yaw)*6
		player.velocity=motion+Vector3.DOWN*3
		player.move_and_slide()
	view()
	if fire and not driving and timer<=0:
		shoot()
		if weapon!=0: fire=false
	var active:=0
	var loose:=0
	for t in targets:
		if t.activated: active+=1
		loose+=t.loose.size()
	active_count=active
	loose_count=loose
	var item:String=["RIFLE","SHOTGUN","IMPACT GRENADE","PISTOL"][weapon]
	if driving: item="CAR    %d km/h    %d impacts"%[car.linear_velocity.length()*3.6,driver.hits]
	hud.text="FRACTURE LAB    /    1.6       "+item+"      •      %d / %d hit      %d loose      %d FPS%s"%[active,targets.size(),loose,Engine.get_frames_per_second(),"      •      Baking…" if baking else ""]
	help.text="WASD drive     Space brake     E exit     R reset     P panel     Tab lab" if driving else "WASD move    Click fire    1 Rifle    2 Shotgun    3 Grenade    4 Pistol    E Drive    R Reset    O Load    P Panel    Tab Lab    Esc Cursor"

func shoot():
	timer=[.115,.58,.7,.25][weapon]
	recoil=.065
	var origin:=camera.position
	var dir:Vector3=-camera.basis.z
	var skip:Array[RID]=[player.get_rid()]
	var world:=get_world_3d()
	if weapon==2:
		var hit=world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(origin,origin+dir*90,1|2|8,skip))
		if hit:
			var at:Vector3=hit.position+hit.normal*.16
			boom(at)
		return
	for i in (8 if weapon==1 else 1):
		var travel:=dir
		if i>0: travel=(dir+camera.basis.x*randf_range(-.046,.046)+camera.basis.y*randf_range(-.046,.046)).normalized()
		var hit:=Damage.shoot(world,origin,travel,[110,54,0,28][weapon],120,skip)
		var end:Vector3=hit.get("position",origin+travel*60)
		var start:=gun.global_position-camera.basis.z*.3
		var beam=cube(self,(start+end)*.5,Vector3(.009,.009,start.distance_to(end)),"ffbd5b",true)
		beam.look_at(end)
		get_tree().create_timer(.048).timeout.connect(beam.queue_free)

func boom(at: Vector3):
	messages=Damage.explode(get_world_3d(),at,7,490,[],1|2|8)
	var light:=OmniLight3D.new()
	light.position=at
	light.omni_range=10
	light.light_color=Color("ff993a")
	light.light_energy=16
	add_child(light)
	var pulse:=create_tween()
	pulse.tween_property(light,"light_energy",0,.42)
	pulse.tween_callback(light.queue_free)
	for i in 48:
		var pos:=Vector3(randf_range(-1,1),randf_range(-.1,1),randf_range(-1,1)).normalized()
		var ember=cube(self,at,Vector3.ONE*randf_range(.04,.23),"ff832a",true)
		var tween:=create_tween().set_parallel()
		tween.tween_property(ember,"position",at+pos*randf_range(1,4),.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(ember,"scale",Vector3.ZERO,.45)
		tween.chain().tween_callback(ember.queue_free)

func aim_at(t: Node3D, back: float, height:=.45):
	player.position=Vector3(t.position.x,.04,t.position.z+back)
	var eye:=player.position+Vector3.UP*1.6
	var dir:=(t.position+Vector3.UP*height-eye).normalized()
	yaw=atan2(-dir.x,-dir.z)
	pitch=asin(dir.y)
	view()

# A hit can wait for the next physics tick when the frame has already spent its release budget.
func settle(model, frames:=240):
	for i in frames:
		if model.releasing()==0: return
		await get_tree().physics_frame

func run_tests():
	for i in 6: await get_tree().physics_frame
	shoot()
	print("rifle ",targets[2].loose.size())
	var ok:bool=targets[2].activated
	weapon=1
	shoot()
	print("shotgun fired")
	reset()
	for i in 5: await get_tree().physics_frame
	weapon=3
	shoot()
	print("pistol chips ",targets[2].chip_count)
	ok=ok and targets[2].chip_count>0
	reset()
	for i in 5: await get_tree().physics_frame
	weapon=2
	shoot()
	print("blast ",messages)
	ok=ok and messages>=2
	# Playground settings through the sliders: drag to the value, release, apply.
	objects_slider.value=200
	objects_slider.drag_ended.emit(true)
	print("objects ",targets.size()," last ",targets[199].position)
	ok=ok and targets.size()==200 and targets[24].position.z>-18.0 and targets[199].position.z<-200.0
	pieces_slider.value=60
	pieces_slider.drag_ended.emit(true)
	ok=ok and baking
	await wait_bake()
	print("bake 60  ",snappedf(bake_ms,0.1)," ms  error '",bake_error,"'  pieces ",targets[0].initial_count," ",targets[1].initial_count," ",targets[2].initial_count," ",targets[3].initial_count)
	ok=ok and bake_error=="" and pieces==60
	for t in [targets[2],targets[1],targets[0],targets[3]]: ok=ok and t.initial_count==60
	ok=ok and targets[2].break_impulse==85.0 and targets[1].break_impulse==65.0 and targets[0].break_impulse==48.0 and targets[3].break_impulse==105.0
	weapon=0
	aim_at(targets[152],3.0)
	shoot()
	await settle(targets[152])
	print("far rifle ",targets[152].activated," loose ",targets[152].loose.size())
	ok=ok and targets[152].activated and targets[152].loose.size()>0
	reset()
	for i in 2: await get_tree().physics_frame
	weapon=2
	aim_at(targets[167],3.0)
	shoot()
	# A blast over many intact objects is applied over several frames when one frame has no budget left.
	await settle(targets[167])
	print("far blast ",messages," hit ",targets[167].activated)
	ok=ok and messages>=2 and targets[167].activated
	reset()
	for i in 2: await get_tree().physics_frame
	enter()
	acceleration=1
	for i in 155: await get_tree().physics_frame
	print("ram 200 ",driver.hits," car ",car.position," bench ",targets[0].loose.size()," next ",targets[5].loose.size())
	ok=ok and driver.hits>0 and targets[0].activated
	particles_slider.value=200
	ok=ok and particles==200 and (effects==null or effects.particles_per_object==200)
	particles_slider.value=0
	ok=ok and particles==0 and (effects==null or effects.particles_per_object==0)
	particles_slider.value=DEF_PARTICLES
	ok=ok and particles==DEF_PARTICLES and (effects==null or effects.particles_per_object==DEF_PARTICLES)
	# Restore the defaults through the same sliders.
	objects_slider.value=DEF_OBJECTS
	objects_slider.drag_ended.emit(true)
	pieces_slider.value=DEF_PIECES
	pieces_slider.drag_ended.emit(true)
	await wait_bake()
	ok=ok and targets.size()==DEF_OBJECTS and targets[0].initial_count==DEF_PIECES and bake_error==""
	print("restored ",targets.size()," objects ",targets[0].initial_count," pieces ",particles," particles")
	print("frames ",Engine.get_process_frames()," targets ",targets.size())
	print("yard pass ",ok)
	get_tree().quit(0 if ok else 1)

func shots():
	for i in 3: await get_tree().process_frame
	toggle_panel(true)
	while clock<2.5: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://yard_25.png"))
	print("shot 25  targets ",targets.size()," draws ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," fps ",Engine.get_frames_per_second())
	var start:=Time.get_ticks_usec()
	apply_objects(1000)
	print("spawn 1000  ",snappedf((Time.get_ticks_usec()-start)*.001,0.1)," ms  targets ",targets.size())
	var mark:=clock
	while clock-mark<1.6: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://yard_1000.png"))
	print("shot 1000  targets ",targets.size()," draws ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," fps ",Engine.get_frames_per_second())
	enter()
	mark=clock
	while clock-mark<.8: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://yard_lane.png"))
	get_tree().quit()

func bench():
	for i in 3: await get_tree().process_frame
	for n in [250,1000]:
		var start:=Time.get_ticks_usec()
		request_pieces(n)
		await wait_bake()
		print("bench ",n," pieces  bake ",snappedf(bake_ms,0.1)," ms  wall ",snappedf((Time.get_ticks_usec()-start)*.001,0.1)," ms  error '",bake_error,"'  live ",targets[0].initial_count)
	var spawn:=Time.get_ticks_usec()
	apply_objects(1000)
	print("bench spawn 1000  ",snappedf((Time.get_ticks_usec()-spawn)*.001,0.1)," ms  targets ",targets.size())
	for i in 3: await get_tree().physics_frame
	weapon=0
	aim_at(targets[152],3.0)
	shoot()
	for i in 3: await get_tree().physics_frame
	print("bench 1000 rifle  hit ",targets[152].activated," loose ",targets[152].loose.size())
	reset()
	for i in 3: await get_tree().physics_frame
	weapon=2
	aim_at(targets[157],3.0)
	shoot()
	for i in 3: await get_tree().physics_frame
	print("bench 1000 blast  objects ",messages," hit ",targets[157].activated)
	reset()
	for i in 3: await get_tree().physics_frame
	var ram:=Time.get_ticks_usec()
	testing=true
	enter()
	acceleration=1
	for i in 170: await get_tree().physics_frame
	var act:=0
	var loose:=0
	for t in targets:
		if t.activated: act+=1
		loose+=t.loose.size()
	print("bench 1000 ram  hits ",driver.hits," activated ",act," loose ",loose," car ",car.position," wall ",snappedf((Time.get_ticks_usec()-ram)*.001,0.1)," ms")
	get_tree().quit()

func preview():
	for i in 10: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://yard_look.png"))
	enter()
	for i in 10: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://yard_drive.png"))
	get_tree().quit()


func endurance():
	# Isolate the sustained-throughput benchmark from the normal stopping rule.
	driver.cumulative_impacts=false
	testing=true
	await get_tree().process_frame
	var custom:bool="--midgame" in OS.get_cmdline_user_args()
	apply_objects(150 if custom else 500)
	if custom:
		var balanced:bool="--balanced" in OS.get_cmdline_user_args()
		apply_particles(24 if balanced else 52)
		request_pieces(60 if balanced else 156)
		await wait_bake()
		print("SETTINGS ",targets.size()," ",targets[0].initial_count," ",particles)
	warm.warm_all()
	for i in 30: await get_tree().physics_frame
	enter()
	acceleration=1
	var prev:=0.0
	var worst:=0.0
	var peak:=0
	var low:=999.0
	var last_hits:=0
	var drops:=0
	var samples:Array[float]=[]
	var last:=Time.get_ticks_usec()
	stamp15=last
	for i in 3600:
		await get_tree().physics_frame
		var now:=Time.get_ticks_usec()
		samples.append((now-last)*.001)
		last=now
		var speed:float=-car.linear_velocity.z
		if i%200==0: print("pos ",car.position)
		if driver.hits!=last_hits:
			if speed<prev: drops+=1
			if driver.hits<=6 or driver.hits%20==0: print("hit ",driver.hits," speed ",speed," z ",car.position.z)
			last_hits=driver.hits
		if driver.hits>0: low=minf(low,speed)
		peak=maxi(peak,debris.tracked)
		worst=maxf(worst,prev-speed)
		prev=speed
		if car.position.z < (-167 if custom else -586): break
	print("Slowing hits ",drops)
	acceleration=0
	samples.sort()
	stamp15=0
	frames15.sort()
	if frames15.size()>0: print("RENDER n/median/p95/p99/max/over20 ",[frames15.size(),frames15[frames15.size()/2],frames15[int(frames15.size()*.95)],frames15[int(frames15.size()*.99)],frames15.back(),frames15.filter(func(t): return t>20).size()])
	print("DRIVE hits ",driver.hits," z ",car.position.z," peak ",peak," min speed ",low," max loss/tick ",worst," p95/max ",samples[int(samples.size()*.95)]," ",samples.back())
	for i in 300: await get_tree().physics_frame
	var fixed:=0
	var count:=0
	for t in targets:
		fixed+=t.stationary_count
		if t.activated: count+=t.initial_count
	print("PARKED ",fixed," active ",debris.tracked," expected ",count," first ",targets[0].stationary_count)
	var ok:bool=driver.hits==(30 if custom else 100) and drops==driver.hits and worst<2 and fixed+debris.tracked==count and targets[0].stationary_count>0
	reset()
	await get_tree().physics_frame
	print("RESET ",debris.tracked," pass ",ok)
	ok=ok and debris.tracked==0
	targets[0].invulnerable=true
	enter()
	acceleration=1
	for i in 200: await get_tree().physics_frame
	ok=ok and car.position.z>12 and driver.hits==0 and not targets[0].activated
	print("BLOCKED z ",car.position.z," pass ",ok)
	get_tree().quit(0 if ok else 1)










