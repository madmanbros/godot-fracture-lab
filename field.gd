extends Node3D
const Baker = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/baker.gd")
const Crowd = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/crowd.gd")
const Warm = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/warm.gd")
const TOTAL := 1000
const COLS := 40
const ROWS := 25

var files := []
var maps := []
var selected := 0
var count := 50
var cells := []
var batch: Node3D
var template: PackedScene
var crowd: Node3D
var warm: Node
var spacing := 2.0
var camera := Camera3D.new()
var focus := Vector3.ZERO
var yaw := 0.18
var pitch := 0.78
var zoom := 1.0
var meter := Label.new()
var perf := Label.new()
var detail := Label.new()
var note := Label.new()
var number := Label.new()
var one_text := Label.new()
var one_btn: Button
var slider := HSlider.new()
var options := OptionButton.new()
var browser := FileDialog.new()
var pending := 0
var last_ms := 0.0
var interval := 0.0
var frames := 0
var gaps := []
var gap_sum := 0.0
var frame_stamp := 0
var last_stamp := 0
var phys_ms := 0.0
var busy := false
var method := 0
var checked := 0
var failures := 0
var target = null
var oneby := false
var one_count := 0
var one_pieces := 0
var worst_strike := 0.0
var worst_frame := 0.0
var one_stamp := 0

func _ready():
	files = ["res://models/Beacon.glb","res://models/Crate.glb","res://models/Seat.glb"]
	maps = ["","",""]
	add_child(camera)
	camera.fov=43
	camera.far=5000
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("c2d0d5")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fffbf6")
	env.ambient_light_energy = 0.37
	camera.environment=env
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-50,-32,0)
	sun.light_energy=0.49
	sun.shadow_enabled=true
	sun.directional_shadow_max_distance=180
	add_child(sun)
	var floor_body := StaticBody3D.new()
	add_child(floor_body)
	var col := CollisionShape3D.new()
	col.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(col)
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size=Vector2(5000,5000)
	plane.mesh=mesh
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=Color("919b9c")
	mat.roughness=1.0
	plane.material_override=mat
	add_child(plane)
	# The optional crowd node takes over drawing intact copies; models find it by group.
	crowd = Crowd.new()
	crowd.name = "Crowd"
	add_child(crowd)
	# The optional warm node builds collision hulls a little per frame, so the first hit does not stall.
	warm = Warm.new()
	warm.name = "Warm"
	add_child(warm)
	interface_ui()
	await request_load(0,50)
	if "--field-test" in OS.get_cmdline_user_args(): run_checks()
	if "--field-bench" in OS.get_cmdline_user_args(): benchmark()
	if "--field-shot" in OS.get_cmdline_user_args(): screenshot()

func style_panel(pos: Vector2, width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.position=pos
	panel.custom_minimum_size.x=width
	var skin:=StyleBoxFlat.new()
	skin.bg_color=Color("162b32f7")
	skin.set_corner_radius_all(12)
	skin.set_content_margin_all(15)
	panel.add_theme_stylebox_override("panel",skin)
	add_child(panel)
	var stack:=VBoxContainer.new()
	stack.add_theme_constant_override("separation",10)
	panel.add_child(stack)
	return stack

func label(parent: Control, l: Label, text: String, size: int, color: String):
	l.text=text
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",Color(color))
	parent.add_child(l)

func button(parent: Control, text: String, fn: Callable) -> Button:
	var btn:=Button.new()
	btn.text=text
	btn.focus_mode=Control.FOCUS_NONE
	btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	btn.pressed.connect(fn)
	parent.add_child(btn)
	return btn

func interface_ui():
	var top:=style_panel(Vector2(24,22),1232)
	var row:=HBoxContainer.new()
	row.add_theme_constant_override("separation",16)
	top.add_child(row)
	label(row,Label.new(),"%d OBJECTS"%TOTAL,18,"ffba82")
	label(row,meter,"Preparing field…",17,"ffffff")
	meter.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var back:=button(row,"← Single model",func(): get_tree().change_scene_to_file("res://lab.tscn"))
	back.size_flags_horizontal=Control.SIZE_SHRINK_END
	label(top,perf,"Measuring frames…",14,"cee0e3")
	var stack:=style_panel(Vector2(24,124),272)
	for title in (["Beacon","Crate","Bench"]): options.add_item(title)
	options.item_selected.connect(func(i): request_load(i,count))
	options.focus_mode=Control.FOCUS_NONE
	stack.add_child(options)
	button(stack,"Open GLB…",func(): browser.popup_centered_ratio(0.75))
	browser.access=FileDialog.ACCESS_FILESYSTEM
	browser.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	browser.add_filter("*.glb","Static GLB")
	browser.file_selected.connect(func(path):
		if files.size()==3:
			files.append(path)
			maps.append("")
			options.add_item("Custom GLB")
		else: files[3]=path
		request_load(3,count))
	add_child(browser)
	label(stack,number,"50 pieces each",21,"ffba82")
	slider.min_value=5
	slider.max_value=1000
	slider.value=count
	slider.step=1
	slider.custom_minimum_size.y=22
	slider.scrollable=false
	slider.value_changed.connect(func(n): number.text="%d pieces each"%int(n))
	slider.drag_ended.connect(func(changed):
		if changed: request_load(selected,int(slider.value)))
	stack.add_child(slider)
	var preset:=HBoxContainer.new()
	stack.add_child(preset)
	for n in [5,50,250,1000]: button(preset,str(n),func(): request_load(selected,n))
	label(stack,detail,"",15,"cee0e3")
	var mode:=OptionButton.new()
	for t in ["Strike","Chip","Blast"]:
		mode.add_item(t)
	mode.item_selected.connect(func(i): method=i)
	stack.add_child(mode)
	button(stack,"Hit 10 more",func(): pending=10)
	one_btn=button(stack,"Break one by one",toggle_oneby)
	one_text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	one_text.custom_minimum_size.x=242
	label(stack,one_text,"One by one: click a model, then press B.",14,"ffba82")
	button(stack,"Reset all %d"%TOTAL,func(): reset_batch())
	button(stack,"Fit view",fit)
	note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size=Vector2(242,44)
	label(stack,note,"",14,"ffba82")
	var help:=style_panel(Vector2(320,736),900)
	label(help,Label.new(),"Click: hit or select   •   Right drag: orbit   •   Middle drag: pan   •   Scroll: zoom   •   B: one by one   •   R: reset",14,"ffffff")

func request_load(index: int, pieces: int):
	if busy: return
	busy=true
	pending=0
	note.text="Preparing one shared model…"
	await get_tree().process_frame
	await get_tree().process_frame
	var start:=Time.get_ticks_msec()
	var doc:=GLTFDocument.new()
	var state:=GLTFState.new()
	var error:=doc.append_from_file(files[index],state)
	var packed:=PackedScene.new()
	var baker:=Baker.new()
	if error==OK:
		var src:=doc.generate_scene(state) as Node3D
		var albedo: Texture2D
		if maps[index]!="":
			albedo=ImageTexture.create_from_image(Image.load_from_file("res://assets/"+maps[index]+".png"))
		var obj=baker.generate(src,pieces,true,null,albedo,true) if src else null
		if src: src.free()
		if obj:
			error=packed.pack(obj)
			obj.free()
		else: error=ERR_INVALID_DATA
	if error==OK:
		template=packed
		count=pieces
		var refit:=index!=selected or not batch or index==3
		selected=index
		reset_batch()
		if refit: fit()
		note.text="Ready in %d ms. Changing the slider resets all %d."%[Time.get_ticks_msec()-start,TOTAL]
	else: note.text=baker.error if baker.error!="" else "Unable to open this model."
	slider.set_value_no_signal(count)
	number.text="%d pieces each"%count
	options.select(selected)
	busy=false

func reset_batch():
	if not template: return
	if batch: batch.free()
	cells.clear()
	pending=0
	last_ms=0
	oneby=false
	target=null
	one_count=0
	worst_strike=0.0
	worst_frame=0.0
	one_btn.text="Break one by one"
	one_text.text="One by one: click a model, then press B."
	batch=Node3D.new()
	add_child(batch)
	for i in TOTAL:
		var item:=template.instantiate() as Node3D
		var box: AABB = item.library.bounds
		if i==0: spacing = maxf(box.size.x,maxf(box.size.y,box.size.z))*1.55
		var center:=box.get_center()
		center.y=box.position.y
		item.position=Vector3(i%COLS-(COLS-1)*0.5,0,i/COLS-(ROWS-1)*0.5)*spacing-center
		batch.add_child(item)
		cells.append(item)
	note.text="All originals intact. Select a model in the field to hit it."
	gaps.clear()
	gap_sum=0.0
	frame_stamp=0
	phys_ms=0.0
	last_stamp=Time.get_ticks_usec()
	frames=0
	update_stats(0)

func fit():
	yaw=0.12
	pitch=0.86
	zoom=1
	focus=Vector3.ZERO
	orbit()

func orbit():
	var right:=Vector3(cos(yaw),0,-sin(yaw))
	var reach:=Vector2(COLS,ROWS).length()*spacing*1.1
	var at:=focus-right*reach*0.103*zoom
	camera.position=at+Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))*reach*zoom
	camera.look_at(at)

func update_stats(fps := -1.0):
	var active:=0
	var bodies:=0
	var loose:=0
	for model in cells:
		if model.activated:
			active+=1
			bodies+=model.loose.size()
			loose+=model.parts.size()
	var avg: float = gap_sum/gaps.size() if not gaps.is_empty() else 0.0
	var worst:=0.0
	for g in gaps: worst=maxf(worst,g)
	if fps<=0.0 and avg>0.0: fps=1000.0/avg
	var ms: float = 1000.0/maxf(1.0,fps) if fps>0.0 else 0.0
	meter.text="%3.0f FPS     %5.1f ms/frame      %d intact      %d activated      %d rigid bodies" % [fps,ms,TOTAL-active,active,bodies]
	perf.text="Frame %.1f ms average, %.1f ms worst (1 s)     Physics %.2f ms     Draw calls %d     Last activation %.2f ms" % [avg,worst,phys_ms,Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),last_ms]
	detail.text="Attached fragments     %d\nLast activation     %.2f ms" % [loose,last_ms]

func _process(dt):
	var now:=Time.get_ticks_usec()
	if frame_stamp>0:
		var gap: float=(now-frame_stamp)*0.001
		gaps.append(gap)
		gap_sum+=gap
		while gaps.size()>1 and gap_sum-gaps[0]>1000.0: gap_sum-=gaps.pop_front()
	frame_stamp=now
	if busy or not batch: return
	frames+=1
	if now-last_stamp>250000:
		update_stats()
		frames=0
		last_stamp=now
	if pending>0:
		interval-=dt
		if interval<=0:
			interval=0.12
			pending-=1
			hit_next()

func _physics_process(_dt):
	if busy or not batch: return
	phys_ms=Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0
	if oneby: step_oneby()

func hit_next():
	for idx in TOTAL:
		var item = cells[(262+idx*37)%TOTAL]
		if not item.activated:
			var center: Vector3 = item.bounds.get_center()
			hit_item(item,center,Vector3.DOWN,item.intact_body)
			return

func hit_item(item, point: Vector3, dir: Vector3, body):
	var was_active: bool = item.activated
	if method==2: item.blast(point)
	else: item.damage_world(item.to_global(point),dir,12 if method==1 else 100,body)
	if not was_active and item.activated: last_ms=item.activation_ms
	note.text="Only hit objects activate. The slider resets all %d."%TOTAL

func open(item) -> bool:
	return is_instance_valid(item) and not (item.activated and item.parts.is_empty())

func next_intact():
	for idx in TOTAL:
		var item = cells[(262+idx*37)%TOTAL]
		if open(item): return item
	return null

func top_piece(item) -> String:
	var best: String=""
	var highest: float=-INF
	for id in item.parts:
		var y: float=item.parts[id].box.get_center().y
		if y>highest:
			highest=y
			best=id
	return best

func select_target(item):
	if item==target: return
	target=item
	if oneby and not one_start(item):
		oneby=false
		one_btn.text="Break one by one"
		show_oneby("Stopped")

func toggle_oneby():
	if oneby:
		oneby=false
		one_btn.text="Break one by one"
		show_oneby("Stopped")
		note.text="One by one stopped. Press B to resume the selected object."
		return
	if not open(target): target=next_intact()
	if target==null:
		note.text="Every object is already broken. Press R to reset."
		return
	one_start(target)

func one_start(item) -> bool:
	if not open(item): return false
	target=item
	oneby=true
	one_count=0
	one_pieces=item.initial_count
	worst_strike=0.0
	worst_frame=0.0
	one_stamp=Time.get_ticks_usec()
	one_btn.text="Stop one-by-one"
	show_oneby("Running")
	note.text="One by one: the highest attached piece is struck from above once per physics frame."
	update_stats()
	return true

# One strike per physics frame on the selected object: highest attached piece, from above, strength 100.
func step_oneby():
	var now:=Time.get_ticks_usec()
	if one_stamp>0:
		worst_frame=maxf(worst_frame,(now-one_stamp)*0.001)
	one_stamp=now
	# A hit can wait for the next physics tick when the frame has already spent its release budget.
	if target.releasing()>0: return
	if not open(target):
		finish_oneby()
		return
	var id:=top_piece(target)
	var point: Vector3
	if id=="":
		point=target.bounds.get_center()+Vector3(0.0,target.bounds.size.y*0.5,0.0)
		id="@intact"
	else:
		var box: AABB=target.parts[id].box
		point=box.get_center()+Vector3(0.0,box.size.y*0.5,0.0)
	var was_active: bool=target.activated
	var start:=Time.get_ticks_usec()
	target.strike(id,point,Vector3.DOWN,100.0)
	worst_strike=maxf(worst_strike,(Time.get_ticks_usec()-start)*0.001)
	if not was_active and target.activated: last_ms=target.activation_ms
	one_count+=1
	if target.parts.is_empty() and target.releasing()==0: finish_oneby()
	else: show_oneby("Running")

func finish_oneby():
	oneby=false
	one_btn.text="Break one by one"
	show_oneby("Done")
	if is_instance_valid(target): note.text="One by one done: %d loose in %d strikes. Press B for the next object." % [target.loose.size(),one_count]
	update_stats()

func show_oneby(status: String):
	if not is_instance_valid(target):
		one_text.text="One by one: click a model, then press B."
		return
	one_text.text="One by one · %d pieces\n%s · strikes %d\nAttached %d · loose %d\nWorst strike %.2f ms\nWorst frame %.2f ms" % [one_pieces,status,one_count,target.parts.size(),target.loose.size(),worst_strike,worst_frame]

func _unhandled_input(e):
	if busy or not batch or browser.visible: return
	if e is InputEventKey and e.pressed:
		if e.keycode==KEY_R: reset_batch()
		elif e.keycode==KEY_B and not e.echo: toggle_oneby()
	if e is InputEventMouseMotion:
		if e.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw-=e.relative.x*0.006
			pitch=clampf(pitch+e.relative.y*0.006,0.12,1.52)
			orbit()
		elif e.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			focus+=Vector3(-e.relative.x,0,-e.relative.y).rotated(Vector3.UP,yaw)*spacing*zoom*0.035
			orbit()
	if e is InputEventMouseButton and e.pressed:
		if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom=clampf(zoom*(0.83 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.2),0.065,2.2)
			orbit()
		elif e.button_index==MOUSE_BUTTON_LEFT:
			var origin:=camera.project_ray_origin(e.position)
			var dir:=camera.project_ray_normal(e.position)
			var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(origin,origin+dir*camera.far,1 if method==1 else 3))
			if hit and hit.collider.has_meta("part"):
				var item=hit.collider.get_parent()
				select_target(item)
				hit_item(item,item.to_local(hit.position),dir,hit.collider)

func check(ok: bool, label: String):
	print(label," ",ok)
	if not ok: failures+=1

# An intact copy is either drawn by the crowd node (own preview hidden) or shows its own preview.
func intact_shown(model) -> bool:
	var preview := model.get_node_or_null("EditorPreview") as Node3D
	if preview==null: return false
	if preview.visible and preview.is_visible_in_tree(): return true
	return is_instance_valid(crowd) and crowd.is_inside_tree() and crowd.is_in_group(&"fracture_crowd")

# A large break is released over several frames; wait until the model has nothing left in the queue.
func drained(model) -> bool:
	for j in 600:
		if model.releasing()==0: return true
		await get_tree().physics_frame
	return false

func run_checks():
	check(is_instance_valid(crowd) and crowd.is_inside_tree() and crowd.is_in_group(&"fracture_crowd"),"crowd node")
	check(is_instance_valid(warm) and warm.is_inside_tree() and warm.is_in_group(&"fracture_warm"),"warm node")
	for n in [50,250,1000]:
		if n!=count: await request_load(selected,n)
		await get_tree().physics_frame
		check(cells.size()==TOTAL and cells.all(func(m): return m.initial_count==n and not m.activated and m.intact_body and m.parts.is_empty() and m.library==cells[0].library and intact_shown(m)),"shared intact %d"%n)
		var m=cells[0]
		m.invulnerable=true
		m.blast(m.bounds.get_center(),true)
		m.invulnerable=false
		m.chipping=false
		m.strike("@intact",m.bounds.get_center(),Vector3.UP,12)
		check(not m.activated,"immune and weak")
		hit_next()
		await get_tree().physics_frame
		var first=cells[262]
		await drained(first)
		check(first.activated and first.parts.size()+first.loose.size()==n and not first.has_node("EditorPreview") and not first.has_node("Intact"),"first damage")
		check(cells.filter(func(c): return not c.activated).size()==TOTAL-1,"isolated")
		method=1
		hit_next()
		method=0
		# A weak hit on an intact model waits for the next tick when this frame has spent its release budget.
		await drained(cells[299])
		check(cells[299].chip_count==1 and first.refinements==0,"independent chipping")
		reset_batch()
	# One-by-one mode takes a 1000-piece object apart completely.
	var item=next_intact()
	var started: bool=one_start(item)
	var steps:=0
	while oneby and steps<20000:
		await get_tree().physics_frame
		steps+=1
	await get_tree().process_frame
	await drained(item)
	check(started and item.initial_count==1000 and not oneby and item.activated and item.parts.is_empty() and item.loose.size()==item.initial_count and item.debris.size()==item.initial_count,"one by one 1000")
	check(warm.pending()==0,"warm finished")
	check(cells.filter(func(c): return not c.activated).size()==TOTAL-1,"one by one isolated")
	print("one by one ",item.initial_count," pieces: strikes ",one_count," loose ",item.loose.size()," attached ",item.parts.size()," worst_strike_ms ",snappedf(worst_strike,0.01)," worst_frame_ms ",snappedf(worst_frame,0.01)," physics_frames ",steps)
	reset_batch()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(failures)

func sample_time(label: String):
	for i in 12: await get_tree().process_frame
	var t:=Time.get_ticks_usec()
	var samples:=[]
	for i in 45:
		await get_tree().process_frame
		var now:=Time.get_ticks_usec()
		samples.append((now-t)*0.001)
		t=now
	var avg: float = samples.reduce(func(a,b): return a+b,0.0)/samples.size()
	samples.sort()
	update_stats(1000/avg)
	print(label," ",meter.text," p95 ",samples[42]," activation_ms ",last_ms," draw calls ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))

func benchmark():
	print(OS.get_processor_name()," ",DisplayServer.get_name()," ",get_viewport().size)
	for n in [50,250,1000]:
		if n!=count: await request_load(selected,n)
		await sample_time("%d intact"%n)
		await get_tree().process_frame
		if n==50 and DisplayServer.get_name()!="headless":
			get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../Field.png"))
		hit_next()
		await sample_time("%d one"%n)
		for j in 9:
			hit_next()
			await get_tree().process_frame
		await sample_time("%d ten"%n)
	get_tree().quit()

# Rendered check: saves field_1000.png in the user data folder.
func screenshot():
	await request_load(selected,1000)
	for i in 5:
		hit_next()
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	target=next_intact()
	one_start(target)
	await get_tree().create_timer(1.3).timeout
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://field_1000.png"))
	get_tree().quit()
