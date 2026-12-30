@tool
extends Resource

# Shared by every instance of the same PackedScene. Never mutate during damage.
@export_storage var meshes := []
@export_storage var centers := PackedVector3Array()
@export_storage var hierarchy := []
@export_storage var hulls := []
@export_storage var intact_shape: Shape3D
@export_storage var bounds := AABB()

# Mean surface colour of the source model, used by optional break effects.
@export_storage var tint := Color(0.58,0.55,0.5)


# An untouched group can still be drawn as one mesh after the object activates.
@export_storage var batches := []
@export_storage var links := {}
@export_storage var anchors := []
# Int-indexed support graph, written by the baker: neighbours, the forest that leads down to
# the ground, and the pieces that rest on it.
@export_storage var adj: Array = []
@export_storage var forest := PackedInt32Array()
@export_storage var anchored := PackedByteArray()
# Runtime cache of the same graph for libraries baked before these fields existed.
var support = null
const WIDTH := 32
func batch_static(count: int):
	for start in range(0,count,WIDTH):
		var combined := ArrayMesh.new()
		var builders := {}
		for i in range(start,mini(count,start+WIDTH)):
			var mesh: ArrayMesh = meshes[i]
			for j in mesh.get_surface_count():
				var material := mesh.surface_get_material(j)
				if not builders.has(material):
					var tool := SurfaceTool.new()
					tool.begin(Mesh.PRIMITIVE_TRIANGLES)
					tool.set_material(material)
					builders[material] = tool
				builders[material].append_from(mesh,j,Transform3D(Basis.IDENTITY,centers[i]))
		for tool in builders.values(): tool.commit(combined)
		batches.append(combined)
