--- tests/unit/menu/ui/metrics/test_readout_refusals.lua

--- ==============================================================================
--- MODULE: Speed Readouts, Refused Clicks
--- DESCRIPTION:
--- What the speed readouts show and report when a click is refused, when a
--- capability is missing, or when a pause cannot be read. The report names the
--- readout it is about.
--- ==============================================================================

local helpers = require("tests.helpers")
local Menu = require("tests.support.metrics.opened_metrics_menu")
local opened = Menu.opened

local READOUTS = {
	{ name = "WPM menubar", field = "keystats_menubar_wpm", key = "menubar", show = "wpm_menubar",
		options = { "menubar_colors" } },
	{ name = "WPM widget", field = "keystats_float_wpm", key = "widget", show = "wpm_widget",
		options = { "widget_colors", "include_realtime" } },
}

--- The two reports of a readout that refused to start.
local function start_reports(readout)
	return { readout.name .. " start did not commit: false.",
		readout.name .. " remains disabled after rejected activation; rollback persisted=true." }
end

--- The readout module the menu drives.
local function module_of(readout)
	return package.loaded["metrics.ui.wpm." .. readout.key]
end

local function refused_starts(readout)
	helpers.it("is unchecked and named, whichever click asked for it", function()
		local clicks = { [readout.show] = false }
		for _, option in ipairs(readout.options) do clicks[option] = true end
		for click, shown in pairs(clicks) do
			opened({ state = { [readout.field] = shown } }, function(world, errors)
				world.answers[readout.key .. ".start"] = false
				world.commands[click]()
				helpers.assert_eq(world.state[readout.field], false, click)
				helpers.assert_eq(errors, start_reports(readout), click)
			end)
		end
	end)

	helpers.it("is unchecked and named when the menu is built or Metrics switched on", function()
		opened({}, function(world, errors)
			world.answers[readout.key .. ".start"] = false
			world.state[readout.field] = true
			world.rebuild()
			helpers.assert_eq(world.state[readout.field], false)
			helpers.assert_eq(errors, start_reports(readout))
		end)
		opened({ state = { keystats_enabled = false, [readout.field] = true } }, function(world, errors)
			world.answers[readout.key .. ".start"] = false
			helpers.assert_eq(world.commands.metrics_toggle(), false)
			helpers.assert_eq(errors, start_reports(readout))
		end)
	end)
end

local function refused_saves(readout)
	helpers.it("says why its save failed, and repaints the old tick", function()
		for name, reason in pairs({ raises = "disk full", refuses = "false" }) do
			opened({ ctx = { save_prefs = function()
				if name == "raises" then error("disk full") end
				return false
			end } }, function(world, errors)
				helpers.assert_eq(world.commands[readout.show](), false)
				helpers.assert_eq({ world.state[readout.field], world.updates }, { false, 1 }, name)
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], readout.name .. " toggle preference persistence failed: ")
				helpers.assert_contains(errors[1], reason)
			end)
		end
	end)

	helpers.it("says why it raised, and that its own rollback was not saved", function()
		local saves = 0
		opened({ ctx = { save_prefs = function() saves = saves + 1; return saves == 1 end } }, function(world, errors)
			module_of(readout).start = function() error("no screen") end
			helpers.assert_eq(world.commands[readout.show](), false)
			helpers.assert_contains(errors[1], "no screen")
			helpers.assert_contains(errors[2], readout.name .. " activation rollback preference")
			helpers.assert_contains(errors[3], "rollback persisted=false")
		end)
	end)
end

local function missing_capabilities(readout)
	helpers.it("is unchecked when its module cannot start or stop it", function()
		opened({}, function(world, errors)
			module_of(readout).start = nil
			helpers.assert_eq(world.commands[readout.show](), false)
			helpers.assert_eq(world.state[readout.field], false)
			helpers.assert_eq(errors[1], readout.name .. " start is unavailable.")
		end)
		opened({ state = { [readout.field] = true } }, function(world, errors)
			module_of(readout).stop = nil
			helpers.assert_eq(world.commands[readout.show](), false, "the readout may still run")
			helpers.assert_eq(errors, { readout.name .. " stop is unavailable." })
		end)
	end)

	helpers.it("works without colors of its own", function()
		opened({ state = { [readout.field] = true } }, function(world, errors)
			module_of(readout).set_use_source_colors = nil
			world.rebuild()
			for _, option in ipairs(readout.options) do world.commands[option]() end
			helpers.assert_eq(world.commands[readout.show](), true)
			helpers.assert_eq({ world.state[readout.field], #errors }, { false, 0 })
		end)
	end)

	helpers.it("is named when it does not stop with Metrics", function()
		for _, enabled in ipairs({ true, false }) do
			opened({ state = { keystats_enabled = enabled } }, function(world, errors)
				world.answers["engine.start"], world.answers[readout.key .. ".stop"] = false, false
				helpers.assert_eq(world.commands.metrics_toggle(), false)
				helpers.assert_eq(errors[#errors], readout.name .. " stop did not commit: false.")
			end)
		end
	end)
end

for _, readout in ipairs(READOUTS) do
	helpers.describe("Metrics readout refused: " .. readout.name, function()
		refused_starts(readout)
		refused_saves(readout)
		missing_capabilities(readout)
	end)
end

helpers.describe("Metrics engine or widget without a capability", function()
	helpers.it("reports an engine that did not stop, and one that cannot", function()
		opened({}, function(world, errors)
			world.answers["engine.stop"] = false
			helpers.assert_eq(world.commands.metrics_toggle(), false)
			helpers.assert_eq(errors, { "Metrics is disabled, but native keystats cleanup remains pending." })
		end)
		opened({}, function(world, errors)
			world.engine.stop = nil
			helpers.assert_eq(world.commands.metrics_toggle(), false)
			helpers.assert_eq({ world.state.keystats_enabled, world.saves }, { true, 0 })
			helpers.assert_eq(errors, { "Metrics stop is unavailable; state remains unchanged." })
		end)
	end)

	helpers.it("ignores a place reset the widget does not offer", function()
		opened({ state = { keystats_float_wpm = true } }, function(world, errors)
			package.loaded["metrics.ui.wpm.widget"].reset_position = nil
			world.commands.reset_wpm_position()
			helpers.assert_eq({ #errors, #world.calls }, { 0, 0 })
		end)
	end)
end)

helpers.describe("Metrics menu: a pause that cannot be read", function()
	helpers.it("keeps the readouts stopped and warns once per menu", function()
		local readable = true
		opened({ state = { keystats_menubar_wpm = true, keystats_float_wpm = true }, ctx = { script_control = {
			is_paused = function() if readable then return false end end } } }, function(world)
			local warnings = Menu.lines_of("warn")
			world.rebuild()
			helpers.assert_eq(warnings, {}, "a readable pause is no warning")
			readable, world.calls = false, {}
			world.rebuild()
			world.commands.menubar_colors()
			world.commands.widget_colors()
			helpers.assert_eq(warnings, { "Pause state is unavailable; WPM surfaces remain stopped." })
			for _, call in ipairs(world.calls) do helpers.assert_nil(call[1]:find("start", 1, true), call[1]) end
		end)
	end)
end)
