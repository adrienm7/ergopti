--- tests/unit/ai/ui/menu/root/test_switch_revoked_start.lua

--- ==============================================================================
--- MODULE: AI Switch Start Revoked By A Pause
--- DESCRIPTION:
--- A pause revokes the running start of Ollama. A reply that arrives after the
--- resume is still the user's request: it was once dropped without a word.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cases = require("tests.support.ai.ui.menu.switch_cases")

local GOOD = { ok = true, status = 200, body = '{"version":"0.17.1"}' }

--- Starts the server from the notification's fix and returns that start.
local function started(callback)
	Cases.with_backend("ollama", function(world)
		world.startup.offer_unreachable_ollama()
		helpers.assert_eq(world.last("unreachable.offer")[1].actions.start(), true)
		callback(world, world.last("ollama.ensure_running")[1])
	end)
end

helpers.describe("AI switch start revoked by a pause", function()
	helpers.it("asks the version of a server that started across a pause", function()
		started(function(world, service)
			world.pause()
			world.resume()
			service.on_settled(true)
			world.last("probe.request")[2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
		end)
	end)

	helpers.it("offers the fixes when the revoked start fails after the resume", function()
		started(function(world, service)
			world.pause()
			world.resume()
			service.on_settled(false)
			helpers.assert_eq(world.count("unreachable.offer"), 2, "the failure is never silent")
			helpers.assert_eq(world.logged("warn"), { "AI remains disabled: service repair refused." })
			helpers.assert_eq(world.state.llm_enabled, false)
			helpers.assert_eq(world.idle(), true)
		end)
	end)
end)
