--- tests/unit/ai/engine/remote/api_remote/test_api_remote_report_behaviour.lua

--- ==============================================================================
--- MODULE: What The Remote Provider Client Reports
--- DESCRIPTION:
--- The log names what was refused or skipped and why, so a report from a user's
--- machine explains itself, and it never holds an address or a key.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

--- @return table A provider descriptor the catalogue admits.
local function descriptor()
	return { label = "Label", base_url = "https://host.example/v1", default_model = "model-a", format = "openai" }
end

helpers.describe("api_remote reports: the catalogue", function()

	helpers.it("says the document is missing or malformed", function()
		World.run(function(remote, world)
			local _, admitted = remote.parse_catalogue(nil)
			helpers.assert_eq(admitted, false)
			helpers.assert_true(World.logged(world, "error", "api_providers.json is missing or malformed"))
		end)
	end)

	helpers.it("names a repeated provider and one that is not described", function()
		World.run(function(remote, world)
			local catalogue = remote.parse_catalogue(Json.encode({ provider_order = { "p", "p", "ghost" },
				providers = { p = descriptor() } }))
			helpers.assert_eq(#catalogue.order, 1)
			helpers.assert_true(World.logged(world, "warn", "provider 'p' is listed twice"))
			helpers.assert_true(World.logged(world, "warn", "provider 'ghost' is invalid and was skipped"))
			helpers.assert_eq(World.logged(world, "error", "ghost"), false, "nothing is said of a dialect it never had")
		end)
	end)

	helpers.it("publishes its identities from the first load on", function()
		World.run(function()
			local fresh = helpers.load_module("ai.engine.api.api_remote")
			helpers.assert_eq(fresh.provider_config_receipt().published, true)
		end)
	end)

end)

local KEY = "FAKEkey-0123456789"
local MESSAGES = { { role = "user", content = "PRIVATE" } }
local QUESTIONS = { q = { type = "boolean" } }
local BACKBOARD = { id = "b", provider = "backboard", token = KEY, model = "openai/gpt-4o" }
local JEV = { id = "t", provider = "typesafe", token = KEY, model = "jev-1" }

--- Checks that no log line holds the key, the typed text or an address.
--- @param world table
local function private_kept_out(world)
	local log = table.concat(world.logs, "\n")
	for _, text in ipairs({ KEY, "PRIVATE", "https://" }) do helpers.assert_nil(log:find(text, 1, true), text) end
end

helpers.describe("api_remote reports: the requests", function()

	helpers.it("names the model of each request and the size and time of a reply", function()
		World.run(function(remote, world)
			remote.chat({ id = "o", provider = "openai", token = KEY, model = "gpt-4o-mini" }, nil, MESSAGES)
			helpers.assert_true(World.logged(world, "debug", "chat() → <endpoint redacted> (model=gpt-4o-mini)"))
			world.now = world.now + 0.25
			World.answer(world.posts[1], { choices = { { message = { content = "Bonjour" } } } })
			helpers.assert_true(World.logged(world, "debug", "(7 chars in 250 ms)"))
			remote.chat(BACKBOARD, nil, MESSAGES)
			helpers.assert_true(World.logged(world, "debug", "chat() → Backboard <endpoint redacted> (model=openai/gpt-4o)"))
			remote.decide(JEV, "PRIVATE", QUESTIONS)
			helpers.assert_true(World.logged(world, "debug", "decide() → <endpoint redacted> (model=jev-1)"))
			remote.decide(BACKBOARD, "PRIVATE", QUESTIONS)
			helpers.assert_true(World.logged(world, "debug", "decide() → Backboard <endpoint redacted> (model=openai/gpt-4o)"))
			private_kept_out(world)
		end)
	end)

	helpers.it("says why a chat or a decision failed", function()
		World.run(function(remote, world)
			remote.chat({ id = "o", provider = "openai", token = KEY, model = "gpt-4o-mini" }, nil, MESSAGES)
			World.answer(world.posts[1], { choices = { { message = { content = "" } } } })
			helpers.assert_true(World.logged(world, "warn", "held no completion text"))
			remote.decide(JEV, "PRIVATE", QUESTIONS)
			world.posts[2].callback({ ok = false, status = 503 })
			helpers.assert_true(World.logged(world, "warn", "Decision request failed: HTTP 503"))
			remote.decide({ provider = "openai", token = KEY }, "PRIVATE", QUESTIONS)
			helpers.assert_true(World.logged(world, "error", "Decision request refused before dispatch: "))
			private_kept_out(world)
		end)
	end)

	helpers.it("blames the caller of a body or a listing that cannot be built", function()
		World.run(function(remote)
			for text, call in pairs({
				["complete_body: unknown provider ghost"] = function()
					local body = remote.complete_body("ghost", "m", {})
					return body
				end,
				["list_models requires on_done"] = function()
					local sent = remote.list_models({ provider = "openai", token = KEY })
					return sent
				end,
			}) do
				local ok, err = pcall(call)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), text)
				helpers.assert_contains(tostring(err), "test_api_remote_report_behaviour.lua")
			end
		end)
	end)

end)
