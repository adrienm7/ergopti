--- tap_hold/engine/writer_start.lua

--- ==============================================================================
--- MODULE: Tap-Hold Writer Start (Linux)
--- DESCRIPTION:
--- Gives the tap-hold writer the files and the engine it serves: the tray's rows
--- write the user's file through it and reload the engine live.
---
--- FEATURES & RATIONALE:
--- 1. A hold that enters the recommended layer creates the configuration folder's
---    layers.toml when it has none, hence the two layer folders.
--- ==============================================================================

--- @param tap_hold table The tap-hold manager.
return function(tap_hold)
	require("tap_hold.engine.writer").init({
		path = tap_hold.user_path(),
		config_path = tap_hold.config_path(),
		reload = tap_hold.reload,
		is_tap_action = tap_hold.is_tap_action,
		canonical_hold = tap_hold.canonical_hold,
		layers = {
			shared_root = require("core.fs.engine.paths").shared_root(),
			config_dir = require("settings.engine.paths").get_config_dir(),
		},
	})
end
