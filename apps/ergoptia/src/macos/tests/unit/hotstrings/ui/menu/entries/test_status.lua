--- tests/unit/hotstrings/ui/menu/entries/test_status.lua

--- ==============================================================================
--- MODULE: Hotstrings Title Status
--- DESCRIPTION:
--- Which conditions the Hotstrings submenu names and which dot its title draws.
--- ==============================================================================

local helpers = require("tests.helpers")

local NOTICE_NS

local function with_status(gate_open, body)
	helpers.with_fresh_modules({ "keyboard.adapters.event_tap_gate", "hotstrings.ui.menu.status",
		"core.events.timer_scheduler" }, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		package.loaded["keyboard.adapters.event_tap_gate"] = { is_open = function() return gate_open end }
		NOTICE_NS = require("core.timing.engine.timings").ms("privacy", "text_automation_notice_after_ms") * 1e6
		body(require("hotstrings.ui.menu.status"))
	end)
end

local function engine(down, mode, since)
	return { taps_down = function() return down end,
		text_automation_state = function() return mode, "reason", since end }
end

helpers.describe("the hotstrings title status", function()
	helpers.it("draws no dot while everything works", function()
		with_status(true, function(Status)
			for _, keymap in ipairs({ engine({}, "element"), engine(nil, "window", nil), {} }) do
				helpers.assert_eq(Status.conditions(keymap, false, 1e18), {})
				helpers.assert_eq({ Status.read(keymap, false, 1e18) }, {})
			end
		end)
	end)

	helpers.it("draws the red dot while a typing tap stays down", function()
		with_status(true, function(Status)
			local status, signature = Status.read(engine({ "keys" }, "element"), false, 0)
			helpers.assert_eq({ status, signature }, { "unreachable", "taps_down" })
		end)
	end)

	helpers.it("names a lasting unreadable focus without a dot", function()
		with_status(true, function(Status)
			local keymap = engine({}, "window", 1000)
			helpers.assert_eq(Status.conditions(keymap, false, 1000 + NOTICE_NS - 1), {})
			helpers.assert_eq(Status.conditions(keymap, false, 1000 + NOTICE_NS), { "focus_unchecked" })
			local status, signature = Status.read(keymap, false, 1000 + NOTICE_NS)
			helpers.assert_eq({ status, signature }, { nil, "focus_unchecked" })
			local down = engine({ "keys" }, "window", 0)
			status, signature = Status.read(down, false, NOTICE_NS)
			helpers.assert_eq({ status, signature }, { "unreachable", "taps_down,focus_unchecked" })
		end)
	end)

	helpers.it("reads the clock itself when none is handed", function()
		with_status(true, function(Status)
			package.loaded["core.events.timer_scheduler"] = { now_ns = function() return NOTICE_NS + 5 end }
			helpers.assert_eq(Status.conditions(engine({}, "window", 5), false), { "focus_unchecked" })
			helpers.assert_eq(Status.conditions(engine({}, "window", 6), false), {})
		end)
	end)

	helpers.it("shows the waiting dot while the permission is missing", function()
		with_status(false, function(Status)
			local status, signature = Status.read(engine({ "keys" }, "window", 0), false, 1e18)
			helpers.assert_eq({ status, signature }, { "warming", "accessibility" })
		end)
	end)

	helpers.it("shows nothing while paused or before the engine exists", function()
		with_status(false, function(Status)
			helpers.assert_eq({ Status.read(engine({ "keys" }), true, 0) }, {})
			helpers.assert_eq({ Status.read(nil, false, 0) }, {})
		end)
	end)

	helpers.it("keeps reading the rest when one reader fails", function()
		with_status(true, function(Status)
			local broken = engine({ "keys" }, "window", 0)
			broken.taps_down = function() error("no record", 0) end
			helpers.assert_eq(Status.conditions(broken, false, NOTICE_NS), { "focus_unchecked" })
			broken = engine({ "keys" }, "window", 0)
			broken.text_automation_state = function() error("no mode", 0) end
			helpers.assert_eq(Status.conditions(broken, false, NOTICE_NS), { "taps_down" })
		end)
	end)
end)
