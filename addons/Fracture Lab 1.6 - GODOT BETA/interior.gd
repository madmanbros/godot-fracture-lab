@tool
extends RefCounted

# Blend two seamless noise scales with color statistics from the source.
static func make(samples: Array, tile_size: float, override_texture: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.96
	m.uv1_scale = Vector3.ONE / maxf(tile_size,0.0001)
	if override_texture:
		m.albedo_texture = override_texture
		return m
	var mean := Color(0,0,0,0)
	var variance := 0.0
	if samples.is_empty(): samples.append(Color("958e80"))
	for color in samples: mean += color
	mean /= float(samples.size())
	for color in samples: variance += pow(color.get_luminance()-mean.get_luminance(),2)
	var spread := clampf(sqrt(variance/samples.size()),0.036,0.16)
	var pixels := Image.create(128,128,false,Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = 783
	noise.frequency = 0.04
	noise.fractal_octaves = 5
	var rng := RandomNumberGenerator.new()
	rng.seed = 121
	for y in 128:
		for x in 128:
			var u := x/128.0
			var v := y/128.0
			var a := lerpf(noise.get_noise_2d(x,y),noise.get_noise_2d(x-128,y),u)
			var b := lerpf(noise.get_noise_2d(x,y-128),noise.get_noise_2d(x-128,y-128),u)
			var grain := lerpf(a,b,v)+rng.randfn(0,0.31)
			var tint: Color = samples[rng.randi_range(0,samples.size()-1)]
			var c := mean.lerp(tint,0.14)
			var d := grain*spread*1.35
			pixels.set_pixel(x,y,Color(c.r+d,c.g+d,c.b+d))
	pixels.generate_mipmaps()
	m.albedo_texture = ImageTexture.create_from_image(pixels)
	return m

