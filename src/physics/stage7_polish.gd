class_name Stage7Polish
extends "res://src/physics/stage6_careers.gd"
## Root controller for Stage 7: BGS, multi-ship roster, NPC crew, saves, and the final polish pass.

const ShuttleFleetControllerScript := preload("res://src/entities/shuttle_fleet_controller.gd")
const FleetPlayerControllerScript := preload("res://src/entities/fleet_player_controller.gd")
const PolishEffectsScript := preload("res://src/entities/polish_effects.gd")
const ShipAudioScript := preload("res://src/entities/ship_audio.gd")
const DebugMaterialsScript := preload("res://src/physics/debug_materials.gd")

var polish_effects: PolishEffectsScript = null
var ship_audio: ShipAudioScript = null


func _ready() -> void:
	build_stage3()
	build_stage4a()
	build_stage4b()
	build_stage5()
	build_stage6()
	build_stage7()


func _exit_tree() -> void:
	# The palette is shared; leave it as earlier scenes expect.
	DebugMaterialsScript.set_pbr_style(false)


func build_stage7() -> void:
	if polish_effects != null:
		return
	DebugMaterialsScript.set_pbr_style(true)
	terrain_view.enable_polish()
	var fleet := shuttle_controller as ShuttleFleetControllerScript
	fleet.setup_stage7()
	var fleet_player := player as FleetPlayerControllerScript
	fleet_player.setup_stage7(fleet)
	var extra := CareerBuilderScript.build_services(station_grid, CareerBuilderScript.STAGE7_SERVICES)
	for id in extra:
		service_consoles[id] = extra[id]
		var console: Node3D = extra[id]
		console.interacted.connect(
			func(_actor: Node) -> void: fleet_player.open_service(id, console)
		)
	polish_effects = _get_or_create_node("PolishEffects", PolishEffectsScript, self) as PolishEffectsScript
	polish_effects.setup(fleet, get_node("WorldEnvironment") as WorldEnvironment, sun_light)
	ship_audio = _get_or_create_node("ShipAudio", ShipAudioScript, self) as ShipAudioScript
	ship_audio.setup(fleet, station_grid)
