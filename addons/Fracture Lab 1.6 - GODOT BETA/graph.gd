@tool
extends RefCounted
static func link_parts(parts: Dictionary, bounds: AABB, anchors: Array, links: Dictionary):
	anchors.clear()
	links.clear()
	for k in parts: links[k] = []
	# Sweep the longest axis so spatially separated pairs are skipped.
	var axis := bounds.size.max_axis_index()
	var ids := parts.keys()
	ids.sort_custom(func(a,b): return parts[a].box.position[axis]<parts[b].box.position[axis])
	for i in ids.size():
		var id = ids[i]
		var box: AABB = parts[id].box
		if box.position.y <= bounds.position.y+0.018: anchors.append(id)
		var grown := box.grow(0.013)
		for j in range(i+1,ids.size()):
			var other = ids[j]
			var other_box: AABB = parts[other].box
			if other_box.position[axis]>grown.end[axis]: break
			if grown.intersects(other_box):
				links[id].append(other)
				links[other].append(id)
	# Bridge small disconnected details to their nearest already supported part.
	if anchors.is_empty(): return
	var seen := connected(parts,anchors,links)
	while seen.size()<parts.size():
		var best := INF
		var pair := []
		for a in parts:
			if seen.has(a): continue
			for b in seen:
				var p: Vector3 = parts[a].box.get_center()
				var box: AABB = parts[b].box
				var d := p.distance_to(p.clamp(box.position,box.end))
				if d<best:
					best = d
					pair = [a,b]
		links[pair[0]].append(pair[1])
		links[pair[1]].append(pair[0])
		seen = connected(parts,anchors,links)

static func connected(parts: Dictionary,anchors: Array,links: Dictionary) -> Dictionary:
	var seen := {}
	var queue := anchors.duplicate()
	while not queue.is_empty():
		var id = queue.pop_back()
		if not parts.has(id) or seen.has(id): continue
		seen[id] = true
		queue.append_array(links[id])
	return seen

