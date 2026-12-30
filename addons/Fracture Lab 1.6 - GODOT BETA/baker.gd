@tool
extends RefCounted


const Interior = preload("interior.gd")
var materials := []
var faces := []
var samples := []
var rng := RandomNumberGenerator.new()
var error := ""
var epsilon := 0.000001
var cap := -1
var organic:=false
var chip_cut:=false
var variation:=7253
var preview := Node3D.new()
var sample_colors := true
var override_color: Texture2D

func _init():
	rng.seed = 7253
	preview.name = "EditorPreview"

func _notification(what):
	if what==NOTIFICATION_PREDELETE and is_instance_valid(preview) and not preview.get_parent(): preview.free()

func collect(n: Node, xf: Transform3D):
	if n is Node3D:
		if not n.visible: return
		xf = xf*n.transform
	if n is MeshInstance3D and n.mesh:
		if n.skin or (n.mesh is ArrayMesh and n.mesh.get_blend_shape_count()>0):
			error = "Use static geometry. Skinning and blend shapes cannot be baked."
			return
		if absf(xf.basis.determinant())<0.00000001:
			error = "A mesh has a zero or nearly zero scale."
			return
		var copy := MeshInstance3D.new()
		copy.mesh = n.mesh
		copy.transform = xf
		preview.add_child(copy)
		for s in n.mesh.get_surface_count():
			if n.mesh is ArrayMesh and n.mesh.surface_get_primitive_type(s)!=Mesh.PRIMITIVE_TRIANGLES:
				error = "Only triangle surfaces are supported."
				return
			var mat: Material = n.get_active_material(s)
			if not mat: mat = StandardMaterial3D.new()
			if override_color and mat is BaseMaterial3D:
				mat = mat.duplicate()
				mat.albedo_texture = override_color
				mat.albedo_color = Color.WHITE
			if override_color or n.material_override or n.get_surface_override_material(s):
				copy.set_surface_override_material(s,mat)
			var arrays: Array = n.mesh.surface_get_arrays(s)
			add_surface(arrays,xf,mat)
	for child in n.get_children(): collect(child,xf)

func add_surface(a: Array, xf: Transform3D, mat: Material):
	var mid := materials.size()
	materials.append(mat)
	var pts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var ix = a[Mesh.ARRAY_INDEX]
	var uvs = a[Mesh.ARRAY_TEX_UV]
	var ns = a[Mesh.ARRAY_NORMAL]
	var colors = a[Mesh.ARRAY_COLOR]
	var count: int = ix.size() if ix!=null else pts.size()
	var normal_basis := xf.basis.inverse().transposed()
	var verts := []
	var img: Image
	var tint := Color.WHITE
	if mat is BaseMaterial3D:
		tint = mat.albedo_color
		if sample_colors and mat.albedo_texture:
			img = mat.albedo_texture.get_image()
			if img and img.is_compressed() and img.decompress()!=OK: img = null
	for i in pts.size():
		var uv: Vector2 = uvs[i] if uvs!=null else Vector2.ZERO
		var col: Color = colors[i] if colors!=null else Color.WHITE
		var normal: Vector3 = (normal_basis*ns[i]).normalized() if ns!=null else Vector3.ZERO
		verts.append([xf*pts[i],normal,uv,col])
		if sample_colors and i%maxi(1,pts.size()/512)==0:
			var c := tint*col
			if img and not img.is_empty():
				c *= img.get_pixel(int(fposmod(uv.x,1)*img.get_width())%img.get_width(),int(fposmod(uv.y,1)*img.get_height())%img.get_height())
			if c.a>0.4: samples.append(c)
	for i in range(0,count-2,3):
		var tri := []
		for k in 3: tri.append(verts[ix[i+k] if ix!=null else i+k])
		if xf.basis.determinant()<0: tri.reverse()
		var normal: Vector3 = (tri[2][0]-tri[0][0]).cross(tri[1][0]-tri[0][0])
		if normal.length_squared()<1e-22: continue
		if ns==null:
			for k in 3:
				tri[k] = tri[k].duplicate()
				tri[k][1] = normal.normalized()
		tri.append(mid)
		faces.append(tri)

func group(tris: Array) -> Dictionary:
	var box := AABB(tris[0][0][0],Vector3.ZERO)
	for t in tris:
		for i in 3: box = box.expand(t[i][0])
	return {"faces":tris,"box":box,"score":box.size.length()*pow(maxf(box.get_volume(),1e-15),0.18)}

func key(p: Vector3) -> Vector3i:
	return Vector3i((p/epsilon).round())

func cap_loop(loop: Array, axis: Vector3, sides: Array):
	if loop.size()<3: return
	var u := axis.cross(Vector3.UP if absf(axis.y)<0.85 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	var uv := PackedVector2Array()
	for p in loop: uv.append(Vector2(u.dot(p),v.dot(p)))
	var indices := Geometry2D.triangulate_polygon(uv)
	for i in range(0,indices.size(),3):
		for h in 2:
			var face := []
			for j in 3:
				var k := indices[i+(2-j if h==0 else j)]
				face.append([loop[k],axis if h==0 else -axis,uv[k],Color.WHITE])
			if organic and chip_cut:
				var normal:Vector3=(face[2][0]-face[0][0]).cross(face[1][0]-face[0][0]).normalized()
				if normal.length_squared()>0.9:
					for vertex in face: vertex[1]=normal
			face.append(cap)
			sides[h].append(face)

func close_cut(edges: Array, axis: Vector3, sides: Array):
	var adj := {}
	for i in edges.size():
		for p in edges[i]:
			var k := key(p)
			if not adj.has(k): adj[k]=[]
			adj[k].append(i)
	var used := {}
	var open := PackedVector2Array()
	var u := axis.cross(Vector3.UP if absf(axis.y)<0.85 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	for i in edges.size():
		if used.has(i): continue
		var loop: Array = edges[i].duplicate()
		used[i] = true
		for direction in 2:
			loop.reverse()
			while key(loop.front())!=key(loop.back()):
				var k := key(loop.back())
				var found := false
				for j in adj[k]:
					if used.has(j): continue
					used[j]=true
					loop.append(edges[j][1] if key(edges[j][0])==k else edges[j][0])
					found = true
					break
				if not found: break
		if key(loop.front())==key(loop.back()):
			loop.pop_back()
			cap_loop(loop,axis,sides)
		else:
			for p in loop: open.append(Vector2(u.dot(p),v.dot(p)))
	# Approximate a broken contour on an already open source mesh.
	if open.size()>=3:
		var hull := Geometry2D.convex_hull(open)
		var loop := []
		for i in range(hull.size()-1):
			loop.append(u*hull[i].x+v*hull[i].y+axis*axis.dot(edges[0][0]))
		cap_loop(loop,axis,sides)

func solid_volume(g:Dictionary)->float:
	var offset:Vector3=g.box.get_center()
	var volume:=0.0
	for face in g.faces:
		var a:Vector3=face[0][0]-offset
		var b:Vector3=face[1][0]-offset
		var c:Vector3=face[2][0]-offset
		volume+=a.dot(b.cross(c))
	return absf(volume)/6.0

func divide(g: Dictionary) -> Array:
	var box: AABB = g.box
	var longest := box.size.max_axis_index()
	for attempt in 5:
		var axis := Vector3(rng.randf_range(-0.3,0.3),rng.randf_range(-0.3,0.3),rng.randf_range(-0.3,0.3))
		if organic:
			axis=Vector3(rng.randf_range(-0.9,0.9),rng.randf_range(-0.9,0.9),rng.randf_range(-0.9,0.9))
		axis[longest]=1
		axis=axis.normalized()
		var dist := axis.dot(box.get_center())+box.size[longest]*rng.randf_range(-0.103,0.103)
		var rough:=organic and chip_cut
		var pair:=split_plane(g,axis,dist,rough and attempt<3)
		if rough and not pair.is_empty():
			var original:=solid_volume(g)
			var combined:=solid_volume(pair[0])+solid_volume(pair[1])
			if absf(combined-original)>maxf(original*0.002,epsilon*epsilon*epsilon): continue
		if not pair.is_empty(): return pair
	return []

# Each site owns the volume closer to it than to any sibling site.
# Keep the groups small so high piece counts avoid all-pairs clipping.
func cells(g:Dictionary,n:int)->Array:
	var sites:Array[Vector3]=[]
	var center:Vector3=g.box.get_center()
	for i in n:
		var best:=center
		var distance:=-1.0
		for attempt in 14:
			var face:Array=g.faces[rng.randi_range(0,g.faces.size()-1)]
			var p:Vector3=face[0][0].lerp(face[1][0],rng.randf()).lerp(face[2][0],rng.randf()*0.8)
			p=p.lerp(center,rng.randf_range(0.18,0.65))
			var d:=INF
			for other in sites: d=minf(d,p.distance_squared_to(other))
			if d>distance:
				best=p
				distance=d
		if distance<epsilon*epsilon: return []
		sites.append(best)
	var pieces:=[]
	for site in sites:
		var part:=g
		var near:=sites.duplicate()
		near.sort_custom(func(x,y): return site.distance_squared_to(x)<site.distance_squared_to(y))
		for other in near:
			if other==site: continue
			var axis:Vector3=(other-site).normalized()
			var dist:float=axis.dot((site+other)*0.5)
			var box:AABB=part.box
			if axis.dot(box.get_center())+axis.abs().dot(box.size)*0.5<=dist: continue
			var cuts:=split_plane(part,axis,dist)
			if cuts.is_empty():
				for tri in part.faces:
					for k in 3:
						if axis.dot(tri[k][0])>dist+epsilon: return []
			else: part=cuts[0]
		pieces.append(part)
	return pieces

func split_plane(g:Dictionary,axis:Vector3,dist:float,rough:=false)->Array:
	# The same displacement field is evaluated at each shared vertex on
	# both sides, so the two cap contours still match after a rough chip.
	var center:Vector3=g.box.get_center()
	var span:float=maxf(epsilon,g.box.size.length())
	var slope:=axis.cross(Vector3.UP if absf(axis.y)<0.85 else Vector3.RIGHT).normalized()
	var across:=slope.cross(axis)
	var phase:=rng.randf_range(-PI,PI) if rough else 0.0
	var edges := []
	var sides := [[],[]]
	for t in g.faces:
		var ds := [axis.dot(t[0][0])-dist,axis.dot(t[1][0])-dist,axis.dot(t[2][0])-dist]
		if rough:
			for k in 3:
				var p:Vector3=(t[k][0]-center)/span
				ds[k]+=span*(0.055*sin(phase+12.0*p.dot(slope))+0.031*cos(9.0*p.dot(across)-phase))
		if ds.min()>=0:
			sides[1].append(t)
			continue
		if ds.max()<=0:
			sides[0].append(t)
			continue
		var polys := [[],[]]
		var edge := []
		for i in 3:
			var j := (i+1)%3
			var a: Array = t[i]
			var b: Array = t[j]
			var h := int(ds[i]>=0)
			polys[h].append(a)
			if h==int(ds[j]>=0): continue
			var r: float = ds[i]/(ds[i]-ds[j])
			var p := [a[0].lerp(b[0],r),a[1].lerp(b[1],r).normalized(),a[2].lerp(b[2],r),a[3].lerp(b[3],r)]
			edge.append(p[0])
			for poly in polys: poly.append(p)
		if edge.size()==2 and key(edge[0])!=key(edge[1]): edges.append(edge)
		for h in 2:
			var poly: Array = polys[h]
			for j in range(2,poly.size()): sides[h].append([poly[0],poly[j-1],poly[j],t[3]])
	if sides[0].size()<2 or sides[1].size()<2: return []
	close_cut(edges,axis,sides)
	var left := group(sides[0])
	var right := group(sides[1])
	if left.box.size[left.box.size.min_axis_index()]>epsilon and right.box.size[right.box.size.min_axis_index()]>epsilon:
		return [left,right]
	return []

func geometry(g: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var center: Vector3 = g.box.get_center()
	var builders := {}
	for t in g.faces:
		var id: int = t[3]
		if not builders.has(id):
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			tool.set_material(materials[id])
			builders[id] = tool
		var st: SurfaceTool = builders[id]
		for i in 3:
			st.set_normal(t[i][1])
			st.set_uv(t[i][2])
			st.set_color(t[i][3])
			st.add_vertex(t[i][0]-center)
	for st in builders.values():
		st.index()
		st.generate_tangents()
		st.commit(mesh)
	return mesh

# At a leaf, split only the impacted mesh. Keep its existing materials.
func refine(view: MeshInstance3D, origin: Vector3, interior: Material) -> Array:
	sample_colors = false
	var mesh := view.mesh
	for s in mesh.get_surface_count():
		add_surface(mesh.surface_get_arrays(s),Transform3D(Basis.IDENTITY,origin),mesh.surface_get_material(s))
	if faces.is_empty(): return []
	var g := group(faces)
	if g.box.size.length()<0.018: return []
	epsilon = maxf(0.00000001,g.box.size.length()*0.000002)
	cap = materials.size()
	materials.append(interior if interior else materials.back())
	var result := []
	chip_cut=true
	for piece in divide(g):
		result.append([geometry(piece),piece.box.get_center()])
	return result

func generate(source: Node3D, count: int, secondary: bool, interior: Texture2D=null, color_map: Texture2D=null, chip_mode:=false):
	rng.seed=variation
	override_color = color_map
	collect(source,Transform3D.IDENTITY)
	if error!="": return null
	if faces.is_empty():
		error = "Select a visible static 3D mesh or a scene containing one."
		return null
	var root := group(faces)
	var length: float = root.box.size.length()
	epsilon = maxf(length*0.000002,0.00000001)
	if count>0 and root.box.size[root.box.size.min_axis_index()]<=epsilon:
		error = "The mesh has no thickness. Use a solid 3D model."
		return null
	cap = materials.size()
	if count>0: materials.append(Interior.make(samples,length*0.24,interior))
	var groups := [root]
	var coarse:=ceili(count/8.0) if organic else count
	while groups.size()<coarse:
		var best := 0
		for j in range(1,groups.size()):
			if groups[j].score>groups[best].score: best=j
		var chosen = groups[best]
		groups[best]=groups[0]
		groups[0]=chosen
		if groups[0].score<=0:
			error = "Cannot split this mesh further. Try fewer fragments."
			return null
		var pair := divide(groups[0])
		if pair.is_empty(): groups[0].score=-1
		else:
			groups.pop_front()
			groups.append_array(pair)
	if organic and count>1:
		var cells_out:=[]
		for j in groups.size():
			var target:int=count/groups.size()+int(j<count%groups.size())
			var sub:=cells(groups[j],target)
			if sub.is_empty():
				# Open or hollow shapes can miss a site. Keep a complete partition.
				sub=[groups[j]]
				while sub.size()<target:
					sub.sort_custom(func(x,y): return x.score>y.score)
					var halves:=divide(sub[0])
					if halves.is_empty():
						error="Irregular cuts failed. Try another seed or fewer pieces."
						return null
					sub.pop_front()
					sub.append_array(halves)
			cells_out.append_array(sub)
		groups=cells_out
	var library := preload("library.gd").new()
	library.bounds = root.box
	var tint := Color(0,0,0,0)
	for color in samples: tint += color
	library.tint = tint / float(samples.size()) if not samples.is_empty() else Color(0.58,0.55,0.5)
	var triangles := PackedVector3Array()
	triangles.resize(faces.size()*3)
	for i in faces.size():
		for k in 3: triangles[3*i+k] = faces[i][k][0]
	var surface := ConcavePolygonShape3D.new()
	surface.backface_collision = true
	surface.set_faces(triangles)
	library.intact_shape = surface
	var obj = load("res://addons/Fracture Lab 1.6 - GODOT BETA/structure.gd").new()
	obj.name = "FracturedModel"
	obj.allow_secondary = secondary
	obj.initial_count = count
	obj.library = library
	obj.organic=organic
	obj.variation=variation
	obj.chipping = chip_mode
	if count==0:
		obj.add_child(preview)
		preview.owner=obj
		for c in preview.get_children(): c.owner=obj
		return obj
	var start := 0
	obj.interior_material = materials[cap]
	chip_cut=true
	var depth := 1 if secondary or chip_mode else 0
	for level in depth:
		var stop := groups.size()
		for i in range(start,stop):
			var pair := divide(groups[i])
			if pair.size()==2:
				groups[i].child = groups.size()
				groups.append_array(pair)
		start = stop
	for g in groups:
		library.centers.append(g.box.get_center())
		var mesh := geometry(g)
		library.meshes.append(mesh)
		var hull := ConvexPolygonShape3D.new()
		hull.margin = 0.001
		var points := PackedVector3Array()
		for si in mesh.get_surface_count():
			points.append_array(mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX])
		hull.points = points
		library.hulls.append(hull)
		library.hierarchy.append([0,g.get("child",-1)])
	library.batch_static(count)
	var support_parts := {}
	for i in count:
		support_parts[str(i)] = {"box":groups[i].box}
	preload("graph.gd").link_parts(support_parts,library.bounds,library.anchors,library.links)
	var support = preload("support.gd").build(library.links, library.anchors, count)
	library.adj = support.adj
	library.forest = support.forest
	library.anchored = support.anchored
	obj.add_child(preview)
	preview.owner = obj
	for c in preview.get_children(): c.owner=obj
	return obj

func save_model(obj: Node3D, path: String) -> Error:
	var scene := PackedScene.new()
	var code := scene.pack(obj)
	if code!=OK: return code
	return ResourceSaver.save(scene,path,ResourceSaver.FLAG_COMPRESS)





