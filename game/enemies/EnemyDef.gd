class_name EnemyDef
extends Resource

## Shared spawn defaults. Keep runtime changes on the unit, never on this resource.
@export_group("Identity")
@export var id: String = ""
@export var display_name: String = ""
@export_enum("grunt", "heavy", "disruptor", "boss", "villain", "ally", "swarm") var role: String = "grunt"
@export var scene: PackedScene
@export_file("*.gltf", "*.glb", "*.fbx", "*.tscn") var model_path: String = ""
@export var visual_scale: float = 1.0

@export_group("Palette")
@export var faction_id: String = ""
@export var primary_color: Color = Color(0.5, 0.5, 0.5)
@export var accent_color: Color = Color(0.0, 0.78, 0.99)
@export var visual_tags: PackedStringArray = PackedStringArray()

@export_group("Combat")
@export var max_hp: float = 60.0
@export var move_speed: float = 5.0
@export var attack_damage: float = 10.0
@export var heavy_damage: float = 20.0
@export var telegraph_time: float = 0.35
@export var stagger_threshold: float = 15.0
@export var rear_damage_mult: float = 1.0
@export var default_adaptivity: float = 0.25
@export var shard_reward: int = 20

@export_group("Behaviour")
@export var abilities: PackedStringArray = PackedStringArray()
@export var state_weights: Dictionary = {
	"chase": 1.0, "attack": 1.0, "block": 0.25, "dodge": 0.25, "retreat": 0.1
}
@export var boss_phase_thresholds: PackedFloat32Array = PackedFloat32Array()
@export var weak_to_mode: String = ""
@export var extra_params: Dictionary = {}

# Strong reference keeps the imported rig resident between waves.
var cached_model: PackedScene
