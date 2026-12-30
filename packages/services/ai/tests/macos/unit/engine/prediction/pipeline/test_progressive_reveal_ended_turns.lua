--- tests/unit/ai/engine/prediction/pipeline/test_progressive_reveal_ended_turns.lua

--- ==============================================================================
--- MODULE: Progressive Reveal, turns delivered after the complete result
--- DESCRIPTION:
--- A turn whose timer cannot be stopped publishes the complete result and ends
--- the reveal. A turn delivered again after that, that one or an earlier one,
--- belongs to nothing: the request is not asked about any more, and a request
--- that is gone reports no error.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local REVEAL = "ai.engine.prediction.progressive_reveal"
local COMMON = "ai.engine.api.common"
local SCHEDULER = "core.events.timer_scheduler"
local LOGGER = "core.logger.engine.logger"

helpers.describe("progressive reveal: a turn delivered after the complete result", function()
	for _, case in ipairs({
		{ name = "the turn that could not be stopped", refused = 1, again = 1, sizes = { 1, 3 } },
		{ name = "an earlier turn", refused = 2, again = 1, sizes = { 1, 2, 3 } },
	}) do
		helpers.it("asks nothing about the request and logs nothing: " .. case.name, function()
			helpers.with_stub_scope({ REVEAL, COMMON, SCHEDULER, LOGGER }, function()
				local logger, lines = LogFixture.new()
				logger.callback = function(_, _, fn, ...) return pcall(fn, ...) end
				package.loaded[LOGGER] = logger
				local turns, refuse, gone, sizes = {}, false, false, {}
				package.loaded[SCHEDULER] = {
					after = function(_, fn)
						turns[#turns + 1] = fn
						return { timer = {} }, true
					end,
					cancel = function() return not refuse end,
				}
				package.loaded[REVEAL] = nil
				package.loaded[COMMON] = { protected_call = function(fn, _, ...) fn(...) end }
				require(REVEAL).deliver({ "a", "b", "c" }, function(values) sizes[#sizes + 1] = #values end, 9,
					function()
						if gone then error("the request is gone") end
						return true
					end)
				for index = 1, case.refused - 1 do turns[index]() end
				refuse = true
				turns[case.refused]()
				helpers.assert_eq(sizes, case.sizes)
				refuse, gone = false, true
				for index = #lines, 1, -1 do lines[index] = nil end
				turns[case.again]()
				helpers.assert_eq(sizes, case.sizes)
				helpers.assert_eq(#lines, 0)
			end)
		end)
	end
end)
