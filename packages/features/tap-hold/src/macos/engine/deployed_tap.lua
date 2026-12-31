--- tap_hold/engine/deployed_tap.lua

--- ==============================================================================
--- MODULE: Deployed Tap (macOS)
--- DESCRIPTION:
--- The tap Karabiner was given for a key and how long it may last, as the copy
--- watch asks it. The remap engine and the generator come from the caller at each
--- question: neither is loaded for a keymap that never watches a copy.
--- ==============================================================================

--- @param owners function fn() -> keyboard.engine, keyboard.engine.runtime.generator;
---   nil in a session whose remap engine could not load: it is read there, never
---   required, since requiring it again raised at each watched copy.
--- @return function config fn(key_id) -> string|nil action, number|nil timeout_ms: nil
---   while the tap-holds are off or absent; the timeout Karabiner was given, the lone tap
---   window when it applies (Generator.last_tap_timeouts), else the key's delay.
return function(owners)
	return function(key_id)
		local remap, generator = owners()
		if remap == nil or remap.get_tap_holds_enabled() ~= true then return nil, nil end
		local deployed = generator.last_tap_timeouts() or {}
		return remap.get_tap_action(key_id),
			deployed[key_id] or remap.get_tap_timeout(key_id) or remap.get_tap_hold_timeout()
	end
end
