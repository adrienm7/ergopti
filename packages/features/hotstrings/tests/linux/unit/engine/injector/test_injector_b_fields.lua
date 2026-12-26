--- tests/unit/hotstrings/engine/injector/test_injector_b_fields.lua

--- ==============================================================================
--- MODULE: Injector Field Sequences
--- DESCRIPTION:
--- inject_fields() types several values separated by a real Tab. These cases
--- read the refusals, what is checked before the erase, the keys and waits, the
--- phase a refused Tab is reported under and what the observer is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codes = require("platform.input.evdev_codes")
local World = require("tests.support.hotstrings.injector_b_world")

local function fields(injector, world, ...)
	local args, count = { ... }, select("#", ...)
	return world.run(function() return injector.inject_fields(unpack(args, 1, count)) end)
end

helpers.describe("field sequences: refusals (injector-fields)", function()
	helpers.it("(injector-fields) refuses a wrong count or list by their types", function()
		World.with(nil, function(injector, world)
			for _, case in ipairs({ { "1", {}, "bc is string, values is table" }, { 1, "a", "bc is number, values is string" } }) do
				helpers.assert_eq(fields(injector, world, case[1], case[2]),
					{ ok = false, error = "invalid arguments", cleanup_ok = true })
				helpers.assert_true(world.logged("error", "inject_fields(): invalid arguments — " .. case[3]))
			end
		end)
	end)

	helpers.it("(injector-fields) refuses a list that is not one of strings, or an empty one", function()
		World.with(nil, function(injector, world)
			helpers.assert_eq(fields(injector, world, 1, { "a", 2 }),
				{ ok = false, error = "invalid field values", cleanup_ok = true })
			helpers.assert_true(world.logged("error", "expected a dense plain array of strings"))
			helpers.assert_eq(fields(injector, world, 1, {}), { ok = false, error = "no values", cleanup_ok = true })
			helpers.assert_true(world.logged("error", "no values"))
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("(injector-fields) refuses before the erase a field it cannot prepare", function()
		World.with(nil, function(injector, world)
			world.clipboard_available = false
			local result = fields(injector, world, 2, { "a", "é" })
			helpers.assert_eq(result, { ok = false, error = "replacement could not be delivered",
				failed_phase = "replacement preflight", cleanup_ok = true })
			helpers.assert_true(world.logged("error", "Cannot prepare 2 replacement field(s) before erasure"))
			helpers.assert_eq(world.keys(), "")
			helpers.assert_eq(fields(injector, world, 2, { "a", "é" }, true).error, "private replacement failed")
		end)
	end)
end)

helpers.describe("field sequences: delivery (injector-fields)", function()
	helpers.it("(injector-fields) settles, erases, then types each value behind a Tab", function()
		World.with(nil, function(injector, world)
			local told = {}
			injector.set_output_observer(function(text) told[#told + 1] = text end)
			helpers.assert_true(fields(injector, world, 1, { "a", "b" }).ok)
			helpers.assert_eq(world.journal, { "settle", "bs", "wait20", "a", "tab", "wait20", "b" })
			helpers.assert_eq(told, { "a\tb" })
			helpers.assert_true(world.logged("trace", "inject_fields(): bc=1, 2 field(s)"))
			helpers.assert_true(world.logged("done", "inject_fields(): done (bc=1, 2 field(s))."))
			world.lines = {}
			helpers.assert_true(fields(injector, world, 0, { "a", "b" }, true).ok)
			helpers.assert_true(world.logged("trace", "inject_fields(): bc=0, 2 private field(s) (content withheld)"))
		end)
	end)

	helpers.it("(injector-fields) waits for no erase when there is none", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(fields(injector, world, 0, { "a", "b" }).ok)
			helpers.assert_eq(world.journal, { "settle", "a", "tab", "wait20", "b" })
		end)
	end)

	helpers.it("(injector-fields) types a value the layout lacks through the clipboard", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(fields(injector, world, 0, { "a", "é" }).ok)
			helpers.assert_eq(world.keys(), "a tab paste_text(é) ctrl v")
		end)
	end)

	helpers.it("(injector-fields) stops at a value the clipboard refuses", function()
		World.with(nil, function(injector, world)
			world.clipboard_refuses = true
			helpers.assert_eq(fields(injector, world, 0, { "é", "a" }).ok, false)
			helpers.assert_eq(world.keys(), "paste_text(é)")
			helpers.assert_eq(world.logged("done", "inject_fields(): done"), false)
		end)
	end)

	helpers.it("(injector-fields) erases nothing in a field that changed before it started", function()
		World.with({ pacing = false }, function(injector, world)
			world.before_body = function() world.stale = true end
			local result = fields(injector, world, 1, { "a", "b" }, false, world.publication())
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(world.keys(), "")
		end)
	end)

	helpers.it("(injector-fields) names the Tab phase it could not write, and itself", function()
		for value, phase in pairs({ [1] = "field Tab down", [0] = "field Tab up" }) do
			World.with(nil, function(injector, world)
				world.reject = function(code, sent) return code == Codes.KEY_TAB and sent == value end
				local result = fields(injector, world, 0, { "a", "b" })
				helpers.assert_eq(result.ok, false)
				helpers.assert_eq(result.failed_phase, phase)
				helpers.assert_eq(world.stopped, { "inject_fields(): uinput emit returned false" })
			end)
		end
	end)
end)
