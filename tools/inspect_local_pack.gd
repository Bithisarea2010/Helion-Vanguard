extends SceneTree
## Run the matching editor runtime OUTSIDE the checkout with --main-pack /absolute/game.pck and
## --script /absolute/tools/inspect_local_pack.gd -- --defaults.
## Let audio initialize before inspecting and shut down after its first mix.
func _initialize() -> void:
	_inspect.call_deferred()
func _inspect() -> void:
	await create_timer(0.2).timeout
	var game := root.get_node_or_null("Game")
	var audio := root.get_node_or_null("AudioMgr")
	var checks := {
		"game_version_2_0_2": game != null and game.VERSION == "2.0.2",
		"no_mcp_autoload": root.get_node_or_null("MCPRuntimeServer") == null and str(ProjectSettings.get_setting("autoload/MCPRuntimeServer", "")) == "",
		"no_addon_directory": not DirAccess.dir_exists_absolute("res://addons/godot_mcp_toolkit"),
		"no_local_mcp_configuration": not FileAccess.file_exists("res://.mcp.json"),
		"relay_in_pack": ResourceLoader.exists("res://assets/models/helion_relay.glb"),
		"new_audio_bank_loaded": audio != null and audio.has_sound("hv_rail") and audio.has_sound("hv_flight_bed") and audio.has_sound("hv_resupply"),
		"impact_basins": ResourceLoader.exists("res://assets/models/belt_relief.res"),
		"airframe_finish": ResourceLoader.exists("res://assets/textures/hull_finish.png"),
		"storm_field": ResourceLoader.exists("res://assets/textures/shear.png"),
		"cloud_volume": FileAccess.get_file_as_bytes("res://assets/textures/explore/cumulus.hvvol").size() == 96*96*96*4,
		"cabin_and_survey": ResourceLoader.exists("res://assets/models/explore/tycho_cabin.glb") and ResourceLoader.exists("res://assets/models/explore/vanguard_survey.glb"),
		"patrol_wing": ResourceLoader.exists("res://scripts/patrol/RaiderWing.gd"),
		"orbital_combat": ResourceLoader.exists("res://scripts/patrol/FlightPatrol.gd") and ResourceLoader.exists("res://scripts/patrol/FlightGuns.gd"),
		"pilot_dynamics": ResourceLoader.exists("res://scripts/explore/PilotDynamics.gd"),
		"landing_guidance": ResourceLoader.exists("res://scripts/explore/LocalLanding.gd"),
		"flight_hud": ResourceLoader.exists("res://scripts/patrol/CombatDisplay.gd"),
		"enemy_switch": game != null and game.has_signal("enemies_changed") and game.settings.has("enemies"),
		"exploration": ResourceLoader.exists("res://scenes/Explore.tscn"),
		"terrestrial_relief": ResourceLoader.exists("res://assets/textures/explore/elysian_height.res") and ResourceLoader.exists("res://assets/textures/explore/vesper_height.res"),
		"lunar_relief": ResourceLoader.exists("res://assets/textures/explore/selene_height.res"),
		"hangar": ResourceLoader.exists("res://assets/models/explore/meridian_hangar.glb"),
		"observatory": ResourceLoader.exists("res://assets/models/explore/meridian_observatory.glb"),
		"previews": ResourceLoader.exists("res://assets/ui/destinations/selene.jpg") and ResourceLoader.exists("res://assets/ui/destinations/linnet.jpg"),
		"combat_pilot": ResourceLoader.exists("res://assets/models/combat/combat_pilot.glb"),
		"field_suit": ResourceLoader.exists("res://assets/models/explore/pathfinder_suit.glb"),
		"pilot": ResourceLoader.exists("res://assets/models/explore/survey_pilot.glb"),
		"flight_deck": ResourceLoader.exists("res://assets/models/flightdeck_v2.glb"),
		"original_score": ResourceLoader.exists("res://assets/audio/music/menu.wav") and ResourceLoader.exists("res://assets/audio/music/combat.wav"),
		"no_optional_mp3s": audio!=null and audio.background_music_tracks().is_empty(),
		"no_qa_scenes": not ResourceLoader.exists("res://tests/PlanetProbe.tscn"),
		"eight_playable_ships": load("res://scripts/core/ShipDB.gd").SHIPS.size() == 8,
	}
	for airframe in ["capital_carrier","capital_kraken","capital_leviathan","capital_sovereign","capital_talon","capital_warden","base_bastion","turret","enemy_mauler","enemy_jackal","enemy_razor","enemy_widow"]:
		checks[airframe] = ResourceLoader.exists("res://assets/models/%s.glb"%airframe)
	for obsolete in ["asteroid_0","cockpit","ship_vanguard","explore/survey_suit"]:
		checks["no_legacy_"+obsolete] = not ResourceLoader.exists("res://assets/models/%s.glb"%obsolete)
	checks.impact_material = ResourceLoader.exists("res://shaders/impact.gdshader")
	for model in ["echo_array","moonveil","sunfin"]:
		checks[model] = ResourceLoader.exists("res://assets/models/explore/reef/%s.glb"%model)
	checks.reef_tissue = ResourceLoader.exists("res://assets/textures/explore/coral_tissue.res")
	checks.ocean_breakers = ResourceLoader.exists("res://assets/textures/explore/breakers.res")
	checks.shared_cell = ResourceLoader.exists("res://assets/models/explore/survey_cell.glb")
	for id in load("res://scripts/core/ShipDB.gd").SHIPS:
		checks["combat_"+id] = ResourceLoader.exists("res://assets/models/combat/%s.glb"%id)
		checks["survey_"+id] = ResourceLoader.exists("res://assets/models/explore/%s_survey.glb"%id)
		checks["skin_"+id] = ResourceLoader.exists("res://assets/collision/%s_skin.res"%id)
	for cue in load("res://scripts/explore/ExploreAudio.gd").CONTACTS+load("res://scripts/explore/ExploreAudio.gd").BEDS:
		checks["sound_"+cue] = ResourceLoader.exists("res://assets/audio/explore/%s.wav"%cue)
	checks.weather_audio = ResourceLoader.exists("res://assets/audio/explore/thunder.wav")
	print("[PACK] ", JSON.stringify(checks))
	var ok := true
	for value in checks.values():
		ok = ok and bool(value)
	if game:
		game.prepare_shutdown()
	await create_timer(0.2).timeout
	quit(0 if ok else 1)
