--- tests/unit/metrics/engine/lifecycle/test_state_key_refusals.lua

--- A misspelled or rewritten preference name is reported at the line that did
--- it, so the log leads to the faulty reader instead of to the shared table.
local helpers = require("tests.helpers")
local StateKeys = require("metrics.engine.state_keys")

--- Runs a one-line reader under its own file name and answers its failure.
local function failure_of(line)
	local reader = assert(load("local keys = ...\n" .. line, "@faulty_reader.lua"))
	local ok, failure = pcall(function() reader(StateKeys) end)
	helpers.assert_eq(ok, false, "the reader must be refused")
	return failure
end

helpers.describe("metrics state key refusals", function()
	helpers.it("names an unknown key and its reader", function()
		helpers.assert_eq(failure_of("local _ = keys.TYPO"),
			"faulty_reader.lua:2: metrics_state_keys has no name TYPO")
	end)

	helpers.it("refuses a write and names its writer", function()
		helpers.assert_eq(failure_of("keys.ENABLED = 'other'"),
			"faulty_reader.lua:2: metrics_state_keys is read-only")
	end)
end)
