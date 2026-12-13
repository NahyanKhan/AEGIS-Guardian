class_name FactionMaterials
extends RefCounted

# Body value and panel contrast supplement hue for red/green colour blindness.
const PALETTES := {
	"aegis": ["152d49", "00C7FD"],
	"vanguard": ["353238", "FF3B30"],
	"titan": ["505953", "76B900"],
	"orchard": ["e4e9ee", "E5F2FF"],
	"legacy": ["bccbd6", "00C7FD", "FFB800"],
	"overmind": ["100d19", "B026FF"],
	"drone": ["656b72", "FFAA00"],
	"saboteur": ["464b51", "FFAA00"],
}
static var _cache: Dictionary = {}


static func _material(hex: String, glow: bool) -> StandardMaterial3D:
	var key := hex + str(glow)
	if not _cache.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(hex)
		mat.metallic = 0.15 if glow or hex == "e4e9ee" else 0.55
		mat.roughness = 0.62 if hex == "e4e9ee" else 0.4
		mat.emission_enabled = glow
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = 2.0
		_cache[key] = mat
	return _cache[key]


static func apply_faction(root: Node, faction_id: String) -> void:
	var colors: Array = PALETTES.get(faction_id, PALETTES.aegis)
	var body := _material(colors[0], false)
	var accent := _material(colors[1], true)
	var core := _material(colors.back(), true)
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh:
			continue
		for i in part.mesh.get_surface_count():
			var original := part.mesh.surface_get_material(i)
			var slot := original.resource_name if original else "Main"
			var mat := body
			if slot == "Accent" or (part.name == &"Torso2" and slot == "Grey"):
				mat = core
			elif slot == "Eye" or (part.name == &"Head2" and slot == "Grey"):
				mat = accent
			elif slot in ["Black", "Grey", "LightGrey"]:
				mat = original
			part.set_surface_override_material(i, mat)
