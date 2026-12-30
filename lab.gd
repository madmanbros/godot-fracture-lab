extends Node3D
const Structure = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/structure.gd")

const Baker = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")

var custom: Node3D

var immune := CheckBox.new()
var immunity := [false,false,false,false]
var chip_button := CheckBox.new()
var chip_modes := [false,false,false,false]
var strengths := [80,80,80,80]
var threshold := SpinBox.new()
var feedback := Label.new()
var file_browser := FileDialog.new()
var custom_name := ""

const Ball = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/projectile.gd")
var shelter: Structure
var camera := Camera3D.new()
var yaw := 0.51
var elevation := 0.34
var distance := 7.1
var mode := 0
var status: Label
var assets := ["Beacon","Crate","Seat"]
var titles := ["Beacon","Crate","Bench"]
var current := 0
var focus := Vector3.ZERO
var scale_factor := 1.0
var selectors := []
var heading: Label
var balls := []
var tools := []

var failures := 0
var counts := [30,25,38,25]
var density := HSlider.new()
var readout := Label.new()
var extra := CheckBox.new()
var splits := Label.new()

func setup_density():
	var panel := PanelContainer.new()
	panel.position = Vector2(42,128)
	panel.custom_minimum_size = Vector2(254,0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("1c3038")
	style.set_corner_radius_all(10)
	style.set_content_margin_all(17)
	panel.add_theme_stylebox_override("panel",style)
	add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",9)
	panel.add_child(stack)
	var row := HBoxContainer.new()
	stack.add_child(row)
	var title := Label.new()
	title.text = "Initial fragments"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	readout.add_theme_color_override("font_color",Color("ffb178"))
	readout.add_theme_font_size_override("font_size",22)
	for sign_value in [-1,1]:
		var step_button := Button.new()
		step_button.focus_mode = Control.FOCUS_NONE
		step_button.text = "−" if sign_value<0 else "+"
		step_button.pressed.connect(func(): apply_count(counts[current]+sign_value))
		row.add_child(step_button)
		if sign_value<0:
			readout.custom_minimum_size.x = 56
			readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			row.add_child(readout)
	density.min_value = 5
	density.max_value = 1000
	density.step = 1
	density.focus_mode = Control.FOCUS_NONE
	density.scrollable = false
	density.custom_minimum_size.y = 25
	density.value_changed.connect(func(v): readout.text = str(int(v)))
	density.drag_ended.connect(func(_changed): apply_count(int(density.value)))
	stack.add_child(density)
	var presets := HBoxContainer.new()
	stack.add_child(presets)
	for n in [5,50,250,500,1000]:
		var button := Button.new()
		button.text = str(n)
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(apply_count.bind(n))
		presets.add_child(button)
	extra.text = "Secondary fracture"
	extra.button_pressed = true
	extra.focus_mode = Control.FOCUS_NONE
	extra.toggled.connect(func(on): shelter.secondary = on)
	stack.add_child(extra)
	splits.add_theme_color_override("font_color",Color("b8ced2"))
	splits.add_theme_font_size_override("font_size",14)
	stack.add_child(splits)
	var row2 := HBoxContainer.new()
	stack.add_child(row2)
	var title2 := Label.new()
	title2.text = "Full break"
	title2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(title2)
	threshold.min_value=40
	threshold.max_value=300
	threshold.value=80
	threshold.step=5
	threshold.value_changed.connect(func(value):
		strengths[current]=int(value)
		shelter.break_impulse = value)
	row2.add_child(threshold)
	chip_button.text = "Chipping"
	chip_button.toggled.connect(func(on):
		chip_modes[current] = on
		shelter.chipping = on)
	stack.add_child(chip_button)
	immune.text="Invulnerable"
	immune.toggled.connect(func(on):
		immunity[current]=on
		shelter.invulnerable=on
		feedback.text="Damage blocked" if on else "Damage enabled")
	stack.add_child(immune)
	var small := HBoxContainer.new()
	stack.add_child(small)
	for i in [5,6]:
		var b := Button.new()
		b.text = "4  Knife  12" if i==5 else "5  Gun  35"
		b.toggle_mode=true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode=Control.FOCUS_NONE
		b.pressed.connect(action.bind(i))
		small.add_child(b)
		b.name="Tool"+str(i)
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.custom_minimum_size = Vector2(214,48)
	feedback.add_theme_font_size_override("font_size",14)
	feedback.add_theme_color_override("font_color",Color("ffbf8f"))
	stack.add_child(feedback)

func apply_count(n: int):
	n = clampi(n,5,1000)
	var keep := shelter.inspect
	var previous := Vector3(yaw,elevation,distance)
	var before: int = counts[current]
	counts[current] = n
	if not reset():
		counts[current]=before
		density.value=before
		return
	yaw = previous.x
	elevation = previous.y
	distance = previous.z
	orbit()
	if keep: action(3)

func _ready():

	add_child(camera)
	camera.fov = 36
	orbit()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("c6cbc8")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fffaf3")
	env.ambient_light_energy = 0.49
	camera.environment = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48,35,0)
	sun.shadow_enabled = true
	sun.light_energy = 0.79
	add_child(sun)
	var floor_body := StaticBody3D.new()
	add_child(floor_body)
	var col := CollisionShape3D.new()
	col.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(col)
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(150,150)
	plane.mesh = mesh
	var shader := Shader.new()
	shader.code = """shader_type spatial;
	varying vec2 uv_grid;
	void vertex(){uv_grid=VERTEX.xz*2.0;}
	void fragment(){
	 vec2 line=abs(fract(uv_grid-0.5)-0.5)/max(fwidth(uv_grid),vec2(0.0001));
	 float ink=(1.0-min(min(line.x,line.y),1.0))*(1.0-smoothstep(4.,18.,length(uv_grid)));
	 ALBEDO=vec3(.55,.565,.56)-ink*.1;
	}"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	plane.material_override = mat
	add_child(plane)
	interface_ui()
	reset()
	if "--test" in OS.get_cmdline_user_args(): run_tests()
	if "--preview" in OS.get_cmdline_user_args(): preview()

func orbit():

	camera.position = focus+distance*Vector3(sin(yaw)*cos(elevation),sin(elevation),cos(yaw)*cos(elevation))
	camera.look_at(focus)

func read_glb(path: String):
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path,state)!=OK:
		feedback.text="Cannot load GLB."
		return
	var model := doc.generate_scene(state) as Node3D
	if not model: return
	var old := custom
	var prior := current
	custom=model
	current=3
	custom_name=path.get_file().get_basename().left(20)
	if not reset():
		current=prior
		custom=old
		model.free()
		return
	if old: old.free()

func _exit_tree():
	if is_instance_valid(custom): custom.free()

func reset() -> bool:
	var next: Structure
	var src := custom
	if current!=3:
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file("res://models/"+assets[current]+".glb",state)!=OK: return false
		src=doc.generate_scene(state)
	var baker := Baker.new()
	next=baker.generate(src,counts[current],true,null,null,true)
	if current!=3: src.free()
	if not next:
		feedback.text=baker.error
		return false
	
	if shelter: shelter.free()
	for b in balls:
		if is_instance_valid(b): b.free()
	balls.clear()
	shelter = next
	add_child(shelter)
	
	if "--test" in OS.get_cmdline_user_args(): shelter.activate()
	shelter.invulnerable = immunity[current]
	immune.set_pressed_no_signal(shelter.invulnerable)
	shelter.chipping = chip_modes[current]
	chip_button.set_pressed_no_signal(shelter.chipping)
	threshold.set_value_no_signal(strengths[current])
	shelter.break_impulse = strengths[current]
	feedback.text="Strike 100   ·   Blast 320\nChips start at 8 when enabled."
	shelter.secondary = extra.button_pressed
	density.value = counts[current]
	readout.text = str(counts[current])
	focus = shelter.bounds.get_center()
	scale_factor = [1.11,0.5,1.22][current] if current!=3 else maxf(0.06,shelter.bounds.size.length()*0.49)
	focus.y -= 0.06*scale_factor
	distance = 4.1*scale_factor
	yaw = [1.10,1.16,-1.05,0.5][current]
	elevation = 0.24
	heading.text = titles[current] if current!=3 else custom_name
	for i in 3: selectors[i].button_pressed = current==i
	tools[3].button_pressed = false
	orbit()
	return true

func choose(i: int):
	current = i
	reset()

func caption(s: String, x: int, y: int, size: int):
	var l := Label.new()
	l.text = s
	l.position = Vector2(x,y)
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",Color("17282f"))
	add_child(l)
	return l

func interface_ui():
	setup_density()
	var field := Button.new()
	field.text = "1000 objects   →"
	field.position = Vector2(42,571)
	field.size = Vector2(266,44)
	field.focus_mode = Control.FOCUS_NONE
	field.pressed.connect(func(): get_tree().change_scene_to_file("res://field.tscn"))
	add_child(field)
	var play:=Button.new()
	play.text="Destruction playground"
	play.position=Vector2(42,622)
	play.size=Vector2(266,44)
	play.pressed.connect(func(): get_tree().change_scene_to_file("res://yard.tscn"))
	add_child(play)
	caption("F R A C T U R E   L A B     /     G O D O T   1 . 6",42,30,14)
	heading = caption("",40,50,40)
	for i in 3:
		var b := Button.new()
		b.text = titles[i]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.position = Vector2(452+i*127,32)
		b.size = Vector2(120,42)
		b.pressed.connect(choose.bind(i))
		selectors.append(b)
		add_child(b)
	var open_button := Button.new()
	open_button.text = "Open GLB…"
	open_button.focus_mode = Control.FOCUS_NONE
	open_button.position = Vector2(835,32)
	open_button.size = Vector2(130,42)
	open_button.pressed.connect(func(): file_browser.popup_centered_ratio(0.8))
	add_child(open_button)
	file_browser.access=FileDialog.ACCESS_FILESYSTEM
	file_browser.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	file_browser.add_filter("*.glb","Static GLB")
	file_browser.file_selected.connect(read_glb)
	add_child(file_browser)
	status = caption("",969,38,16)
	status.size.x = 286
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var bar := HBoxContainer.new()
	bar.position = Vector2(270,691)
	bar.add_theme_constant_override("separation",7)
	add_child(bar)
	var labels := ["1   Strike","2   Launch","3   Blast","V   Parts","R   Reset"]
	for i in labels.size():
		var b := Button.new()
		b.text = labels[i]
		b.custom_minimum_size = Vector2(142,48)
		b.focus_mode = Control.FOCUS_NONE
		b.toggle_mode = i<4
		for state in ["normal","hover","pressed","hover_pressed"]:
			var skin := StyleBoxFlat.new()
			skin.set_corner_radius_all(7)
			skin.bg_color = Color("b8491b") if "pressed" in state else (Color("34505a") if state=="hover" else Color("1c3038"))
			b.add_theme_stylebox_override(state,skin)
		b.pressed.connect(action.bind(i))
		bar.add_child(b)
		tools.append(b)
	tools[0].button_pressed = true
	var hint: Label = caption("Tab to switch    •    C to collapse    •    Left click to hit    •    Right drag to orbit    •    Scroll to zoom",0,751,16)
	hint.size.x = 1280
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _process(_dt):
	if shelter:
		splits.text = "Secondary splits    %d" % shelter.split_count
		status.text = ("%d attached   ·   %d loose" % [shelter.parts.size(),shelter.loose.size()]) if shelter.activated else "Intact   ·   0 fragment bodies"

func action(i: int):
	if i==4: reset()
	elif i==3:
		shelter.toggle()
		tools[3].button_pressed = shelter.inspect
	else:
		mode = i
		if i in [5,6] and not shelter.chipping: feedback.text="Enable Chipping for the knife and gun."
		for j in 3: tools[j].button_pressed = j==i
		for j in [5,6]: find_child("Tool"+str(j),true,false).button_pressed=j==i

func _unhandled_input(e):
	if file_browser.visible: return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_TAB: choose((current+1)%3)
		if e.keycode==KEY_C: shelter.blast(focus,true)
		var keys := [KEY_1,KEY_2,KEY_3,KEY_V,KEY_R,KEY_4,KEY_5]
		if e.keycode in keys: action(keys.find(e.keycode))
	if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		yaw -= e.relative.x*0.006
		elevation = clampf(elevation+e.relative.y*0.006,-0.06,1.4)
		orbit()
	if e is InputEventMouseButton and e.pressed:
		if e.button_index==MOUSE_BUTTON_LEFT: aim(e.position)
		elif e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			distance = clampf(distance+(0.4 if e.button_index==MOUSE_BUTTON_WHEEL_DOWN else -0.4),1.65*scale_factor,9.0*scale_factor)
			orbit()

func aim(pixel: Vector2):
	var dir := camera.project_ray_normal(pixel)
	var origin := camera.global_position
	if mode==1:
		if shelter.invulnerable:
			feedback.text="Damage blocked"
			return
		launch(origin+dir*0.5,dir)
		return
	var q := PhysicsRayQueryParameters3D.create(origin,origin+dir*maxf(50,distance*3),1 if mode in [5,6] else 3)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty(): return
	if mode==2:
		shelter.blast(hit.position)
		feedback.text="Damage blocked" if shelter.invulnerable else "Blast   ·   320"
	elif hit.collider.has_meta("part"):
		var power := 12 if mode==5 else (35 if mode==6 else 100)
		var before := shelter.chip_count
		shelter.strike(hit.collider.get_meta("part"),hit.position,dir,power)
		if shelter.invulnerable: feedback.text="Damage blocked"
		elif before!=shelter.chip_count: feedback.text="Chips removed   ·   %d" % shelter.chip_count
		elif power<shelter.break_impulse: feedback.text="Enable Chipping first." if not shelter.chipping else "At the chip limit. Try Strike."
		else: feedback.text="Full strike   ·   %d" % power

func launch(pos: Vector3, dir: Vector3):
	var b := Ball.new()
	b.target = shelter
	b.mass = 6
	b.continuous_cd = true
	b.contact_monitor = true
	b.max_contacts_reported = 8
	b.collision_layer = 8
	b.collision_mask = 3
	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.061*scale_factor
	col.shape = shape
	b.add_child(col)
	var view := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.061*scale_factor
	mesh.height = 2*mesh.radius
	view.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("f36627")
	view.material_override = mat
	b.add_child(view)
	b.position = pos
	b.linear_velocity = dir*32+Vector3.UP*(4.9*pos.distance_to(focus)/32.0)
	add_child(b)
	balls.append(b)
	if balls.size()>12: balls.pop_front().queue_free()

func check(ok: bool, label: String):
	print(label," ",ok)
	if not ok: failures+=1

func test_slider():
	await get_tree().process_frame
	await get_tree().process_frame
	var pt := density.get_global_rect().get_center()
	for down in [true,false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = pt
		get_viewport().push_input(ev,true)
		await get_tree().process_frame
	check(counts[0] in [502,503] and shelter.parts.size()==counts[0],"slider input")
	apply_count(30)

# Every terminal fragment must occur exactly once, including after release.
func exact_cover(selected: Array) -> bool:
	var seen := {}
	var remaining := selected.duplicate()
	var leaves := 0
	while not remaining.is_empty():
		var id := int(remaining.pop_back())
		if seen.has(id): return false
		seen[id] = true
		var first := int(shelter.nodes[id][1])
		if first<0: leaves += 1
		else: remaining.append_array([first,first+1])
	for entry in shelter.nodes:
		if int(entry[1])<0: leaves -= 1
	return leaves==0

func visible_cover() -> bool:
	var ids := []
	for group in shelter.batch_views:
		for i in range(group*32,mini(group*32+32,shelter.initial_count)): ids.append(i)
	for body in shelter.get_children():
		if body.visible and body.has_meta("part") and body.get_meta("part")!="@intact": ids.append(body.get_meta("part"))
	# A piece that is detached but still waiting for its rigid body is drawn by a view of its own.
	return ids.size()==shelter.parts.size()+shelter.loose.size()+shelter.waiting_bodies() and exact_cover(ids)

func drained():
	for j in 600:
		if shelter.releasing()==0: return
		await get_tree().physics_frame

func run_tests():
	await test_slider()
	for i in 3:
		choose(i)
		check(visible_cover(),titles[i]+" unique coverage")
		var k0: String = shelter.parts.keys()[0]
		var point0: Vector3 = shelter.parts[k0].box.get_center()
		immune.button_pressed=true
		shelter.strike(k0,point0,Vector3.UP,5000)
		shelter.blast(focus)
		shelter.blast(focus,true)
		check(shelter.loose.is_empty() and visible_cover(),"invulnerable")
		immune.button_pressed=false
		shelter.strike(k0,point0,Vector3.UP,12)
		check(shelter.loose.is_empty(),"default strength")
		shelter.chipping=true
		shelter.strike(k0,point0,Vector3.UP,12)
		check(shelter.chip_count==1 and visible_cover(),"chip and retain")
		# Pieces that wait for their rigid body stay drawn: a tiny budget sends nearly all of them to the queue.
		var budget: float=shelter.release_budget_ms
		shelter.release_budget_ms=0.001
		shelter.blast(focus,true)
		check(shelter.waiting_bodies()>0 and visible_cover(),titles[i]+" waiting pieces drawn")
		shelter.release_budget_ms=budget
		await drained()
		check(shelter.parts.is_empty() and visible_cover(),titles[i]+" cover after the queue")
		reset()
		var total := shelter.parts.size()
		check(total>10 and shelter.connected().size()==total,titles[i]+" supports")
		var id: String = shelter.parts.keys()[0]
		var at: Vector3 = shelter.parts[id].box.get_center()
		launch(camera.position,(focus-camera.position).normalized())
		for j in 35: await get_tree().physics_frame
		check(shelter.loose.size()>0,titles[i]+" projectile")
		reset()
		launch(camera.position,(at-camera.position).normalized())
		for j in 35: await get_tree().physics_frame
		shelter.toggle()
		check(shelter.inspect,"part view")
		shelter.toggle()
		check(shelter.loose.size()>0,"aimed projectile")
		reset()
		shelter.strike(id,at,Vector3.FORWARD,100)
		check(shelter.loose.size()>=1 and shelter.parts.size()>0 and visible_cover(),"strike")
		reset()
		shelter.blast(focus)
		# A blast on a frame that already spent its release budget queues its pieces for the next physics tick.
		await drained()
		check(shelter.loose.size()>0,"local blast")
		shelter.blast(focus,true)
		await drained()
		for j in 90: await get_tree().physics_frame
		check(shelter.loose.size()==total and shelter.parts.is_empty(),"collapse")
		for b in shelter.loose:
			if not b.position.is_finite() or b.position.y < -1: check(false,"invalid position")
		reset()
		check(shelter.parts.size()==total and shelter.loose.is_empty(),"restore")
		for n in [5,47,250,1000]:
			apply_count(n)
			check(shelter.parts.size()==n and shelter.connected().size()==n,"density %d" % n)
			var key: String = ""
			for k in shelter.parts:
				if shelter.nodes[int(k)][1]>=0:
					key = k
					break
			var pos: Vector3 = shelter.parts[key].box.get_center()
			shelter.strike(key,pos,Vector3.UP,100)
			var before := shelter.loose.size()
			extra.button_pressed = false
			shelter.strike(key,pos,Vector3.UP,100)
			check(shelter.loose.size()==before,"disabled")
			extra.button_pressed = true
			shelter.strike(key,pos,Vector3.UP,100)
			check(shelter.loose.size()==before+1 and not shelter.debris.has(key) and visible_cover(),"secondary")
			for tick in 3: await get_tree().physics_frame
			shelter.blast(focus,true)
			await drained()
			check(shelter.loose.size()==n+1,"full release")
			for tick in 10: await get_tree().physics_frame
	get_tree().quit(failures)

func preview():
	choose(0)
	apply_count(100)
	action(3)
	for j in 6: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../Fragments.png"))
	apply_count(30)
	for i in 3:
		choose(i)
		for j in 6: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../"+assets[i]+".png"))
		shelter.blast(focus)
		for j in 30: await get_tree().physics_frame
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../"+assets[i]+"-hit.png"))
	get_tree().quit()




















