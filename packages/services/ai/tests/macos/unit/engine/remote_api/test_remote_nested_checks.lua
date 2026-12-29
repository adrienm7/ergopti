--- tests/unit/ai/engine/remote_api/test_remote_nested_checks.lua

--- ==============================================================================
--- MODULE: Remote Availability, A Check Started Inside Another (macOS)
--- DESCRIPTION:
--- A check started from a cancellation report is itself overtaken by the check
--- that caused the report. Whatever happens next, it ends canceled: it never
--- tells its caller that the provider is available or missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

--- Starts a check, then one that overtakes it; the first one's cancellation
--- report starts a third in between.
--- @return table calls The verdicts of that nested check, as { name, detail }.
local function overtaken(remote)
	local calls = {}
	local function named(name)
		return function(detail) calls[#calls + 1] = { name, detail } end
	end
	remote.check_availability(nil, nil, nil, function()
		remote.check_availability(nil, named("available"), named("missing"), named("cancelled"))
	end)
	remote.check_availability()
	return calls
end

helpers.describe("remote availability: a check overtaken as it starts", function()
	helpers.it("is canceled, not missing, when the entry changes while its key is read", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a", "keychain:a"))
			local calls = overtaken(world.remote)
			world.remote.set_entries({ Cases.entry("a", "keychain:a") })
			helpers.assert_eq(calls, { { "cancelled", "superseded" } })
			helpers.assert_eq(world.logged("warn", "Availability check refused"), 0)
		end)
	end)

	helpers.it("is canceled, not available, when its answer comes after a pause", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			local calls = overtaken(world.remote)
			local nested = world.requests[2]
			world.remote.pause_warmup()
			world.reply(nested, 200, '{"data":[{"id":"gpt-x"}]}')
			helpers.assert_eq(calls, { { "cancelled", "stale_identity" } })
		end)
	end)
end)

return true
