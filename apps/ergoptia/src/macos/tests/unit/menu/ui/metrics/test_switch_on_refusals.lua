--- tests/unit/menu/ui/metrics/test_switch_on_refusals.lua

--- ==============================================================================
--- MODULE: Metrics Switch Refused Or Interrupted
--- DESCRIPTION:
--- What is saved, running and ticked when the engine refuses to start, when a
--- readout cannot be loaded, and when the switch moves again before the start
--- it asked for could run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Menu = require("tests.support.metrics.opened_metrics_menu")

local READOUTS = { "metrics.ui.wpm.menubar", "metrics.ui.wpm.widget" }

local function off_state(overrides)
	local state = { keystats_enabled = false, keystats_menubar_wpm = true, keystats_float_wpm = true }
	for key, value in pairs(overrides or {}) do state[key] = value end
	return state
end

--- How often a call was made.
local function count(world, name)
	local found = 0
	for _, call in ipairs(world.calls) do if call[1] == name then found = found + 1 end end
	return found
end

--- Makes modules impossible to load while the body runs.
local function without(names, body)
	local before = {}
	for _, name in ipairs(names) do
		before[name] = package.preload[name]
		package.loaded[name] = nil
		package.preload[name] = function() error("cannot load " .. name) end
	end
	local ok, failure = xpcall(body, debug.traceback)
	for _, name in ipairs(names) do package.preload[name] = before[name] end
	if not ok then error(failure, 0) end
end

helpers.describe("Metrics switch: the engine refuses to start", function()
	helpers.it("saves Metrics as off again, whatever the engine answered", function()
		for name, start in pairs({ refuses = function() return false end, silent = function() end,
			raises = function() error("no watcher") end }) do
			local saved, world_state = {}, nil
			Menu.opened({ state = off_state(), ctx = { save_prefs = function()
				saved[#saved + 1] = world_state.keystats_enabled
				return true
			end } }, function(world, errors)
				world_state, world.engine.start = world.state, start
				helpers.assert_eq(world.commands.metrics_toggle(), false, name)
				helpers.assert_eq(saved, { true, false }, name .. ": the last value saved is off")
				helpers.assert_eq(world.state.keystats_enabled, false, name)
				helpers.assert_eq(world.updates, 1, name)
				helpers.assert_eq(errors, { "Metrics activation was rejected; disabled rollback persisted=true." }, name)
			end)
		end
	end)

	helpers.it("stays off in the menu when that save is refused and puts the saved settings back", function()
		local world_state, saves = nil, 0
		Menu.opened({ state = off_state(), ctx = { save_prefs = function()
			saves = saves + 1
			if saves == 1 then return true end
			-- A refused save restores the last acknowledged settings in place.
			world_state.keystats_enabled = true
			return false
		end } }, function(world, errors)
			world_state = world.state
			world.answers["engine.start"] = false
			helpers.assert_eq(world.commands.metrics_toggle(), false)
			helpers.assert_eq(world.state.keystats_enabled, false, "no tick while nothing is collected")
			helpers.assert_eq(errors, { "Metrics activation was rejected; disabled rollback persisted=false." })
		end)
	end)

	helpers.it("has no readout to stop when none could be loaded", function()
		Menu.opened({ state = off_state() }, function(world, errors)
			without(READOUTS, function()
				world.answers["engine.start"] = false
				helpers.assert_eq(world.commands.metrics_toggle(), false)
				helpers.assert_eq(#errors, 1, table.concat(errors, " | "))
				helpers.assert_eq(world.updates, 1)
			end)
		end)
	end)
end)

helpers.describe("Metrics switch: a readout that cannot be loaded", function()
	helpers.it("collects anyway, and unchecks the readouts that cannot be shown", function()
		Menu.opened({ state = off_state() }, function(world, errors)
			without(READOUTS, function()
				helpers.assert_eq(world.commands.metrics_toggle(), false)
				helpers.assert_eq({ world.state.keystats_enabled, world.state.keystats_menubar_wpm,
					world.state.keystats_float_wpm }, { true, false, false })
				helpers.assert_eq(count(world, "engine.start"), 1)
				local said = table.concat(errors, "\n")
				helpers.assert_contains(said, "WPM menubar start is unavailable.")
				helpers.assert_contains(said, "WPM widget start is unavailable.")
			end)
		end)
	end)

	helpers.it("starts at once with no warning when the engine prepares nothing", function()
		Menu.opened({ state = off_state() }, function(world)
			local warnings = Menu.lines_of("warn")
			helpers.assert_eq(world.commands.metrics_toggle(), true)
			helpers.assert_eq(warnings, {})
		end)
	end)
end)

--- Gives the engine a preparation that answers `ready` and keeps its callback.
local function preparing(world, ready)
	local held = {}
	world.engine.prepare_start = function(on_ready)
		held[#held + 1] = on_ready
		if ready == "raises" then error("no read") end
		return ready
	end
	return held
end

helpers.describe("Metrics switch: a start that waits", function()
	helpers.it("ticks Metrics at once and starts nothing yet", function()
		Menu.opened({ state = off_state() }, function(world)
			local held = preparing(world, false)
			local warnings = Menu.lines_of("warn")
			helpers.assert_eq(world.commands.metrics_toggle(), true)
			helpers.assert_eq({ world.updates, count(world, "engine.start") }, { 1, 0 })
			held[1]()
			helpers.assert_eq({ world.updates, count(world, "engine.start") }, { 2, 1 })
			helpers.assert_eq(warnings, {})
		end)
	end)

	helpers.it("collects nothing when Metrics was turned off by another setting meanwhile", function()
		Menu.opened({ state = off_state() }, function(world)
			local held = preparing(world, false)
			world.commands.metrics_toggle()
			world.state.keystats_enabled = false
			held[1]()
			helpers.assert_eq({ count(world, "engine.start"), count(world, "menubar.start"),
				count(world, "widget.start") }, { 0, 0, 0 })
		end)
	end)

	helpers.it("stays canceled once switched off, even if another owner turned Metrics on again", function()
		Menu.opened({ state = off_state() }, function(world)
			local held = preparing(world, false)
			world.commands.metrics_toggle()
			helpers.assert_eq(world.commands.metrics_toggle(), true)
			world.state.keystats_enabled = true
			held[1]()
			helpers.assert_eq(count(world, "engine.start"), 0)
		end)
	end)

	helpers.it("only the last of two switches on starts the engine", function()
		Menu.opened({ state = off_state() }, function(world)
			local held = preparing(world, false)
			for _ = 1, 3 do world.commands.metrics_toggle() end
			held[1]()
			helpers.assert_eq(count(world, "engine.start"), 0)
			held[2]()
			helpers.assert_eq(count(world, "engine.start"), 1)
		end)
	end)

	helpers.it("never starts twice when a settled preparation answers again", function()
		for _, ready in ipairs({ true, "raises" }) do
			Menu.opened({ state = off_state() }, function(world)
				local held = preparing(world, ready)
				local warnings = Menu.lines_of("warn")
				helpers.assert_eq(world.commands.metrics_toggle(), true)
				held[1]()
				helpers.assert_eq(count(world, "engine.start"), 1, tostring(ready))
				helpers.assert_eq(#warnings, ready == "raises" and 1 or 0, "only a preparation that raised is reported")
			end)
		end
	end)
end)
