--- tests/unit/diagnostics/ui/field_check/test_field_report_separate_order.lua

--- ==============================================================================
--- MODULE: Field Report Separate Rows Order (macOS)
--- DESCRIPTION:
--- The rows a person runs alone reach the report sorted by id, whatever their
--- number. The sort must stay a strict order: a comparator that also accepts
--- equal elements raises "invalid order function" on some longer lists, and the
--- report of a finished run would then be lost.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.field_check.field_check_fixture")

-- Lua picks sort pivots from the data's arrival order, which the hash order of
-- the rows changes, so several long lists are sorted
local ROUNDS = 40
local ROWS_PER_ROUND = 400

helpers.describe("the field report's separate rows", function()
	helpers.it("are sorted by id for every long list of rows", function()
		Fixture.with_window(function(Window, world, services)
			for round = 1, ROUNDS do
				for id in pairs(Window.ROWS) do Window.ROWS[id] = nil end
				local expected = {}
				for index = 1, ROWS_PER_ROUND do
					local id = string.format("row_%02d_%04d", round, index)
					Window.ROWS[id] = { check = "check_" .. id }
					expected[index] = { row = id }
				end
				services.session = function() return Fixture.session_of(world, {}) end
				helpers.assert_true(Window.run_field_report(services))
				world.observer.finished({ passed = true }, "/tmp/results")
				helpers.assert_eq(world.summary_opts.separate, expected, "round " .. round)
			end
		end)
	end)
end)
