@tool
extends EditorPlugin

const Baker = preload("baker.gd")
var panel: VBoxContainer
var input: EditorFileDialog
var output: EditorFileDialog
var count: SpinBox
var secondary: CheckBox
var clicks: CheckBox
var invincible: CheckBox
const Profiles=preload("profiles.gd")
var style_choice:OptionButton
var seed_value:SpinBox
var mode:OptionButton
var preset:OptionButton

func uses_chips()->bool:
	return mode.selected in [2,3]

func sync_options(_index:int=0):
	count.editable=mode.selected>=2
	style_choice.disabled=mode.selected<2
	seed_value.editable=mode.selected>=2 and style_choice.selected==1
	secondary.disabled=mode.selected<3
	minimum.editable=uses_chips()
	strength.editable=mode.selected>=3
	message.text=Profiles.HELP[mode.selected]

func select_material(index:int):
	count.value=Profiles.PIECES[index]
	strength.value=Profiles.BREAK[index]
	minimum.value=Profiles.MINIMUM[index]
	sync_options()

var strength: SpinBox
var minimum: SpinBox
var message: Label
var color_map: EditorResourcePicker
var cut_map: EditorResourcePicker
var source_path := ""
var selected: WeakRef
var source_name: Label
var prepared: Node3D
var settings := []

func button(row: Control, label: String, fn: Callable):
	var b := Button.new()
	b.text = label
	b.pressed.connect(fn)
	row.add_child(b)

func label_at(row: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	row.add_child(l)
	return l

func picker(row: Control, title: String) -> EditorResourcePicker:
	label_at(row,title)
	var control := EditorResourcePicker.new()
	control.base_type = "Texture2D"
	control.custom_minimum_size.x = 150
	row.add_child(control)
	return control

func _enter_tree():
	panel = VBoxContainer.new()
	panel.name = "FractureLab"
	var row := HBoxContainer.new()
	panel.add_child(row)
	button(row,"Choose GLB…",func(): input.popup_centered_ratio(0.7))
	button(row,"Use selected node",use_selection)
	button(row,"Connect vehicle",connect_vehicle)
	source_name = label_at(row,"Select a model to start")
	var profiles:=HBoxContainer.new()
	panel.add_child(profiles)
	label_at(profiles,"Damage")
	mode=Profiles.dropdown(Profiles.MODES,profiles,3)
	label_at(profiles,"Material")
	preset=Profiles.dropdown(Profiles.MATERIALS,profiles,4)
	mode.item_selected.connect(sync_options)
	preset.item_selected.connect(select_material)
	var cuts:=HBoxContainer.new()
	panel.add_child(cuts)
	label_at(cuts,"Cut style")
	style_choice=Profiles.dropdown(["Fast planes","Irregular stone (Voronoi)"],cuts,0)
	style_choice.item_selected.connect(sync_options)
	label_at(cuts,"Seed")
	seed_value=SpinBox.new()
	seed_value.max_value=999999
	seed_value.value=7253
	cuts.add_child(seed_value)
	button(cuts,"Randomize",func(): seed_value.value=randi_range(1,999999))
	var options := HBoxContainer.new()
	panel.add_child(options)
	label_at(options,"Initial pieces")
	count = SpinBox.new()
	count.min_value=2
	count.max_value=1000
	count.value=25
	options.add_child(count)
	secondary = CheckBox.new()
	secondary.text = "Secondary fracture"
	secondary.button_pressed = true
	options.add_child(secondary)
	clicks = CheckBox.new()
	clicks.text = "Click to break"
	clicks.button_pressed = true
	options.add_child(clicks)
	button(options,"Generate scene…",ask_save)
	var damage := HBoxContainer.new()
	panel.add_child(damage)
	invincible = CheckBox.new()
	invincible.text = "Invulnerable"
	invincible.tooltip_text = "Block damage until this property is disabled on the generated object."
	damage.add_child(invincible)
	label_at(damage,"Full break strength")
	strength = SpinBox.new()
	strength.min_value=1
	strength.max_value=10000
	strength.value=80
	damage.add_child(strength)
	label_at(damage,"Minimum chip strength")
	minimum = SpinBox.new()
	minimum.min_value=0.1
	minimum.step=0.1
	minimum.max_value=1000
	minimum.value=8
	damage.add_child(minimum)
	var textures := HBoxContainer.new()
	panel.add_child(textures)
	color_map = picker(textures,"Base color override")
	cut_map = picker(textures,"Interior override")
	label_at(textures,"Leave empty for automatic color and grain.")
	message = label_at(panel,"Static meshes only. The original model stays unchanged.")
	select_material(preset.selected)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	input = EditorFileDialog.new()
	output = EditorFileDialog.new()
	for dlg in [input,output]:
		dlg.access = EditorFileDialog.ACCESS_RESOURCES
		panel.add_child(dlg)
	input.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	input.add_filter("*.glb,*.gltf","Imported models")
	input.file_selected.connect(select_path)
	output.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	output.add_filter("*.scn","Fractured scene")
	output.file_selected.connect(bake)
	add_control_to_bottom_panel(panel,"Fracture Lab")

func _exit_tree():
	if is_instance_valid(prepared): prepared.free()
	remove_control_from_bottom_panel(panel)
	panel.queue_free()

func select_path(path: String):
	source_path = path
	selected = null
	source_name.text = path
	auto_prepare()

func use_selection():
	var nodes := EditorInterface.get_selection().get_selected_nodes()
	if nodes.size()!=1 or not nodes[0] is Node3D:
		message.text = "Select one MeshInstance3D or Node3D in the Scene tree."
		return
	selected = weakref(nodes[0])
	source_path = ""
	source_name.text = nodes[0].name
	auto_prepare()

func ask_save():
	if mode.selected==3 and minimum.value>=strength.value:
		message.text = "Set chip strength below full break strength."
		return
	if source_path=="" and (not selected or not selected.get_ref()):
		use_selection()
		if not selected or not selected.get_ref(): return
	output.current_path = "res://"+source_name.text.get_file().get_basename().validate_filename()+"_fractured.scn"
	output.popup_centered_ratio(0.65)

func signature() -> Array:
	return [source_path,style_choice.selected,seed_value.value,mode.selected,preset.selected,int(count.value),secondary.button_pressed,uses_chips(),cut_map.edited_resource,color_map.edited_resource]

func auto_prepare():
	message.text = "Preparing cuts, materials and collisions…"
	await get_tree().process_frame
	if not is_inside_tree(): return
	prepare()

func prepare():
	if is_instance_valid(prepared): prepared.free()
	prepared = null
	var src: Node3D
	var from_disk := source_path!=""
	if from_disk:
		var packed := load(source_path) as PackedScene
		if packed: src = packed.instantiate() as Node3D
	elif selected: src = selected.get_ref()
	if not src:
		message.text = "Model unavailable. Check import errors or select it again."
		return
	var baker := Baker.new()
	baker.organic=style_choice.selected==1
	baker.variation=int(seed_value.value)
	var result = baker.generate(src,int(count.value) if mode.selected>=2 else 0,secondary.button_pressed and mode.selected>=3,cut_map.edited_resource,color_map.edited_resource,uses_chips())
	if from_disk: src.free()
	if not result:
		message.text = baker.error
		return
	Profiles.apply_to(result,mode.selected,preset.selected)
	prepared = result
	settings = signature()
	message.text = "%d pieces prepared. Generate scene saves the result. Changed settings are applied on save." % int(result.initial_count)

func bake(path: String):
	if FileAccess.file_exists(path):
		message.text = "Choose a new file name to preserve existing scenes."
		return
	if not is_instance_valid(prepared) or settings!=signature() or selected:
		message.text = "Preparing with current settings…"
		await get_tree().process_frame
		prepare()
	if not is_instance_valid(prepared): return
	var result = prepared
	var baker := Baker.new()
	result.automatic_services = mode.selected!=0
	result.release_budget_ms = 1.5
	result.click_to_break = clicks.button_pressed
	result.invulnerable = invincible.button_pressed
	result.break_impulse = strength.value
	result.chip_impulse = minimum.value
	var code := baker.save_model(result,path)
	result.free()
	prepared = null
	if code!=OK:
		message.text = error_string(code)
		return
	EditorInterface.get_resource_filesystem().scan()
	message.text = "Saved "+path+" • Drag this scene into your level. Keep the original out of the same spot."





func connect_vehicle():
	var chosen:=EditorInterface.get_selection().get_selected_nodes()
	if chosen.size()!=1 or not chosen[0] is RigidBody3D:
		message.text="Select a RigidBody3D or VehicleBody3D in the Scene tree."
		return
	var body: Node=chosen[0]
	var driver=preload("impact_driver.gd")
	for child in body.get_children():
		if child.get_script()==driver:
			message.text="Vehicle is already connected."
			return
	var listener=driver.new()
	listener.name="FractureImpact"
	var undo=get_undo_redo()
	undo.create_action("Connect vehicle to Fracture Lab")
	undo.add_do_method(body,"add_child",listener)
	undo.add_do_method(listener,"set_owner",EditorInterface.get_edited_scene_root())
	undo.add_do_reference(listener)
	undo.add_undo_method(body,"remove_child",listener)
	undo.commit_action()
	message.text="Vehicle connected. Save the vehicle scene."

