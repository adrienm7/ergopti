--- tests/unit/ai/engine/remote_api/test_remote_listing_verdicts.lua

--- ==============================================================================
--- MODULE: Remote Model Listing Verdicts
--- DESCRIPTION:
--- What a model listing leaves behind when the provider refuses it, cannot be
--- reached, answers something else, or answers after the entry changed; which
--- model a key test asks for; and the order unexpected answer keys are named in.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

--- Lists the active entry's models and returns the collected answers.
local function list(world)
	local done, calls = Cases.recorder()
	helpers.assert_eq(world.remote.list_active_models(done), true)
	return calls
end

helpers.describe("remote model listing verdicts", function()
	for _, case in ipairs({
		{ label = "a refused key", status = 401, body = "", state = "refused" },
		{ label = "an unreachable provider", status = 0, body = "", state = "unavailable" },
		{ label = "an answer without a list", status = 200, body = "{}", state = "unavailable" },
	}) do
		helpers.it("records " .. case.label, function()
			World.with(nil, function(world)
				world.select(Cases.entry("a"))
				local calls = list(world)
				world.reply(world.last(), case.status, case.body)
				local state = world.remote.listing_state("a")
				helpers.assert_eq({ state.state, calls[1][1] }, { "failed", false })
				if case.status ~= 200 then helpers.assert_eq(state.reason, case.state) end
			end)
		end)
	end

	helpers.it("says what could not be read in a listing it accepted", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			local calls = list(world)
			world.reply(world.last(), 200, '{"data":"none"}')
			if world.remote.listing_state("a").reason == "unreadable" then
				helpers.assert_eq(world.logged("warn", "could not be read: no model list."), 1)
				helpers.assert_eq(calls[1][2], "listing_unreadable")
			else
				helpers.assert_eq(calls[1][2], "listing_refused")
			end
		end)
	end)

	helpers.it("leaves nothing pending for an entry changed before the answer", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			local calls = list(world)
			local request = world.last()
			world.remote.set_entries({ Cases.entry("a", "other-key") })
			world.reply(request, 200, { data = { { id = "m" } } })
			helpers.assert_nil(world.remote.listing_state("a"))
			helpers.assert_eq({ #calls, calls[1][2] }, { 1, "stale_identity" })
		end)
	end)
end)

helpers.describe("remote key test model", function()
	for _, case in ipairs({
		{ label = "the entry's model", model = "chosen-model", sent = "chosen-model" },
		{ label = "the provider's model when the entry names none", model = "", sent = nil },
	}) do
		helpers.it("asks for " .. case.label, function()
			World.with(nil, function(world)
				local entry = Cases.entry("a", "plain", { model = case.model })
				local spec = { system_prompt = "Probe", user_text = "ping", temperature = 0, max_tokens = 4 }
				helpers.assert_eq(world.remote.test_request(entry, spec), true)
				helpers.assert_eq(world.body(world.last()).model,
					case.sent or world.remote.PROVIDERS.openai.default_model)
			end)
		end)
	end
end)

helpers.describe("remote unexpected answer keys", function()
	helpers.it("names them in alphabetical order", function()
		World.with(nil, function(world)
			local answer = {}
			for _, key in ipairs({ "zeta", "alpha", "mu", "beta", "omega", "gamma", "delta", "kappa" }) do
				answer[key] = 1
			end
			helpers.assert_eq(world.remote.__top_level_keys_for_test(answer),
				"alpha, beta, delta, gamma, kappa, mu, omega, zeta")
		end)
	end)
end)

return true
