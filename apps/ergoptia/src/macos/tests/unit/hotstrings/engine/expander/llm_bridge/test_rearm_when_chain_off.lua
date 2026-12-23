--- tests/unit/hotstrings/engine/expander/llm_bridge/test_rearm_when_chain_off.lua

--- ==============================================================================
--- MODULE: Regression — update_preview re-arms the inactivity timer when chain is off
--- DESCRIPTION:
--- Audit finding F-L9. update_preview stops the LLM inactivity timer at the top,
--- then in the hotstring-match branch only re-arms via the chain timer, gated on
--- fire_llm_after_hotstring. With chain-after-hotstring OFF (and the LLM on), the
--- match branch re-armed NOTHING — so AI predictions silently stopped on any
--- keystroke whose buffer tail matched a hotstring trigger. Fix: an `elseif llm_on`
--- re-arms the timer at a word end (start_timer_word_end) just like the no-match
--- branch; inside a word nothing is armed (word-boundary-only trigger). update_preview needs the full registry/engine/tooltip stack to
--- drive end-to-end, so the re-arm is pinned at source.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("llm_bridge update_preview re-arms inactivity timer when chain is off", function()
	helpers.it("the hotstring-match branch re-arms the inactivity timer for llm_on with chain off", function()
		-- Selected by a declaration unique to ai/engine/bridge.lua rather than by
		-- path, so moving or splitting the module cannot turn this invariant
		-- into a path error.
		local src = helpers.read_driver_source("local function invalidate_pending_preview")
		helpers.assert_true(src ~= nil, "ai/engine/bridge.lua source must be locatable")

		-- Find the chain block; immediately after it there must be an `elseif llm_on`
		-- that re-arms the inactivity timer (start_timer / start_timer_word_end).
		-- The chain also stands aside while the suggestions share the rows' stack
		-- (llm.trigger.while_hotstring_tooltip = "both"): the same re-arm applies.
		local chain = src:find("if fire_llm_after_hotstring and llm_on and not shown_together then", 1, true)
		helpers.assert_true(chain ~= nil, "could not find the chain-after-hotstring block")
		local region = src:sub(chain, chain + 1600)
		helpers.assert_true(region:find("elseif llm_on then", 1, true) ~= nil,
			"the match branch must have an `elseif llm_on` re-arm when chain is off")
		helpers.assert_true(
			region:find('arm_llm_timer("Matched word-end LLM timer", engine.start_timer_word_end)', 1, true) ~= nil,
			"the elseif must re-arm the word end through the strict timer owner")
		-- Predictions fire at word boundaries only: inside a word nothing re-arms,
		-- the chain included, so no mid-word inactivity timer remains.
		helpers.assert_true(region:find("Matched inactivity LLM timer", 1, true) == nil,
			"no inactivity timer is armed inside a word")
		local guard = src:find("if llm_on and not ends_word(ai_context) then", 1, true)
		helpers.assert_true(guard ~= nil and guard < chain,
			"the word-boundary guard comes before the chain and the re-arm")
	end)
end)
