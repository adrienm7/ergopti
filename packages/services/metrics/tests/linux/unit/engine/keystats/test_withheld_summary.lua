--- tests/unit/metrics/engine/keystats/test_withheld_summary.lua

--- ==============================================================================
--- MODULE: The Line Saying What Typed Input Was Withheld
--- DESCRIPTION:
--- A report quotes this line: every reason with its count, then the last one,
--- when it happened and the type of a refused prediction's error.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "metrics.engine.typed_input_withheld"
local PREFIX = "Typed input withheld from the engines: "
local ZEROES = "queued_during_injection=0 press_not_admitted=0 field_not_admitted=0 prediction_refused=0"

--- Runs a body with a module of its own over a stand-in clock.
--- @param clock table|boolean The monotonic module, false for one that cannot load.
local function with_clock(clock, body)
	local name = "core.logger.engine.monotonic"
	local loaded, preload = package.loaded[name], package.preload[name]
	package.loaded[name] = nil
	package.preload[name] = function()
		if clock == false then error("no clock") end
		return clock
	end
	local ok, reason = xpcall(function() body(helpers.fresh_module(MODULE)) end, debug.traceback)
	package.loaded[name], package.preload[name] = loaded, preload
	if not ok then error(reason, 0) end
end

helpers.describe("withheld input: the summary line", function()
	helpers.it("names every reason and no last one before anything was withheld", function()
		with_clock({ now_ms = function() return 5 end }, function(Withheld)
			helpers.assert_eq(Withheld.summary(), PREFIX .. ZEROES .. ".")
		end)
	end)

	helpers.it("ends with the last reason and its instant, and the error type of a prediction", function()
		with_clock({ now_ms = function() return 1234.9 end }, function(Withheld)
			Withheld.record("press_not_admitted")
			helpers.assert_eq(Withheld.summary(), PREFIX
				.. "queued_during_injection=0 press_not_admitted=1 field_not_admitted=0 prediction_refused=0"
				.. " (last press_not_admitted at 1234 ms).")
			Withheld.record("prediction_refused", { "refused" })
			helpers.assert_eq(Withheld.summary(), PREFIX
				.. "queued_during_injection=0 press_not_admitted=1 field_not_admitted=0 prediction_refused=1"
				.. " (last prediction_refused at 1234 ms, prediction error type table).")
		end)
	end)

	local UNREADABLE = {
		["a clock that cannot load"] = false,
		["a clock without a reading"] = {},
		["a clock that raises"] = { now_ms = function() error("stopped") end },
		["a clock that answers no number"] = { now_ms = function() return "12" end },
	}
	for label, clock in pairs(UNREADABLE) do
		helpers.it("still counts, without an instant, with " .. label, function()
			with_clock(clock, function(Withheld)
				Withheld.record("field_not_admitted")
				helpers.assert_eq(Withheld.snapshot().counts.field_not_admitted, 1)
				helpers.assert_nil(Withheld.snapshot().last_ms)
			end)
		end)
	end

	helpers.it("blames the caller for an unknown reason or an observer that is no function", function()
		with_clock({ now_ms = function() return 0 end }, function(Withheld)
			for _, call in ipairs({ function() Withheld.record("nothing") end, function() Withheld.set_observer(1) end }) do
				local ok, message = pcall(call)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(message):find("test_withheld_summary.lua", 1, true) ~= nil, tostring(message))
			end
		end)
	end)

	helpers.it("tells the observer nothing more once it is removed or the records are forgotten", function()
		with_clock({ now_ms = function() return 0 end }, function(Withheld)
			local told = 0
			local function observe() told = told + 1 end
			Withheld.set_observer(observe)
			Withheld.record("press_not_admitted")
			Withheld.set_observer(nil)
			Withheld.record("press_not_admitted")
			Withheld.set_observer(observe)
			Withheld._reset_for_test()
			Withheld.record("press_not_admitted")
			helpers.assert_eq(told, 1)
			helpers.assert_eq(Withheld.snapshot().counts.press_not_admitted, 1)
		end)
	end)
end)
