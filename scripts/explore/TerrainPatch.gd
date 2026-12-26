extends RefCounted
## Worker-side geometry. Only packed arrays cross into the scene thread. Adjacent
## tiles share the same cube coordinates and read one extra row for centred normals.
const FORMAT := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT

class Grid extends RefCounted:
	var cells: int
	var indices := PackedInt32Array()
	var edges: Array[PackedInt32Array] = []
	var ground_indices: int

	func _init(resolution: int) -> void:
		cells = resolution
		var stride := cells + 1
		for row in cells:
			for col in cells:
				var a := row * stride + col
				var b := a + stride
				# All six faces use u cross v outward. Godot fronts are clockwise.
				if (col + row) % 2:
					indices.append_array(PackedInt32Array([a, b, a+1, a+1, b, b+1]))
				else:
					indices.append_array(PackedInt32Array([a, b+1, a+1, a, b, b+1]))
		ground_indices = indices.size()
		# Follow the perimeter counterclockwise in UV. The same order is used
		# for the four neighbouring patches and the shader stitch weights.
		edges = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
		for i in stride:
			edges[0].append(i)
			edges[1].append(cells + i * stride)
			edges[2].append(stride * stride - 1 - i)
			edges[3].append((cells - i) * stride)
		for edge in 4:
			var start := stride * stride + edge * stride
			for i in cells:
				var a := edges[edge][i]
				var b := edges[edge][i + 1]
				var skirt := start + i
				indices.append_array(PackedInt32Array([a, b, skirt, b, skirt+1, skirt]))

var planet: PlanetDefinition
var tile: Vector4i
var grid: Grid
var impacts: PlanetSampler.ImpactField
var center := Vector3.ZERO
var arrays: Array = []
var task: int

func generate() -> void:
	var sampler := PlanetSampler.new(planet, impacts)
	var size := 2.0 / float(1 << tile.y)
	var u := -1.0 + tile.z * size
	var v := -1.0 + tile.w * size
	var middle := PlanetSampler.cube_direction(tile.x, u + size * 0.5, v + size * 0.5)
	center = middle * planet.radius
	var n := grid.cells
	var stride := n + 1
	var step := size / n
	var spacing := step * planet.radius
	var count := stride * stride + 4 * stride
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var morph := PackedFloat32Array()
	vertices.resize(count)
	normals.resize(count)
	colors.resize(count)
	uv.resize(count)
	morph.resize(count * 4)

	var pitch := stride + 2
	var ring := PackedVector3Array()
	ring.resize(pitch * pitch)
	for y in range(-1, n + 2):
		for x in range(-1, n + 2):
			var d := PlanetSampler.cube_direction(tile.x, u + step * x, v + step * y)
			var h := sampler.height(d)
			var point := d * (planet.radius + h) - center
			ring[(y + 1) * pitch + x + 1] = point
			if x < 0 or y < 0 or x > n or y > n:
				continue
			var idx := y * stride + x
			vertices[idx] = point
			var moisture := 0.0
			if planet.is_moon:
				colors[idx] = sampler.surface_color(d, h)
			else:
				var climate := sampler.climate_at(d, h)
				colors[idx] = sampler.surface_color(d, h, climate)
				moisture = climate.y
			# The integer part selects an edge (zero inside). The fractional
			# part carries the humidity for distant biomes without a second UV.
			morph[idx*4+3] = moisture * 0.25
			uv[idx] = Vector2(h - planet.ocean_level, spacing)

	for y in stride:
		for x in stride:
			var idx := y * stride + x
			var k := (y + 1) * pitch + x + 1
			var d := (center + ring[k]).normalized()
			var dx := ring[k + 1] - ring[k - 1]
			var dy := ring[k + pitch] - ring[k - pitch]
			# Across cube edges both faces use the same tangent frame.
			if absf(u + x * step) == 1.0 or absf(v + y * step) == 1.0:
				normals[idx] = sampler.surface_normal(d, spacing * 0.65)
			else:
				normals[idx] = dx.cross(dy).normalized()
			var laplacian := (ring[k+1] + ring[k-1] + ring[k+pitch] + ring[k-pitch]) * 0.25 - ring[k]
			colors[idx].a = clampf(1.0 - laplacian.dot(d) / spacing * 1.6, 0.54, 1.0)

	# With a one-level difference, odd boundary vertices lie exactly on the
	# coarse mesh's line segment. Skirts guard larger gaps during fast streaming.
	var skirt_depth := clampf(spacing * 3.0, 0.8, planet.terrain_amplitude * 1.7)
	for edge in 4:
		var boundary := grid.edges[edge]
		for i in stride:
			var src := boundary[i]
			var dst := stride * stride + edge * stride + i
			vertices[dst] = vertices[src] - (vertices[src] + center).normalized() * skirt_depth
			normals[dst] = normals[src]
			colors[dst] = colors[src]
			uv[dst] = uv[src]
			morph[dst*4+3] = morph[src*4+3]
			if i % 2:
				var delta := (vertices[boundary[i-1]] + vertices[boundary[i+1]]) * 0.5 - vertices[src]
				morph[src*4] = delta.x
				morph[src*4+1] = delta.y
				morph[src*4+2] = delta.z
				morph[src*4+3] += edge + 1
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_CUSTOM0] = morph
	arrays[Mesh.ARRAY_INDEX] = grid.indices
