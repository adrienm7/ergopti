--- tap_hold/engine/deployed_tap.lua

--- ==============================================================================
--- MODULE: Deployed Tap (macOS)
--- DESCRIPTION:
--- The tap Karabiner was given for a key and how long it may last, as the copy
--- watch asks it. The remap engine and the generator are passed in, since the
--- caller loads them only when it asks.
--- ==============================================================================

--- @param remap table keyboard.engine.
--- @param generator table keyboard.engine.runtime.generator.
--- @param key_id string
--- @return string|nil action nil while the tap-holds are off.
--- @return number|nil timeout_ms The timeout Karabiner was given, the lone tap
---   window when it applies (Generator.last_tap_timeouts), else the key's delay.
return function(remap, generator, key_id)
	if remap.get_tap_holds_enabled() ~= true then return nil, nil end
	local deployed = generator.last_tap_timeouts() or {}
	return remap.get_tap_action(key_id),
		deployed[key_id] or remap.get_tap_timeout(key_id) or remap.get_tap_hold_timeout()
end
