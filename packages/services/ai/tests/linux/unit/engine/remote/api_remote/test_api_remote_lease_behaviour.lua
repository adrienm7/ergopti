--- tests/unit/ai/engine/remote/api_remote/test_api_remote_lease_behaviour.lua

--- ==============================================================================
--- MODULE: Access-Token Lease Boundaries
--- DESCRIPTION:
--- When a provider exchanges the stored key, a fresh token is used at once, a
--- refusal pause ends exactly on time, and entries without a key start no
--- exchange.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local MESSAGES = { { role = "user", content = "u" } }
local ENTRY = { id = "w", provider = "watsonx", token = "ibm-key", model = "ibm/granite",
	base_url = "https://us-south.ml.cloud.ibm.com/ml/gateway/v1" }

--- Answers an exchange with a token.
--- @param remote table
--- @param request table
local function grant(remote, request)
	local auth = remote.provider("watsonx").auth
	request.callback({ ok = true, status = 200,
		body = Json.encode({ [auth.token_field] = "access-1", [auth.expires_field] = 3600 }) })
end

helpers.describe("api_remote access lease", function()

	helpers.it("sends at once with a fresh token and waits for none", function()
		World.run(function(remote, world)
			helpers.assert_eq(remote.prewarm_access(ENTRY), true)
			grant(remote, world.posts[1])
			helpers.assert_eq(remote.prewarm_access(ENTRY), false)
			local ready = {}
			remote.prepare_access(ENTRY, function(ok, reason) ready[#ready + 1] = { ok, reason } end)
			helpers.assert_eq(ready[1][1], true)
			helpers.assert_eq(remote.chat(ENTRY, nil, MESSAGES, nil, nil, function() end), true)
			helpers.assert_eq(world.posts[2].headers.Authorization, "Bearer access-1")
			helpers.assert_eq(World.logged(world, "debug", "waits for its access token"), false)
		end)
	end)

	helpers.it("starts no exchange for an entry without a key or a provider without one", function()
		World.run(function(remote, world)
			helpers.assert_eq(remote.prewarm_access({ provider = "watsonx", token = "" }), false)
			helpers.assert_eq(remote.prewarm_access({ provider = "watsonx" }), false)
			helpers.assert_eq(remote.prewarm_access({ provider = "openai", token = "k" }), false)
			helpers.assert_eq(remote.prewarm_access(nil), false)
			helpers.assert_eq(#world.posts, 0)
			local ready = {}
			remote.prepare_access(nil, function(ok) ready[#ready + 1] = ok end)
			remote.prepare_access({ provider = "openai", token = "k" }, function(ok) ready[#ready + 1] = ok end)
			helpers.assert_eq(#ready, 2)
			helpers.assert_eq(ready[1], true)
		end)
	end)

	helpers.it("asks again exactly when the refusal pause ends", function()
		World.run(function(remote, world)
			remote.prewarm_access(ENTRY)
			world.posts[1].callback({ ok = false, status = 401 })
			local retry = require("ai.engine.api.access_tokens").RETRY_SECONDS
			local reasons = {}
			local function note(ok, reason) reasons[#reasons + 1] = { ok, reason } end
			world.now = world.now + retry - 1
			remote.prepare_access(ENTRY, note)
			helpers.assert_eq(#world.posts, 1)
			helpers.assert_eq(reasons[1][1], false)
			world.now = world.now + 1
			remote.prepare_access(ENTRY, note)
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(#reasons, 1)
		end)
	end)

	helpers.it("lists no models when the exchange is refused", function()
		World.run(function(remote, world)
			local states = {}
			helpers.assert_eq(remote.list_models(ENTRY, function(state) states[#states + 1] = state end), true)
			world.posts[1].callback({ ok = false, status = 401 })
			helpers.assert_eq(states[1].state, "failed")
			helpers.assert_eq(states[1].reason, "refused")
			helpers.assert_eq(remote.list_models(ENTRY, function(state) states[#states + 1] = state end), false)
			helpers.assert_eq(states[2].reason, "refused")
			helpers.assert_eq(#world.gets, 0)
		end)
	end)

	helpers.it("reports a probe that could not be sent once the token arrived", function()
		World.run(function(remote, world)
			local done = {}
			helpers.assert_eq(remote.test(ENTRY, function(...) done[#done + 1] = { ... } end), true)
			world.refuse = "post"
			grant(remote, world.posts[1])
			helpers.assert_eq(done[1][1], false)
			helpers.assert_eq(done[1][2], "HTTP transport unavailable")
		end)
	end)

end)

helpers.describe("api_remote access lease (2)", function()

	helpers.it("sends no probe to a caller withdrawn while the token is fetched", function()
		World.run(function(remote, world)
			local allowed, done = true, {}
			remote.test(ENTRY, function(...) done[#done + 1] = { ... } end, function() return allowed end)
			allowed = false
			grant(remote, world.posts[1])
			helpers.assert_eq(#world.posts, 1)
			helpers.assert_eq(#done, 0)
		end)
	end)

end)
