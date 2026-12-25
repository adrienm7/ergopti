--- tests/unit/menu/ui/metrics/test_master_switch_and_exclusions.lua

--- ==============================================================================
--- MODULE: Metrics Master Switch And Excluded Applications
--- DESCRIPTION:
--- Covers what switching Metrics on or off asks, stores and starts, and what
--- the excluded-applications row shows and keeps.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menu = require("tests.support.metrics.metrics_menu_fixture")

local function forget(world)
	world.calls, world.saves, world.updates = {}, 0, 0
end

local OFF = { keystats_enabled = false, keystats_menubar_wpm = true, keystats_float_wpm = true,
	keystats_float_graph = true, keystats_menubar_colors = true, keystats_never_clear = true,
	keystats_disabled_apps = { "a" } }

local ON_CALLS = { "engine.set_options", "engine.set_disabled_apps", "engine.start",
	"menubar.set_use_source_colors true", "widget.set_use_source_colors false", "menubar.start nil",
	"widget.start true" }

--- The calls, with the engine's table arguments left out of the comparison.
local function order(world)
	local lines = {}
	for index, line in ipairs(world.made()) do
		lines[index] = line:match("^engine%.[%a_]+") or line
	end
	return lines
end

local function off_with(overrides)
	local state = {}
	for key, value in pairs(OFF) do state[key] = value end
	for key, value in pairs(overrides or {}) do state[key] = value end
	return state
end

helpers.describe("Metrics menu: switching Metrics on", function()
	helpers.it("warns first and changes nothing when cancelled", function()
		with_menu({ state = off_with() }, function(world)
			forget(world)
			helpers.assert_nil(world.commands.metrics_toggle())
			helpers.assert_eq(world.alert, { "dialog.metrics.security_warning_title",
				"dialog.metrics.security_warning_body", "button.activate", "button.cancel", "warning" })
			helpers.assert_eq(world.state.keystats_enabled, false)
			helpers.assert_eq(world.saves, 0)
			helpers.assert_eq(world.made(), {})
		end)
	end)

	helpers.it("hands the engine its settings, then starts it and the shown readouts", function()
		with_menu({ state = off_with() }, function(world)
			forget(world)
			world.alert_answer = "button.activate"
			helpers.assert_eq(world.commands.metrics_toggle(), true)
			helpers.assert_eq(world.calls[1][2], { never_clear = true })
			helpers.assert_eq(world.calls[2][2], { "a" })
			helpers.assert_eq(order(world), ON_CALLS)
			helpers.assert_eq(world.saves, 1)
			helpers.assert_eq(world.updates, 1)
		end)
	end)

	helpers.it("records hidden or paused readouts without starting them", function()
		for _, options in ipairs({ { state = off_with({ keystats_menubar_wpm = false, keystats_float_wpm = false }) },
			{ state = off_with(), paused = true } }) do
			with_menu(options, function(world)
				forget(world)
				world.alert_answer = "button.activate"
				helpers.assert_eq(world.commands.metrics_toggle(), true)
				for _, line in ipairs(world.made()) do
					helpers.assert_nil(line:find("^menubar%.start "), "the menu bar readout does not start")
					helpers.assert_nil(line:find("^widget%.start "), "the widget does not start")
				end
			end)
		end
	end)

	helpers.it("unticks a readout that refuses to start and reports the failure", function()
		for readout, field in pairs({ menubar = "keystats_menubar_wpm", widget = "keystats_float_wpm" }) do
			with_menu({ state = off_with() }, function(world)
				forget(world)
				world.alert_answer = "button.activate"
				world.answers[readout .. ".start"] = false
				helpers.assert_eq(world.commands.metrics_toggle(), false)
				helpers.assert_eq(world.state[field], false)
				helpers.assert_eq(world.state.keystats_enabled, true)
				helpers.assert_eq(world.updates, 1)
			end)
		end
	end)

	helpers.it("starts at once when preparing the start raises", function()
		with_menu({ state = off_with() }, function(world)
			forget(world)
			world.alert_answer = "button.activate"
			world.engine.prepare_start = function() error("no read") end
			helpers.assert_eq(world.commands.metrics_toggle(), true)
			helpers.assert_eq(order(world), ON_CALLS)
		end)
	end)

	helpers.it("starts nothing when the save is refused", function()
		with_menu({ state = off_with() }, function(world)
			forget(world)
			world.alert_answer, world.saved = "button.activate", false
			helpers.assert_eq(world.commands.metrics_toggle(), false)
			helpers.assert_eq(world.made(), {})
		end)
	end)
end)

helpers.describe("Metrics menu: switching Metrics off", function()
	helpers.it("stops the engine and both readouts without asking", function()
		with_menu({}, function(world)
			forget(world)
			helpers.assert_eq(world.commands.metrics_toggle(), true)
			helpers.assert_nil(world.alert)
			helpers.assert_eq(world.state.keystats_enabled, false)
			helpers.assert_eq(world.made(), { "engine.stop nil", "menubar.stop nil", "widget.stop nil" })
			helpers.assert_eq(world.saves, 1)
			helpers.assert_eq(world.updates, 1)
		end)
	end)

	helpers.it("reports a stop any owner refused", function()
		for _, owner in ipairs({ "engine", "menubar", "widget" }) do
			with_menu({}, function(world)
				forget(world)
				world.answers[owner .. ".stop"] = false
				helpers.assert_eq(world.commands.metrics_toggle(), false, owner)
				helpers.assert_eq(world.updates, 1)
			end)
		end
	end)
end)

--- The excluded-applications row, whatever its label.
local function exclusions(world, label)
	local row = world.row(label)
	helpers.assert_eq(row.menu[1].title, "picker row")
	return row
end

helpers.describe("Metrics menu: excluded applications", function()
	helpers.it("labels the row with the number of excluded applications", function()
		for label, apps in pairs({ ["menu.metrics.exclude_apps"] = {}, ["off in 1 app"] = { "a" },
			["off in 2 apps"] = { "a", "b" } }) do
			with_menu({ state = { keystats_disabled_apps = apps } }, function(world)
				exclusions(world, label)
				helpers.assert_true(rawequal(world.picker.apps, apps))
				helpers.assert_eq(world.picker.title, "menu.metrics.exclude_apps")
			end)
		end
	end)

	helpers.it("greys the row while Metrics is off", function()
		with_menu({ state = { keystats_enabled = false } }, function(world)
			local found
			for _, row in ipairs(world.item.submenu) do
				if type(row.title) == "string" and row.title:find("menu.metrics.exclude_apps", 1, true) then found = row end
			end
			helpers.assert_eq(found and found.disabled, true)
		end)
		with_menu({}, function(world)
			helpers.assert_true(exclusions(world, "menu.metrics.exclude_apps").disabled ~= true)
		end)
	end)

	helpers.it("keeps the new list once the engine and the file took it", function()
		with_menu({}, function(world)
			forget(world)
			local list = { "b" }
			helpers.assert_eq(world.picker.change(list), true)
			helpers.assert_true(rawequal(world.state.keystats_disabled_apps, list))
			helpers.assert_true(rawequal(world.calls[1][2], list))
			helpers.assert_eq(world.saves, 1)
			helpers.assert_eq(world.updates, 1)
		end)
	end)

	helpers.it("keeps the old list when the engine or the file refuses", function()
		for _, refusal in ipairs({ "engine", "file" }) do
			with_menu({ state = { keystats_disabled_apps = { "a" } } }, function(world)
				forget(world)
				local before = world.state.keystats_disabled_apps
				if refusal == "engine" then world.answers["engine.set_disabled_apps"] = false
				else world.saved = false end
				helpers.assert_eq(world.picker.change({ "b" }), false, refusal)
				helpers.assert_true(rawequal(world.state.keystats_disabled_apps, before))
				helpers.assert_true(rawequal(world.calls[#world.calls][2], before), "the engine gets the old list back")
				helpers.assert_eq(world.saves, refusal == "file" and 1 or 0)
			end)
		end
	end)

	helpers.it("refuses a choice made from an outdated menu, and accepts the next one", function()
		with_menu({}, function(world)
			forget(world)
			local change = world.picker.change
			helpers.assert_eq(change({ "b" }), true)
			helpers.assert_eq(change({ "c" }), false)
			helpers.assert_eq(world.state.keystats_disabled_apps, { "b" })
			world.rebuild()
			helpers.assert_eq(world.picker.change({ "c" }), true)
		end)
	end)
end)
