--- tests/unit/metrics/ui/typing/test_typing_reset_repeats.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, A Reset Asked Again
--- DESCRIPTION:
--- The page repeats a reset it had no answer to. The user must be told the
--- figures are cleared once they are, not while they are being deleted, and an
--- answer to an older reset must not be reported as a fault of the newer one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- Runs a scenario with deletions held off the disk; `during` runs in the first.
local function with_deletions(during, scenario)
	Page.run(function(desk)
		local original, deletions = os.remove, 0
		os.remove = function()
			deletions = deletions + 1
			if deletions == 1 and during then during(desk) end
			return true
		end
		local ok, err = xpcall(scenario, debug.traceback, desk)
		os.remove = original
		if not ok then error(err, 0) end
	end)
end

local function reset(desk, id) desk.post({ action = "clear_cache", reset_id = id }) end

helpers.describe("typing dashboard: a repeated reset", function()
	helpers.it("is not answered while the first one is still deleting", function()
		local answered_early
		with_deletions(function(desk)
			reset(desk, 1)
			answered_early = #Page.scripts(desk, "complete_cache_reset")
		end, function(desk)
			reset(desk, 1)
			helpers.assert_eq(answered_early, 0)
			helpers.assert_eq(Page.scripts(desk, "complete_cache_reset"), { "window.complete_cache_reset(1,true);" })
		end)
	end)

	helpers.it("reports nothing about the answer to a reset already replaced", function()
		with_deletions(nil, function(desk)
			reset(desk, 1)
			local first = desk.evaluations[#desk.evaluations]
			-- The page has not answered the first reset when the second one comes.
			desk.answered = #desk.evaluations
			reset(desk, 2)
			first.done("nonsense")
			helpers.assert_eq(desk.errors, {})
		end)
	end)

	helpers.it("accepts the largest number a page can count exactly", function()
		with_deletions(nil, function(desk)
			reset(desk, 2 ^ 53 - 1)
			helpers.assert_eq(Page.scripts(desk, "complete_cache_reset"),
				{ "window.complete_cache_reset(9007199254740991,true);" })
		end)
	end)
end)
