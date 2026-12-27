--- tests/unit/keyboard/engine/runtime_install/test_install_busy_answers.lua

--- ==============================================================================
--- MODULE: Owned Runtime Install Refused While The Other Role Runs
--- DESCRIPTION:
--- An install asked during a repair, or a repair asked during an install, is
--- refused at once. The log blames the caller only when its callback raised: a
--- false error line would send a field report after a fault that never was.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")

local CASES = {
	{ running = "repair", asked = "install", why = "a service repair is running",
		line = "Owned runtime install callback failed: the caller broke." },
	{ running = "install", asked = "repair", why = "an install is running",
		line = "Owned runtime service repair callback failed: the caller broke." },
}

--- Asks for one role while the other one runs, and returns the log lines this adds.
local function lines_added(case, callback)
	local added
	Harness.with_module("keyboard.adapters.runtime.install", function(Install, lines)
		local installer = Install.new({
			launcher = function() return "/launcher" end,
			exists = function() return true end,
			fetch_driver = function() end,
			diagnose_launcher = function() end,
			exec = function() end,
		})
		installer[case.running](function() end)
		local before = #lines
		installer[case.asked](callback)
		added = { table.unpack(lines, before + 1) }
	end)
	return added
end

helpers.describe("owned runtime install: a request refused while the other role runs", function()
	helpers.it("answers the reason and logs nothing", function()
		for _, case in ipairs(CASES) do
			local answer
			local added = lines_added(case, function(...) answer = { ... } end)
			helpers.assert_eq(answer, { false, "install_refused", case.why }, case.asked)
			helpers.assert_eq(added, {}, case.asked)
		end
	end)

	helpers.it("logs one error for a caller that raised", function()
		for _, case in ipairs(CASES) do
			local added = lines_added(case, function() error("the caller broke", 0) end)
			helpers.assert_eq(#added, 1, case.asked)
			helpers.assert_eq(added[1]:match("^error [^:]+: (.*)$"), case.line)
		end
	end)
end)
