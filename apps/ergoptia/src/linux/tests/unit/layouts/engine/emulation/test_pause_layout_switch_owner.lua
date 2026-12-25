--- tests/unit/layouts/engine/emulation/test_pause_layout_switch_owner.lua

--- ==============================================================================
--- MODULE: Pause Layout Switch, Ownership And Reports (Linux)
--- DESCRIPTION:
--- test_pause_layout_switch.lua states which layout each event selects. These
--- cases state who may own the switch, that settings nobody can read leave the
--- keyboard alone, and that each refused switch is reported once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")

local THIS_FILE = "test_pause_layout_switch_owner.lua:"

--- Complete collaborators whose switch answers as told.
--- @param answer table|nil { ok, detail } given to each selection.
--- @return table deps
local function collaborators(answer)
	return {
		switcher = { select = function(_, on_done) if answer then on_done(answer[1], answer[2]) end end,
			is_settled = function() return "settled?" end, when_settled = function(listener) listener("asked") end },
		preferences = { settings = function() return { enabled = true, on_pause = "fr", on_resume = "us" } end },
	}
end

--- Asserts a call raises for its caller.
local function assert_misuse(call, expected)
	local called, problem = pcall(call)
	helpers.assert_eq(called, false, expected)
	helpers.assert_contains(tostring(problem), expected)
	helpers.assert_contains(tostring(problem), THIS_FILE, "the caller's line is named")
end

helpers.describe("pause layout switch: ownership", function()
	helpers.it("refuses collaborators that lack any of their functions", function()
		local Switch = Logged.load("layouts.engine.emulation.pause_layout_switch")
		assert_misuse(function() Switch.init(nil) end, "needs a switcher and a preferences reader")
		for _, path in ipairs({ { "switcher" }, { "preferences" }, { "switcher", "select" }, { "switcher", "is_settled" },
			{ "switcher", "when_settled" }, { "preferences", "settings" } }) do
			local deps = collaborators()
			if path[2] then deps[path[1]][path[2]] = nil else deps[path[1]] = nil end
			assert_misuse(function() Switch.init(deps) end, "needs a switcher and a preferences reader")
			helpers.assert_eq(Switch.is_initialised(), false, table.concat(path, "."))
		end
		local deps = collaborators()
		Switch.init(deps)
		helpers.assert_eq(Switch.is_initialised(), true)
		assert_misuse(function() Switch.init(collaborators()) end, "already initialised")
		helpers.assert_true(Switch.switcher() == deps.switcher, "the first owner stands")
		assert_misuse(function() Switch.on_pause_change(nil) end, "must be a boolean")
	end)

	helpers.it("hands the shutdown its switcher's own answers", function()
		local Switch = Logged.load("layouts.engine.emulation.pause_layout_switch")
		assert_misuse(function() local _ = Switch.is_settled() end, "is not initialised")
		Switch.init(collaborators())
		helpers.assert_eq(Switch.is_settled(), "settled?")
		local heard = nil
		Switch.when_settled(function(word) heard = word end)
		helpers.assert_eq(heard, "asked")
	end)

	helpers.it("forgets with its owner that an event chose the layout", function()
		local Switch, logged = Logged.load("layouts.engine.emulation.pause_layout_switch")
		Switch.init(collaborators())
		Switch.on_pause_change(true)
		Switch._reset_for_test()
		helpers.assert_eq(Switch.is_initialised(), false)
		assert_misuse(function() local _ = Switch.on_start(true) end, "is not initialised")
		Switch.init(collaborators())
		helpers.assert_eq(Switch.on_start(false), "pending", "a new owner starts afresh")
		helpers.assert_eq(Switch.start_safely(false), "superseded", "the start itself chose the layout")
		helpers.assert_eq(Logged.counts(logged, "debug", "error"), { 1, 0 })
		helpers.assert_eq({ Switch.start_safely("paused"), #logged.error }, { "failed", 1 }, "a failed start is reported")
		Switch._reset_for_test()
		helpers.assert_eq({ Switch.quit_safely(), #logged.error }, { "failed", 2 }, "so is a failed quit")
	end)
end)

helpers.describe("pause layout switch: reports", function()
	helpers.it("leaves the keyboard alone when the settings cannot be read", function()
		local Switch, logged = Logged.load("layouts.engine.emulation.pause_layout_switch")
		local deps, selected = collaborators(), 0
		deps.switcher.select = function() selected = selected + 1 end
		deps.preferences.settings = function() error("config.toml is damaged", 0) end
		Switch.init(deps)
		helpers.assert_eq(Switch.on_quit(), "none")
		helpers.assert_eq(selected, 0)
		helpers.assert_eq(#logged.error, 1)
		helpers.assert_contains(logged.error[1], "config.toml is damaged")
		helpers.assert_eq(Switch.on_start(false), "superseded", "the event had its turn")
	end)

	helpers.it("reports a refused switch, and only that one", function()
		for _, case in ipairs({ { { true }, 0 }, { { false, "no such layout" }, 1 } }) do
			local Switch, logged = Logged.load("layouts.engine.emulation.pause_layout_switch")
			Switch.init(collaborators(case[1]))
			helpers.assert_eq(Switch.quit_safely(), "pending")
			helpers.assert_eq(Logged.counts(logged, "start", "success", "error"), { 1, 1 - case[2], case[2] })
			if case[2] == 1 then helpers.assert_contains(logged.error[1], "no such layout") end
		end
	end)
end)
