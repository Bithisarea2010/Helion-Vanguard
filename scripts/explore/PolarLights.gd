class_name PolarLights
extends MeshInstance3D
## Nested magnetic ovals in planet coordinates. Each row is a cut through
## the emitting sheet at a different altitude. The dark hemisphere and
## the observer's atmosphere control visibility independently.
var material := ShaderMaterial.new()

func setup(planet: PlanetDefinition, field: ImageTexture3D, quality: int) -> void:
	name = "AuroralOval"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var frame := PlanetDefinition.tangent_frame(planet.survey_direction.normalized())
	var axis := (frame.y*.768-frame.z*.587-frame.x*.253).normalized()
	var along := frame.y.slide(axis).normalized()
	var across := axis.cross(along)
	var layers := 4
	var resolution := [288,504,720,960,1536][quality] as int
	var vertices := PackedVector3Array()
	var coords := PackedVector2Array()
	var bend := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for sign_y: float in [1.,-1.]:
		for belt in (2 if quality>0 else 1):
			for i in resolution+1:
				var longitude := TAU*float(i)/resolution
				var side := along*cos(longitude)+across*sin(longitude)
				var arc := .581+.032*sin(7.*longitude+.5)+.011*sin(18.*longitude-1.8)
				arc += .007*sin(39.*longitude+2.17)+.006*cos(64.*longitude)
				arc -= .072*belt
				for j in layers:
					var v := float(j)/(layers-1)
					var a := arc-.037*v
					var radial := axis*sign_y*cos(a)+side*sin(a)
					var height := planet.atmosphere_height*(.47+.438*v+.047*belt)
					vertices.append(radial*(planet.radius+height))
					bend.append(-axis*sign_y*sin(a)+side*cos(a))
					coords.append(Vector2(float(i)/resolution,v))
					colors.append(Color(float(belt),.5+.5*sign_y,0.,1.))
					if i==0 or j==0: continue
					var k := vertices.size()-1
					indices.append_array(PackedInt32Array([k-layers-1,k-layers,k,k-layers-1,k,k-1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = bend
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = coords
	arrays[Mesh.ARRAY_INDEX] = indices
	var bands := ArrayMesh.new()
	bands.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh = bands
	extra_cull_margin = 1100.
	material.shader = preload("res://shaders/explore/aurora.gdshader")
	material.set_shader_parameter("field",field)
	material.set_shader_parameter("dry",planet.id=="vesper")
	material_override = material

func illuminate(sun: Vector3, time: float, local: bool, height: float, cover: float, day: float) -> void:
	visible = not local or height>2400. or (day<.98 and height>0.)
	if not visible: return
	var from_below := local and height<3100.
	material.render_priority = (-9 if from_below else -4) if local else -21
	var opacity := 1.
	if from_below: opacity = (1.-.94*day)*(1.-.82*smoothstep(.65,1.,cover))
	material.set_shader_parameter("visibility",opacity)
	material.set_shader_parameter("sun",sun)
	material.set_shader_parameter("seconds",time)
