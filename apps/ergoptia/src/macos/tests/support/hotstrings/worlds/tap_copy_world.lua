--- tests/support/hotstrings/worlds/tap_copy_world.lua

--- ==============================================================================
--- MODULE: Tap Copy World
--- DESCRIPTION:
--- A tap-hold copy watch over scripted ports: event stamps are milliseconds and
--- deferred work runs on w.run().
--- ==============================================================================

local TapCopy = require("hotstrings.engine.expander.tap_copy")

local LEFT_SHIFT, LEFT_CONTROL, LEFT_OPTION, COMMAND, CAPS = 56, 59, 58, 55, 57
local FLAGS = { [56] = "shift", [60] = "shift", [59] = "ctrl", [58] = "alt", [61] = "alt", [55] = "cmd", [54] = "cmd" }
local C_KEY = { flags = { cmd = true }, chars = "c" }

--- Scripted ports: stamps are milliseconds, deferred work runs on `w.run()`.
local function ports(w)
	return {
		change_count = function() return 41 end,
		duration_ms = function(earlier, later)
			if type(earlier) ~= "number" or type(later) ~= "number" then return nil end
			return later - earlier
		end,
		defer = function(_, fn) w.deferred[#w.deferred + 1] = fn return true end,
		event_flags = function(event) return event.flags end,
		event_chars = function(event) return event.chars end,
		key_config = function() return w.tap, w.threshold end,
		tap_wait_ms = function() return w.wait end,
		log = function(level, fmt, ...) w.lines[#w.lines + 1] = level .. " " .. fmt:format(...) end,
		checker = {
			start = function(_, baseline, key_id, current)
				w.checks[#w.checks + 1] = { baseline = baseline, key_id = key_id, current = current }
			end,
			stop = function() w.stopped = w.stopped + 1 end,
		},
	}
end

local function world(changes)
	local w = { deferred = {}, lines = {}, checks = {}, stopped = 0, tap = "copy", threshold = 200, wait = 0 }
	local set = ports(w)
	for name, port in pairs(changes or {}) do set[name] = port end
	w.watch = TapCopy.new(set)
	function w.run()
		while #w.deferred > 0 do table.remove(w.deferred, 1)() end
	end
	function w.down(code, at) w.watch:modifier_edge(code, { [FLAGS[code]] = true }, at) end
	function w.up(code, at) w.watch:modifier_edge(code, {}, at) end
	--- One clean press and release, its deferred wait read at once.
	function w.tap_key(code, at, held)
		w.down(code, at)
		w.up(code, at + (held or 50))
		w.run()
	end
	function w.copy(at, event) w.watch:key_down(event or C_KEY, at, 2) end
	function w.logged(fragment)
		local count = 0
		for _, line in ipairs(w.lines) do
			if line:find(fragment, 1, true) then count = count + 1 end
		end
		return count
	end
	return w
end

return { world = world, C_KEY = C_KEY, LEFT_SHIFT = LEFT_SHIFT, LEFT_CONTROL = LEFT_CONTROL,
	LEFT_OPTION = LEFT_OPTION, COMMAND = COMMAND, CAPS = CAPS }
