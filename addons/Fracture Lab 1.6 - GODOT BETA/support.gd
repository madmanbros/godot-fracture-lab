extends RefCounted
# Int-indexed copy of a model's support graph, shared by every instance of the same library.
# Pieces are addressed by index; the model uses str(index) as the piece id.

var adj: Array = []
var forest := PackedInt32Array()
var anchored := PackedByteArray()
var count := 0

# Baked libraries carry the arrays; older ones are converted once and cached on the library.
static func for_library(library: Resource) -> RefCounted:
	if library.adj.size() > 0:
		var s = new()
		s.adj = library.adj
		s.forest = library.forest
		s.anchored = library.anchored
		s.count = library.adj.size()
		return s
	return build(library.links, library.anchors, library.links.size())

static func build(links: Dictionary, anchor_ids: Array, piece_count: int) -> RefCounted:
	var s = new()
	s.count = piece_count
	var adj: Array = s.adj
	adj.resize(piece_count)
	var forest: PackedInt32Array = s.forest
	forest.resize(piece_count)
	forest.fill(-1)
	var anchored: PackedByteArray = s.anchored
	anchored.resize(piece_count)
	var seen := PackedByteArray()
	seen.resize(piece_count)
	var order := PackedInt32Array()
	for id in anchor_ids:
		var a := int(id)
		if a<0 or a>=piece_count or seen[a]==1: continue
		seen[a] = 1
		anchored[a] = 1
		order.append(a)
	for key in links:
		var i := int(key)
		if i<0 or i>=piece_count: continue
		var src: Array = links[key]
		var list := PackedInt32Array()
		list.resize(src.size())
		for k in src.size(): list[k] = int(src[k])
		adj[i] = list
	var head := 0
	while head<order.size():
		var x := order[head]
		head += 1
		var list: PackedInt32Array = adj[x]
		for y in list:
			if seen[y]==0:
				seen[y] = 1
				forest[y] = x
				order.append(y)
	return s