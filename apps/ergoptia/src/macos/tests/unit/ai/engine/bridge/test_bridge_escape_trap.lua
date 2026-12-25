--- tests/unit/ai/engine/bridge/test_bridge_escape_trap.lua

--- ==============================================================================
--- MODULE: Bridge Escape Trap Tests
--- DESCRIPTION:
--- The native ownership of the persistent eventtap that takes Escape while a
--- tooltip shows: a tap is published only when Quartz says it runs, and a tap
--- that may still run is never forgotten. What it does with each key is in
--- test_bridge_escape_press.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.bridge_interaction_fixture").with_world

--- Installs an eventtap constructor whose taps follow a behaviour table.
--- @param world table
--- @param behaviour table Overrides of start, stop and isEnabled; false removes one.
--- @return table taps Every tap built, oldest first.
local function install_taps(world, behaviour)
	local taps = {}
	world.hs.eventtap.new = function(types, callback)
		local tap = { types = types, callback = callback, enabled = false, starts = 0, stops = 0 }
		tap.start = function(self) self.starts = self.starts + 1; self.enabled = true; return self end
		tap.stop = function(self) self.stops = self.stops + 1; self.enabled = false; return self end
		tap.isEnabled = function(self) return self.enabled end
		for name, override in pairs(behaviour or {}) do tap[name] = override or nil end
		taps[#taps + 1] = tap
		return tap
	end
	return taps
end

--- A native userdata answering like a tap, as Hammerspoon returns.
local function userdata_tap()
	local state = { enabled = false, starts = 0, stops = 0 }
	local handle = io.tmpfile()
	handle:close()
	debug.setmetatable(handle, { __index = {
		start = function() state.starts = state.starts + 1; state.enabled = true end,
		stop = function() state.stops = state.stops + 1; state.enabled = false end,
		isEnabled = function() return state.enabled end,
	} })
	return handle, state
end

helpers.describe("AI bridge escape trap: arming", function()
	helpers.it("one tap watches key presses, and later tooltips reuse it", function()
		with_world(function(world)
			local taps = install_taps(world)
			helpers.assert_eq(world.show_tooltip(), true)
			helpers.assert_eq(#taps, 1)
			helpers.assert_eq(taps[1].types, { world.hs.eventtap.event.types.keyDown })
			helpers.assert_eq(taps[1].enabled, true)
			helpers.assert_eq(world.logged("debug"), { "Escape trap armed (persistent)." })
			helpers.assert_eq(world.show_tooltip(), true)
			helpers.assert_eq(#taps, 1, "a tap per tooltip would overrun the HID callback budget")
			helpers.assert_eq(taps[1].starts, 1, "a running tap is not started again")
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("a native userdata tap is started, restarted and stopped like a table", function()
		with_world(function(world)
			local handle, state = userdata_tap()
			local built = 0
			world.hs.eventtap.new = function() built = built + 1; return handle end
			helpers.assert_eq(world.show_tooltip(), true)
			helpers.assert_eq(state.starts, 1)
			state.enabled = false
			helpers.assert_eq(world.show_tooltip(), true)
			helpers.assert_eq({ built, state.starts }, { 1, 2 })
			helpers.assert_eq(world.bridge.stop(), true)
			helpers.assert_eq({ state.stops, state.enabled }, { 1, false })
		end)
	end)

	helpers.it("a userdata candidate that refuses to start is stopped and dropped", function()
		with_world(function(world)
			local handle, state = userdata_tap()
			getmetatable(handle).__index.start = function() error("refused") end
			local built = 0
			world.hs.eventtap.new = function() built = built + 1; return handle end
			helpers.assert_eq(world.show_tooltip(), false)
			helpers.assert_eq(state.stops, 1)
			world.show_tooltip()
			helpers.assert_eq(built, 2, "a candidate proven stopped is not kept")
		end)
	end)

	for name, constructor in pairs({
		["a constructor that raises"] = function() error("no accessibility") end,
		["a constructor that returns nothing"] = function() return nil end,
		["a constructor that returns a value of another type"] = function() return "tap" end,
	}) do
		helpers.it(name .. " publishes no trap and the next tooltip tries again", function()
			with_world(function(world)
				world.hs.eventtap.new = constructor
				helpers.assert_eq(world.show_tooltip(), false)
				world.assert_logged("error", "Escape trap creation did not commit: ")
				local taps = install_taps(world)
				helpers.assert_eq(world.show_tooltip(), true)
				helpers.assert_eq(#taps, 1)
			end)
		end)
	end
end)

helpers.describe("AI bridge escape trap: a candidate that does not start", function()
	helpers.it("the reason of a failed creation is logged", function()
		with_world(function(world)
			world.hs.eventtap.new = function() error("no accessibility") end
			world.show_tooltip()
			world.assert_logged("error", "no accessibility")
		end)
	end)

	local refused_starts = {
		{ name = "raises", behaviour = { start = function() error("tap refused") end }, reason = "tap refused" },
		{ name = "leaves the tap disabled", behaviour = { start = function() end }, reason = "eventtap remained disabled" },
		{ name = "does not exist", behaviour = { start = false }, reason = "eventtap start() is unavailable" },
	}
	for _, case in ipairs(refused_starts) do
		helpers.it("a start that " .. case.name .. " is reported, stopped and forgotten", function()
			with_world(function(world)
				local taps = install_taps(world, case.behaviour)
				helpers.assert_eq(world.show_tooltip(), false)
				world.assert_logged("error", "Escape trap start did not commit: ")
				world.assert_logged("error", case.reason)
				helpers.assert_eq(taps[1].stops, 1, "the candidate must be stopped")
				helpers.assert_eq(world.bridge.stop(), true)
				helpers.assert_eq(taps[1].stops, 1, "a stopped candidate is not owned")
				world.show_tooltip()
				helpers.assert_eq(#taps, 2, "the next tooltip builds a new tap")
			end)
		end)
	end

	helpers.it("a candidate whose state cannot be read is reported with that reason", function()
		with_world(function(world)
			install_taps(world, { isEnabled = function() error("state unreadable") end })
			helpers.assert_eq(world.show_tooltip(), false)
			world.assert_logged("error", "state unreadable")
		end)
	end)

	local unproven_stops = {
		{ name = "stop raises", behaviour = { stop = function(self) self.enabled = false; error("stop refused") end } },
		{ name = "stop leaves it enabled", behaviour = { stop = function(self) self.enabled = true end } },
		{ name = "it has no stop", behaviour = { stop = false } },
	}
	for _, case in ipairs(unproven_stops) do
		helpers.it("a failed candidate is kept for a later stop when " .. case.name, function()
			with_world(function(world)
				local behaviour = { start = function() error("tap refused") end }
				for key, value in pairs(case.behaviour) do behaviour[key] = value end
				local taps = install_taps(world, behaviour)
				helpers.assert_eq(world.show_tooltip(), false)
				-- The system lets go of it: the teardown must still hold the handle.
				local stopped = 0
				taps[1].stop = function(self) stopped = stopped + 1; self.enabled = false end
				helpers.assert_eq(world.bridge.stop(), true)
				helpers.assert_eq(stopped, 1, "a tap that may still run must stay reachable")
			end)
		end)
	end
end)

helpers.describe("AI bridge escape trap: a tap already owned", function()
	helpers.it("a tap macOS disabled is started again, not replaced", function()
		with_world(function(world)
			local taps = install_taps(world)
			world.show_tooltip()
			taps[1].enabled = false
			world.clear()
			helpers.assert_eq(world.show_tooltip(), true)
			helpers.assert_eq({ #taps, taps[1].starts, taps[1].enabled }, { 1, 2, true })
			helpers.assert_eq(world.logged("debug"), { "Escape trap re-armed after a disabled state." })
		end)
	end)

	helpers.it("a restart macOS refuses is reported and keeps the handle", function()
		with_world(function(world)
			local taps = install_taps(world)
			world.show_tooltip()
			taps[1].enabled = false
			taps[1].start = function() error("restart refused") end
			world.clear()
			helpers.assert_eq(world.show_tooltip(), false)
			world.assert_logged("error", "Escape trap restart did not commit: ")
			world.assert_logged("error", "restart refused")
			helpers.assert_eq(#taps, 1)
			helpers.assert_eq(world.bridge.stop(), true)
			helpers.assert_eq(taps[1].stops, 1)
		end)
	end)

	helpers.it("a trap whose state is unreadable is neither trusted nor restarted", function()
		with_world(function(world)
			local taps = install_taps(world)
			world.show_tooltip()
			taps[1].isEnabled = function() return "maybe" end
			world.clear()
			helpers.assert_eq(world.show_tooltip(), false)
			world.assert_logged("error",
				"Escape trap state is unreadable; ownership not published: eventtap isEnabled() returned maybe")
			helpers.assert_eq({ #taps, taps[1].starts }, { 1, 1 })
		end)
	end)
end)

helpers.describe("AI bridge escape trap: stopping", function()
	helpers.it("stops the tap once, then holds nothing", function()
		with_world(function(world)
			local taps = install_taps(world)
			world.show_tooltip()
			world.clear()
			helpers.assert_eq(world.bridge.stop(), true)
			helpers.assert_eq(world.logged("debug"), { "Escape trap stopped." })
			helpers.assert_eq(world.bridge.stop(), true)
			helpers.assert_eq(taps[1].stops, 1)
			world.show_tooltip()
			helpers.assert_eq(#taps, 2, "a stopped trap is replaced by the next tooltip")
		end)
	end)

	local refusals = {
		{ name = "has no stop", method = "stop", value = nil,
			reason = "Escape trap stop() is unavailable; handle retained for retry." },
		{ name = "raises", method = "stop", value = function() error("stop refused") end,
			reason = "Escape trap stop raised; handle retained for retry: " },
		{ name = "stays enabled", method = "stop", value = function() end,
			reason = "Escape trap stop did not commit; handle retained for retry: isEnabled=true" },
		{ name = "cannot be read", method = "isEnabled", value = function() error("state unreadable") end,
			reason = "Escape trap stop did not commit; handle retained for retry: " },
	}
	for _, case in ipairs(refusals) do
		helpers.it("a trap that " .. case.name .. " is reported and kept for a retry", function()
			with_world(function(world)
				local taps = install_taps(world)
				world.show_tooltip()
				world.clear()
				local healthy = taps[1][case.method]
				taps[1][case.method] = case.value
				helpers.assert_eq(world.bridge.stop(), false)
				world.assert_logged("error", case.reason)
				taps[1][case.method] = healthy
				local stops = taps[1].stops
				helpers.assert_eq(world.bridge.stop(), true)
				helpers.assert_eq(taps[1].stops, stops + 1, "the retry must reach the same tap")
			end)
		end)
	end

	helpers.it("the native reason of a refused stop is logged", function()
		with_world(function(world)
			local taps = install_taps(world)
			world.show_tooltip()
			world.clear()
			taps[1].stop = function() error("stop refused") end
			world.bridge.stop()
			world.assert_logged("error", "stop refused")
			world.clear()
			taps[1].stop = function() end
			taps[1].isEnabled = function() error("state unreadable") end
			world.bridge.stop()
			world.assert_logged("error", "state unreadable")
		end)
	end)
end)
