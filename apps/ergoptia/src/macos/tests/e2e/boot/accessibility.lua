--- tests/e2e/boot/accessibility.lua

--- ==============================================================================
--- MODULE: Accessibility Permission of the E2E Mac
--- DESCRIPTION:
--- Models what macOS does with the Accessibility permission, and drives the
--- booted driver through it: missing at start, granted, removed while the app
--- runs, granted again (boot-without-accessibility).
---
--- FEATURES & RATIONALE:
--- 1. As macOS does: an untrusted process gets an event tap whose start enables
---    nothing, without an error.
--- 2. The whole driver, not a module: one tap owner that refuses its start used
---    to roll back the boot, so only a real boot proves that none does.
--- ==============================================================================

local M = {}

local _trusted = true

--- Sets the permission the user gave.
--- @param trusted boolean
function M.set(trusted)
	_trusted = trusted
end

--- Installs the permission on the native API double.
--- @param hs table The hs stub.
--- @param trusted boolean The permission at launch.
function M.install(hs, trusted)
	_trusted = trusted
	hs.accessibilityState = function() return _trusted end
	local new_tap = hs.eventtap.new
	hs.eventtap.new = function(types, callback)
		local tap = new_tap(types, callback)
		local start = tap.start
		tap.start = function(self)
			if _trusted then return start(self) end
			tap.refused_starts = (tap.refused_starts or 0) + 1
			return self
		end
		return tap
	end
end

--- Counts the taps macOS runs, and the starts it silently refused.
--- @param hs table
--- @return integer live, integer refused
local function taps(hs)
	local live, refused = 0, 0
	for _, tap in ipairs(hs.eventtap.__taps) do
		if tap.enabled then live = live + 1 end
		refused = refused + (tap.refused_starts or 0)
	end
	return live, refused
end

--- Counts the events of the deployed remap rules that only the event taps can
--- hear: the navigation layer's F20 and F19 and the script chords' keys.
--- @return integer count
local function signal_rules()
	local path = require("tests.e2e.boot.installed_runtime").config_file(os.getenv("HOME"))
	local file = assert(io.open(path, "rb"), "no karabiner.json is deployed")
	local rules = file:read("*a")
	file:close()
	local count = 0
	for _, key in ipairs({ "f19", "f20" }) do
		for _ in rules:gmatch('"key_code"%s*:%s*"' .. key .. '"') do count = count + 1 end
	end
	return count
end

--- Whether the drawn tray offers the steps that grant the permission.
--- @param world table
--- @return boolean
local function names_permission(world)
	local label = require("core.i18n.engine.i18n").get("menu.accessibility.missing")
	return world.find_row(world.menu_items(), { label }) ~= nil
end

--- Removes and grants the permission of the running driver, recording what its
--- taps, its rules' reader and its menu did.
--- @param world table The E2E world.
--- @param hs table
--- @param idle function Advances the virtual clock.
function M.exercise(world, hs, idle)
	local function fact(key, value) world.record("FACT", key .. "=" .. tostring(value)) end
	local live, refused = taps(hs)
	fact("missing_live_taps", live)
	fact("missing_refused_starts", refused)
	fact("missing_menu_names_it", names_permission(world))
	fact("missing_remap_on", require("keyboard.engine").get_enabled())
	-- A refused start used to turn the saved switches off for the session.
	fact("missing_features_on", require("hotstrings.engine.expander").tap_states().started
		and require("shortcuts.engine").is_bindings_started()
		and require("gestures.engine").is_enabled()
		and require("metrics.engine").is_running())
	fact("missing_signal_rules", signal_rules())

	M.set(true)
	idle(3)
	local granted_live
	granted_live, refused = taps(hs)
	-- The four keymap taps, script control and the CapsWord watcher at least.
	fact("granted_taps_run", granted_live >= 6)
	fact("granted_refused_starts", refused)
	fact("granted_menu_names_it", names_permission(world))
	fact("granted_signal_rules", signal_rules() > 0)
	fact("granted_key_reaches_taps", world.keyboard_event(hs, 0, "a", true) > 0)

	M.set(false)
	idle(3)
	fact("removed_live_taps", (taps(hs)))
	fact("removed_menu_names_it", names_permission(world))

	M.set(true)
	idle(3)
	fact("granted_again_same_taps", (taps(hs)) == granted_live)
	fact("native_reloads_seen", world.native_reloads)
end

return M
