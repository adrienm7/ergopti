--- tests/unit/ai/engine/bridge/test_bridge_ownership_limits.lua

--- ==============================================================================
--- MODULE: Bridge Ownership Limits
--- DESCRIPTION:
--- The bridge remembers which provider it already reported without keeping it
--- alive, and before it is initialised it says which call must come first.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

local MAILBOX = "diagnostics.engine.hid_diagnostic_mailbox"

helpers.describe("AI bridge: what it holds and what it needs", function()
	helpers.it("lets go of a reported provider its registry released", function()
		Fixture.with_world(function(world)
			local mailbox = package.loaded[MAILBOX]
			local real = mailbox.report_preview_provider_failure
			mailbox.report_preview_provider_failure = function() return true end
			local held = setmetatable({}, { __mode = "v" })
			do
				local broken = {}
				local provider = function() error("provider " .. tostring(broken)) end
				held[1] = provider
				world.state.preview_providers = { provider }
				world.bridge.update_preview("btw")
			end
			world.state.preview_providers = {}
			world.bridge.update_preview("btw")
			mailbox.report_preview_provider_failure = real
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(held[1])
		end)
	end)

	helpers.it("names the missing initialisation", function()
		Fixture.with_world(function(world)
			world.bridge.update_preview("btw")
			local text = table.concat(world.logged("error"), "\n")
			helpers.assert_contains(text, "update_preview")
			helpers.assert_contains(text, "M.init()")
			helpers.assert_contains(text, "shared state not initialized")
		end, { init = false })
	end)
end)
