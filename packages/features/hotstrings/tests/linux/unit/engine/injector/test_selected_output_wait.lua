--- tests/unit/hotstrings/engine/injector/test_selected_output_wait.lua

--- ==============================================================================
--- MODULE: Wait After A Rewritten Selection
--- DESCRIPTION:
--- The injector hands the staged selected output the same pause it takes between
--- its own phases: without it the text is selected again before the application
--- has drawn it.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("a rewritten selection", function()
	helpers.it("waits twenty milliseconds before it is selected again", function()
		local injector, name = require("hotstrings.engine.injector"), "hotstrings.engine.selected_output"
		local before, ports, slept = package.loaded[name], nil, {}
		package.loaded[name] = { new = function(_, _, given) ports = given; return "stage" end }
		injector._set_nanosleep_for_test(function(seconds) slept[#slept + 1] = seconds end)
		local ok, failure = pcall(function()
			helpers.assert_eq(injector.prepare_selected("ok", {}), "stage")
			helpers.assert_eq(slept, {}, "nothing waits before the payload")
			ports.settle()
		end)
		injector._set_nanosleep_for_test(nil)
		package.loaded[name] = before
		assert(ok, failure)
		helpers.assert_eq(slept, { 0.02 })
	end)
end)
