class_name CloudField
extends RefCounted
## A periodic density texture shared by the GPU ray marcher and the cockpit.
## The CPU only evaluates three trilinear samples at the eye when in the layer.
const FIELD := "res://assets/textures/explore/cumulus.hvvol"
const SIZE := 96
const LOW := 1520.0
const HIGH := 2970.0
const DRIFT := Vector3(.00052,0.,.00023)
var bytes := PackedByteArray()

func _init() -> void:
	bytes = FileAccess.get_file_as_bytes(FIELD)
	assert(bytes.size() == SIZE * SIZE * SIZE * 4, "Missing weather volume")

func texture() -> ImageTexture3D:
	var slices: Array[Image] = []
	var stride := SIZE * SIZE * 4
	for z in SIZE:
		slices.append(Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_RGBA8,bytes.slice(z*stride,(z+1)*stride)))
	var field := ImageTexture3D.new()
	var result := field.create(Image.FORMAT_RGBA8,SIZE,SIZE,SIZE,false,slices)
	if result != OK: push_error("Could not initialise cloud volume " + error_string(result))
	return field

func _texel(x: int,y: int,z: int) -> Vector4:
	var i := (posmod(x,SIZE) + SIZE*(posmod(y,SIZE) + SIZE*posmod(z,SIZE)))*4
	return Vector4(bytes[i],bytes[i+1],bytes[i+2],bytes[i+3]) / 255.

func sample(coord: Vector3) -> Vector4:
	# Pixel centres are half a texel from the start of the repeat interval.
	var p := coord * SIZE - Vector3.ONE*.5
	var cell := Vector3i(p.floor())
	var f := p - p.floor()
	var x := cell.x
	var y := cell.y
	var z := cell.z
	var a := _texel(x,y,z).lerp(_texel(x+1,y,z),f.x)
	var b := _texel(x,y+1,z).lerp(_texel(x+1,y+1,z),f.x)
	var c := _texel(x,y,z+1).lerp(_texel(x+1,y,z+1),f.x)
	var d := _texel(x,y+1,z+1).lerp(_texel(x+1,y+1,z+1),f.x)
	return a.lerp(b,f.y).lerp(c.lerp(d,f.y),f.z)

func density(point: Vector3, radius: float, cover: float, seconds: float) -> float:
	var h := (point.length()-radius-LOW)/(HIGH-LOW)
	if h <= 0. or h >= 1. or cover <= 0.: return 0.
	var drift := DRIFT * seconds
	var base := sample(point.normalized()*3.40+drift)
	var edge := .729 - cover*.333
	var shape := base.x + (base.y-.48)*.122 + (base.w-.5)*.084
	var profile := smoothstep(0.,.115,h)*(1.-smoothstep(.54,1.,h))
	var condensate := shape-edge-.17*(1.-profile)
	# At saturation, a thinner continuous stratus layer lies under the anvils.
	var veil := .38*smoothstep(.86,1.,cover)*(1.-smoothstep(.46,.79,h))
	if condensate <= -.09: return veil*profile
	var wisps := sample(point*.000385+drift*4.+Vector3(base.w*.11,h*.073,0.))
	var band := (wisps.x-.5)*.168+(wisps.z-.5)*.112
	var tufts := sample(point*.00112+drift*11.+Vector3.ONE*wisps.w*.09)
	band += (tufts.y-.5)*.08 + (tufts.w-.5)*.052
	return maxf(veil,smoothstep(-.063,.207,condensate+band))*profile
