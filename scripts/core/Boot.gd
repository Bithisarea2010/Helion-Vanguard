extends Node
## Boot: apply settings then hand off to the main menu.

func _ready() -> void:
	# when launched with `-- --mission=x` (automated testing) Game already queued the battle
	for arg in OS.get_cmdline_user_args():
		if arg == "--explore":
			var options := {}
			for choice in OS.get_cmdline_user_args():
				var value := choice.get_slice("=",1)
				if choice.begins_with("--world="): options.destination = ["elysian","vesper","selene"].find(value.to_lower())
				if choice == "--descent": options.autodescent = true
				if choice.begins_with("--weather="): options.weather = value.to_int()
				if choice.begins_with("--ship="): options.ship = value
				if choice.begins_with("--cinematics="): options.cinematics = value.to_int()
				if choice.begins_with("--day="): options.time_of_day = fposmod(value.to_float(),1.)
			Game.start_explore.call_deferred(options)
			return
		if arg.begins_with("--mission="):
			return
	SceneFlow.transition_to.call_deferred("res://scenes/MainMenu.tscn", {
		"kind": "boot",
		"eyebrow": "HELION COMMAND  //  COLD START",
		"title": "VANGUARD SYSTEMS",
		"subtitle": "Establishing a secure flight-deck link",
		"detail": "Synchronising navigation, rendering and tactical services",
	})
