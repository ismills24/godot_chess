## Poly Haven surface textures from assets/surfaces/ (tools/scene_builders/download_surfaces.py),
## as shared StandardMaterial3Ds laid in world space (triplanar) at their real size, so boxes
## of any size and angle tile the same way and courses line up across neighbouring faces.
##
## A scene asks for a surface by the average colour it wants, not by a raw multiplier: the
## texture keeps its own variation and is tinted so its average lands on that colour. That lets
## the procedural looks they replace keep their tuned palette.
##
## One material per (surface, colour, scale, roughness) for the whole game: every caller asking
## for the same look gets the same instance, which keeps a scene's materials and draw batches
## down (docs/PERFORMANCE.md, sections 2 and 7).
extends RefCounted

const ROOT := "res://assets/surfaces/"
## Only for surfaces that look the same from any direction (stone, brick, plaster, cobbles,
## bark): planks and beams need their grain to follow the piece, which world-space triplanar
## can't do, so wood keeps the scenes' own shaders.
##
## Metres one texture tile covers, from Poly Haven's dimensions (assets/surfaces/SOURCES.json).
const SIZE := {
	"mossy_stone_wall": 2.0, "dressed_stone": 2.5, "mossy_cobbles": 2.0, "bark": 1.0,
	"red_sandstone": 2.0, "blue_plaster": 2.0, "cream_plaster": 3.0,
	"ochre_plaster": 2.0, "old_plaster": 1.8, "hearth_brick": 2.5, "flagstones": 1.8,
}
## Each albedo's average colour (sRGB, averaged in linear light), measured from the downloads.
const AVERAGE := {
	"mossy_stone_wall": Color(0.322, 0.280, 0.206), "dressed_stone": Color(0.303, 0.259, 0.189),
	"mossy_cobbles": Color(0.478, 0.430, 0.320), "bark": Color(0.380, 0.344, 0.266),
	"red_sandstone": Color(0.556, 0.495, 0.425),
	"blue_plaster": Color(0.531, 0.646, 0.627), "cream_plaster": Color(0.618, 0.549, 0.471),
	"ochre_plaster": Color(0.547, 0.471, 0.302), "old_plaster": Color(0.463, 0.429, 0.366),
	"hearth_brick": Color(0.467, 0.316, 0.218), "flagstones": Color(0.403, 0.338, 0.282),
}

static var _cache := {}


## `surface` tinted so its average colour is `average` (transparent: the texture's own colours),
## tiled at `scale` times its real density, with a constant `roughness`. Backdrop surfaces
## (download_surfaces.py BACKDROP) have no normal map and are left flat.
static func material(surface: String, average := Color.TRANSPARENT, scale := 1.0, roughness := 0.9) -> StandardMaterial3D:
	assert(SIZE.has(surface), "unknown surface " + surface)
	var key := "%s|%s|%.3f|%.3f" % [surface, average.to_html(), scale, roughness]
	if _cache.has(key):
		return _cache[key]
	var made := StandardMaterial3D.new()
	made.albedo_texture = load(ROOT + surface + "/albedo.jpg")
	made.albedo_color = Color.WHITE if average.a == 0.0 else tint_for(surface, average)
	if ResourceLoader.exists(ROOT + surface + "/normal.jpg"):
		made.normal_enabled = true
		made.normal_texture = load(ROOT + surface + "/normal.jpg")
	made.roughness = roughness
	made.uv1_triplanar = true
	made.uv1_world_triplanar = true
	made.uv1_scale = Vector3.ONE * scale / float(SIZE[surface])
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = made
	return made


## The albedo multiplier that moves `surface`'s average to `average`. The multiply happens in
## linear light, so the ratio is taken there and handed back as an sRGB colour.
static func tint_for(surface: String, average: Color) -> Color:
	var have: Color = (AVERAGE[surface] as Color).srgb_to_linear()
	var want := average.srgb_to_linear()
	return Color(want.r / have.r, want.g / have.g, want.b / have.b).linear_to_srgb()
