--- tests/support/hotstrings/game_chat_look_world.lua

--- ==============================================================================
--- MODULE: Game Chat Look World
--- DESCRIPTION:
--- Runs the chat looks over fake ports and a recording logger: a manual timer
--- queue and clock, a window, a frame, a capture and a match the case scripts,
--- the last two answering at once or when the case delivers them.
--- ==============================================================================

local Recorder = require("tests.support.hotstrings.log_recorder")

local M = {}

local MODULE = "hotstrings.engine.expander.game_chat_look"

M.FRAME = { x = 100, y = 50, width = 1600, height = 1000 }
M.LIMITS = { budget_ms = 60, max_interval_ms = 2000, grace_ms = 800, confirmations = 2, max_region_px = 200000 }

--- A reference of the chat box, with the given fields replaced.
function M.reference(fields)
	local ref = { image = "game.png", x = 0.125, y = 0.75, width = 0.5, height = 0.05 }
	for key, value in pairs(fields or {}) do ref[key] = value end
	return ref
end

--- Answers the capture and the match at once, or keeps them for the case.
local function screen_ports(world)
	return {
		capture = function(_, part, callback)
			world.parts[#world.parts + 1] = part
			world.now = world.now + world.cost
			local function deliver()
				if world.blind then return callback(nil, world.capture_reason) end
				callback({ width = part.width, height = part.height, display_scale = 1 })
			end
			if world.hold_capture then world.held_capture = deliver else deliver() end
		end,
		match = function(_, template, callback)
			world.matches[#world.matches + 1] = template
			local seen = world.seen
			local function deliver() callback(seen and { x = 1, y = 1 } or nil) end
			if world.hold_match then world.held_match = deliver else deliver() end
		end,
	}
end

--- The ports of a look loop, every one reading the world when it is called.
local function ports_of(world)
	local ports = screen_ports(world)
	ports.settings = function()
		if world.settings_error then error(world.settings_error, 0) end
		return { apps = world.apps, interval_ms = world.interval }
	end
	ports.limits = function() return world.limits end
	ports.state = function() return world.state end
	ports.now_ms = function() return world.now end
	ports.after = function(ms, callback)
		local timer = { ms = ms, callback = callback, stopped = false }
		world.timers[#world.timers + 1] = timer
		return { stop = function() timer.stopped = true end }
	end
	ports.window = function()
		world.windows = world.windows + 1
		if world.no_window then return nil, world.window_reason end
		return 42
	end
	ports.frame = function()
		if world.no_frame then return nil, world.frame_reason end
		return M.FRAME
	end
	ports.template = function()
		if world.no_template then return nil, world.template_reason end
		return { width = 10, height = 2 }
	end
	ports.threshold = function() return 0.92 end
	ports.visible = function(visible) world.visible[#world.visible + 1] = tostring(visible) end
	return ports
end

--- Fires the last armed timer after its delay; returns the delay.
function M.tick(world)
	local timer = world.timers[#world.timers]
	assert(timer and not timer.stopped, "no armed look")
	world.now = world.now + timer.ms
	timer.stopped = true
	timer.callback()
	return timer.ms
end

--- The number of timers still waiting to fire.
function M.armed(world)
	local count = 0
	for _, timer in ipairs(world.timers) do
		if not timer.stopped then count = count + 1 end
	end
	return count
end

--- Runs `body(look, world, said)` over a fresh loop. `said()` is every line the
--- module logged, debug lines included.
--- @param fields table|nil World fields replacing the defaults.
function M.run(fields, body)
	Recorder.run(function(said)
		local debugged = {}
		package.loaded["core.logger.engine.shim"].debug = function(source, format, ...)
			debugged[#debugged + 1] = "debug " .. source .. " " .. format:format(...)
		end
		package.loaded[MODULE] = nil
		local Look = require(MODULE)
		package.loaded[MODULE] = nil
		local world = { now = 0, timers = {}, state = "game", cost = 10, interval = 200, limits = M.LIMITS,
			apps = { ["game.exe"] = M.reference() }, parts = {}, matches = {}, visible = {}, windows = 0 }
		for key, value in pairs(fields or {}) do world[key] = value end
		body(Look.new(ports_of(world)), world, function() return said() .. "\n" .. table.concat(debugged, "\n") end)
	end)
end

--- The module and a complete set of ports, to build refused loops.
function M.parts()
	return require(MODULE), ports_of({})
end

return M
