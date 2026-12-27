--- tests/unit/keyboard/test_custody_diagnostic_errors.lua

--- ==============================================================================
--- MODULE: Owned Runtime Custody Listing Errors
--- DESCRIPTION:
--- What ls refused to list is reported for both listings, whichever has no error
--- text at all.
---
--- ROOT CAUSE ENCODED: the two error texts were read as one list, which ended at
--- the first absent text: a refusal of the runtime folder was then lost.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")

local MODULE = "keyboard.adapters.runtime.custody_diagnostic"

helpers.describe("owned runtime custody: the refusals of ls", function()
	helpers.it("keeps the lines of each listing when the other has no error text", function()
		local cases = {
			{ nil, "ls: b: denied\n", { "ls: b: denied" } },
			{ "ls: a: denied\n", nil, { "ls: a: denied" } },
			{ nil, nil, {} },
			{ "ls: a: denied", "ls: b: denied", { "ls: a: denied", "ls: b: denied" } },
		}
		Harness.with_module(MODULE, function(Custody)
			for index, case in ipairs(cases) do
				local refusals
				local function exec(_, args, _, callback)
					if args[1] == "-lde" then callback(1, "", case[1]) else callback(1, "", case[2]) end
				end
				Custody.collect(exec, "/Library/Tool", function(_, errors) refusals = errors end)
				helpers.assert_eq(refusals, case[3], "case " .. index)
			end
		end)
	end)
end)
