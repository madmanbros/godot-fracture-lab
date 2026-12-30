extends "res://yard.gd"
func _ready():
	super()
	testing=true
	toggle_panel(true)
	await get_tree().process_frame
	mode_choice.select(4)
	mode_choice.item_selected.emit(4)
	material_choice.select(5)
	material_choice.item_selected.emit(5)
	await wait_bake()
	print("Fast ",bake_status())
	pattern.select(1)
	pattern.item_selected.emit(1)
	await wait_bake()
	print("Organic ",bake_status())
	warm.warm_all()
	for i in 10: await get_tree().process_frame
	var ok:bool=bake_error=="" and settings.size.y<775 and settings.position.x+settings.size.x<=1280
	for t in targets: ok=ok and t.organic and t.reaction==3 and t.substance==4 and t.initial_count==72
	print("panel ",settings.size," status ",ok)
	if "--snap" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../panel16.png"))
	toggle_panel(false)
	weapon=3
	shoot()
	await settle(targets[2])
	print("chips ",targets[2].chip_count)
	ok=ok and targets[2].chip_count>0
	for mode in 6:
		mode_choice.select(mode+1)
		mode_choice.item_selected.emit(mode+1)
		await wait_bake()
		for i in 5: await get_tree().physics_frame
		weapon=2
		shoot()
		await settle(targets[2])
		print("grenade ",mode," activated ",targets[2].activated," loose ",targets[2].loose.size())
		ok=ok and targets[2].activated==(mode>=2)
	print("PANEL PASS ",ok)
	get_tree().quit(0 if ok else 1)
