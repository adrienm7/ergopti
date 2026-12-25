--- tests/unit/ai/engine/bridge/test_bridge_preview_providers.lua

--- ==============================================================================
--- MODULE: Bridge Preview Providers
--- DESCRIPTION:
--- Providers are asked on every keystroke. The plain text of an answer is worked
--- out once, the memory of those answers is bounded, and a provider that keeps
--- raising is reported once, not per keystroke.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

local MAILBOX = "diagnostics.engine.hid_diagnostic_mailbox"
-- The bound documented on the bridge's cache: far above what providers return.
local CACHE_CAPACITY = 1024

helpers.describe("AI bridge: plain text of a provider answer", function()
	helpers.it("resolves the tokens for the row", function()
		Fixture.with_world(function(world)
			world.state.preview_providers = { function() return "one{Enter}two" end }
			world.on["utils.tokens_from_repl"] = function(raw) return { "tokens of " .. raw } end
			world.on["utils.plain_text"] = function(tokens) return "plain " .. tokens[1] end
			world.bridge.update_preview("btw")
			world.turn()
			helpers.assert_eq(world.calls_of("tooltip.show_stacked")[1][1][1].text,
				"plain tokens of one{Enter}two", "the token grammar never reaches the screen as it is")
		end)
	end)

	helpers.it("is worked out once per distinct answer, within the bound", function()
		Fixture.with_world(function(world)
			local answer
			world.state.preview_providers = { function() return answer end }
			local computed = {}
			world.on["utils.tokens_from_repl"] = function(raw)
				computed[#computed + 1] = raw
				return raw
			end
			world.on["utils.plain_text"] = function(tokens) return tokens end
			local function ask(text)
				answer = text
				world.bridge.update_preview("btw")
			end
			ask("first")
			ask("first")
			helpers.assert_eq(computed, { "first" })
			for index = 2, CACHE_CAPACITY do ask("answer " .. index) end
			ask("first")
			helpers.assert_eq(#computed, CACHE_CAPACITY, "a full memory still answers")
			ask("one too many")
			ask("one too many")
			helpers.assert_eq(#computed, CACHE_CAPACITY + 1)
			ask("first")
			helpers.assert_eq(#computed, CACHE_CAPACITY + 2, "the overflow forgot the earlier answers")
			for index = 3, CACHE_CAPACITY do ask("again " .. index) end
			ask("first")
			helpers.assert_eq(#computed, CACHE_CAPACITY * 2, "the count restarted with the memory")
		end)
	end)
end)

helpers.describe("AI bridge: a provider that raises", function()
	helpers.it("is reported once by its position, and the next provider still answers", function()
		Fixture.with_world(function(world)
			local mailbox, reported, accepted = package.loaded[MAILBOX], {}, false
			local real = mailbox.report_preview_provider_failure
			mailbox.report_preview_provider_failure = function(index)
				reported[#reported + 1] = index
				return accepted
			end
			local ok, err = pcall(function()
				world.state.preview_providers = {
					function() return nil end,
					function() error("personal info unavailable") end,
					function() error("other failure") end,
					function() return "fallback" end,
				}
				world.bridge.update_preview("btw")
				helpers.assert_eq(reported, { 2, 3 })
				accepted = true
				world.bridge.update_preview("btw")
				helpers.assert_eq(reported, { 2, 3, 2, 3 }, "a report nobody took is sent again")
				world.bridge.update_preview("btw")
				helpers.assert_eq(#reported, 4, "an accepted report is not repeated")
				world.turn()
				helpers.assert_eq(world.calls_of("tooltip.show_stacked")[1][1][1].text, "fallback")
			end)
			mailbox.report_preview_provider_failure = real
			if not ok then error(err, 0) end
		end)
	end)
end)
