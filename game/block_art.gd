extends RefCounted
## Meshes, materials and stone colours for the tower's cubes, chips and dust,
## shared by the tower view and the two effects it plays (#235): the
## line-clear burst (game/clear_burst.gd) and the loss crumble
## (game/tower_crumble.gd).
##
## Everything here is static and holds no state; each caller keeps the meshes
## and materials it builds.

const Palette := preload("res://game/palette.gd")

## Cubes fill most of their 1-unit cell, leaving a thin gap between blocks.
const CUBE_SIZE := 0.97
## Light grey stone (#22), one material for every placed cube. Lit, it lands
## near the designs' #ECE7DD tops and #B7AD9D / #D3CABB sides; the shader adds
## the bevel and chipped corners.
const BLOCK_COLOR := Palette.BLOCK_COLOR
const EDGE_COLOR := Palette.CUBE_EDGE


## A MultiMesh of `mesh`, or of cubes `size` wide when no mesh is given.
static func multimesh(colors := false, size := CUBE_SIZE, mesh: Mesh = null) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	if mesh == null:
		var box := BoxMesh.new()
		box.size = Vector3.ONE * size
		mesh = box
	mm.mesh = mesh
	return mm


## One of the cube shaders, set up for cubes this size.
static func block_material(shader: Shader, face: Color, edge: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("face_color", face)
	m.set_shader_parameter("edge_color", edge)
	m.set_shader_parameter("half_size", CUBE_SIZE * 0.5)
	return m


## A plain material: alpha-blended, unshaded, or vertex-coloured on request.
static func material(
	color: Color, transparent := false, unshaded := false, vertex_colors := false
) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if transparent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if vertex_colors:
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
	return m


## Lit stone, tinted per piece: the chips a clear throws and the rubble a
## crumble leaves.
static func chip_material() -> StandardMaterial3D:
	return material(Color.WHITE, false, false, true)


## Soft round puff, tinted and faded per instance.
static func dust_material() -> StandardMaterial3D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1, 1, 1, 0))
	var puff := GradientTexture2D.new()
	puff.gradient = gradient
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(0.5, 0.0)
	puff.width = 64
	puff.height = 64
	var m := material(Color.WHITE, true, true, true)
	m.albedo_texture = puff
	return m


## Keeps `node` out of the sun's shadow map and returns it (#236).
static func no_shadows(node: GeometryInstance3D) -> GeometryInstance3D:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## The block colour, darkened or lightened by a random factor in `lo`..`hi`,
## so no two chips are quite the same stone.
static func stone(rng: RandomNumberGenerator, lo: float, hi: float) -> Color:
	var shade := rng.randf_range(lo, hi)
	return Color(BLOCK_COLOR.r * shade, BLOCK_COLOR.g * shade, BLOCK_COLOR.b * shade)
