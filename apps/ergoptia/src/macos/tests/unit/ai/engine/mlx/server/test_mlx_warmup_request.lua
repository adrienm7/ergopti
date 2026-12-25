--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_request.lua

--- ==============================================================================
--- MODULE: MLX warmup — request and verdict
--- DESCRIPTION:
--- Pins the payload each profile primes, which response makes the backend
--- ready, and that a superseded answer changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")
local Json = require("core.fs.adapters.json_codec")

local with_routes = Steps.with_routes
local posts = Steps.posts
local last_post = Steps.last_post
local keeps_intention = Steps.keeps_intention
local READY_BODY = Steps.READY_BODY
local COMPLETIONS = World.BASE_URL .. "/v1/completions"
local CHAT = World.BASE_URL .. "/v1/chat/completions"





-- ==========================
-- ==========================
-- ======= 1/ Payload =======
-- ==========================
-- ==========================

--- Sends one warmup and returns its request and decoded payload.
local function send(profile, prepare)
	local request, payload
	with_routes(function(world, api, double)
		if prepare then prepare(world, double) end
		helpers.assert_eq(api.warmup("short", profile), true)
		helpers.assert_eq(#posts(world), 1)
		request = last_post(world)
		payload = Json.decode(request.body)
		helpers.assert_eq(request.method, "POST")
		helpers.assert_eq(request.headers, { ["Content-Type"] = "application/json" })
	end)
	return request, payload
end

helpers.describe("MLX warmup payload, part 1", function()
	helpers.it("pings completions with one token without a profile", function()
		local request, payload = send(nil)
		helpers.assert_eq(request.url, COMPLETIONS)
		helpers.assert_eq(payload, { model = "short", prompt = " ", max_tokens = 1, temperature = 0 })
	end)

	helpers.it("pings when the profile resolves to no text", function()
		for _, prompt in ipairs({ "", false }) do
			local request, payload = send({ prompt = prompt })
			helpers.assert_eq(request.url, COMPLETIONS)
			helpers.assert_eq(payload, { model = "short", prompt = " ", max_tokens = 1, temperature = 0 })
		end
	end)

	helpers.it("resolves only a table profile, for one prediction", function()
		local profile = { prompt = "" }
		with_routes(function(world, api)
			api.warmup("short", profile)
			helpers.assert_eq(#world.profile_calls, 1)
			helpers.assert_true(world.profile_calls[1].profile == profile)
			helpers.assert_eq(world.profile_calls[1].count, 1)
		end)
		with_routes(function(world, api)
			helpers.assert_eq(api.warmup("short", "raw"), true)
			helpers.assert_eq(#world.profile_calls, 0)
		end)
	end)

	helpers.it("primes completions with the substituted prompt of a plain profile", function()
		local request, payload = send({ prompt = "{context}|{min_words}|{max_words}|{n}|{n}" })
		helpers.assert_eq(request.url, COMPLETIONS)
		helpers.assert_eq(payload, {
			model = "short", prompt = "Bonjour|1|5|1|1", max_tokens = 1, temperature = 0, stream = false,
		})
	end)

	helpers.it("primes chat with the answer format of an advanced profile", function()
		local request, payload = send({ prompt = "TAIL_CORRECTED: {n}" })
		helpers.assert_eq(request.url, CHAT)
		helpers.assert_eq(payload, {
			model = "short", max_tokens = 1, temperature = 0, stream = false,
			messages = { { role = "user", content = "TAIL_CORRECTED: 1\n\nBonjour" } },
		})
	end)

	helpers.it("primes chat with a labelled context for a prefix and tail profile", function()
		local request, payload = send({ prompt = "PREFIX then TAIL" })
		helpers.assert_eq(request.url, CHAT)
		helpers.assert_eq(payload.messages,
			{ { role = "user", content = 'PREFIX then TAIL\n\nPREFIX: "Bonjour"\nTAIL: "Bonjour"' } })
	end)

	helpers.it("needs both labels to use chat", function()
		helpers.assert_eq((send({ prompt = "only PREFIX" })).url, COMPLETIONS)
		helpers.assert_eq((send({ prompt = "only TAIL" })).url, COMPLETIONS)
	end)

	helpers.it("names the model by the most exact identifier known", function()
		local function model(prepare)
			local _, payload = send(nil, prepare)
			return payload.model
		end
		helpers.assert_eq(model(function(_, double) double.hf_path = "hf" end), "hf")
		helpers.assert_eq(model(function(_, double) double.hf_path, double.server_model = "hf", "server" end), "server")
		helpers.assert_eq(model(function(_, double)
			double.hf_path, double.server_model, double.active_model = "hf", "server", "/snapshot"
		end), "/snapshot")
	end)
end)

helpers.describe("MLX warmup payload, part 2", function()
	helpers.it("falls back to the ping when the profile payload cannot be encoded", function()
		for _, prompt in ipairs({ "plain", "PREFIX TAIL" }) do
			local _, payload = send({ prompt = prompt }, function(world) world.encode_outcomes = { "refuse" } end)
			helpers.assert_eq(payload, { model = "short", prompt = " ", max_tokens = 1, temperature = 0 })
		end
	end)

	helpers.it("refuses to warm when even the ping cannot be encoded", function()
		with_routes(function(world, api, double)
			world.encode_outcomes = { "refuse" }
			helpers.assert_eq(api.warmup("short", nil), false)
			helpers.assert_eq({ #posts(world), world.after_calls }, { 0, 0 })
			helpers.assert_eq(world.logged("error", "fallback encode failed — SCRIPTED_ENCODE"), 1)
			helpers.assert_eq(keeps_intention(world, api, double), false)
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Verdict =======
-- ==========================
-- ==========================

helpers.describe("MLX warmup verdict, part 1", function()
	helpers.it("becomes ready once on a 200 that holds choices", function()
		with_routes(function(world, api, double)
			helpers.assert_eq(api.warmup("m", { id = "basic", prompt = "" }), true)
			helpers.assert_eq(api.is_ready(), false)
			helpers.assert_eq(#world.live(30), 1)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), true)
			helpers.assert_eq(#world.live(), 0, "a ready backend arms no retry and keeps no timeout")
			helpers.assert_eq(world.notices, {
				{ title = "tr:llm.server_ready_title", body = "tr:llm.server_mlx_ready_body", kind = "success" },
			})
			helpers.assert_eq(world.logged("info", "sending warmup POST to '" .. COMPLETIONS .. "' for model 'm'"), 1)
			helpers.assert_eq(world.logged("warn", "status=200 has_tokens=true body_len=" .. #READY_BODY), 1)
			helpers.assert_eq(world.logged("warn", "KV cache primed (profile: basic)"), 1)
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(#posts(world), 1)
			helpers.assert_eq(world.logged("debug", "backend already ready"), 1)
			helpers.assert_eq(keeps_intention(world, api, double), false)
		end)
	end)

	helpers.it("names the default profile when none has an identifier", function()
		for _, profile in ipairs({ false, { prompt = "" } }) do
			with_routes(function(world, api)
				api.warmup("m", profile)
				last_post(world).answer(200, READY_BODY)
				helpers.assert_eq(world.logged("warn", "KV cache primed (profile: default)"), 1)
			end)
		end
	end)

	for _, case in ipairs({ { 200, "{}" }, { 500, READY_BODY }, { 201, READY_BODY }, { 404, "" } }) do
		helpers.it("retries in two seconds after " .. case[1] .. " " .. case[2], function()
			with_routes(function(world, api, double)
				local profile = { prompt = "plain" }
				api.warmup("m", profile)
				last_post(world).answer(case[1], case[2])
				helpers.assert_eq(api.is_ready(), false)
				helpers.assert_eq(#world.notices, 0)
				helpers.assert_eq(#world.live(), 1)
				helpers.assert_eq(#world.live(2), 1)
				helpers.assert_eq(world.logged("warn", "MLX warmup returned " .. case[1]), 1)
				helpers.assert_eq(double.calls.mark_undiscovered or 0, case[1] == 404 and 1 or 0)
				double.discovered = true
				world.fire(2)
				helpers.assert_eq(#posts(world), 2)
				helpers.assert_eq(last_post(world).body, posts(world)[1].body)
				last_post(world).answer(200, READY_BODY)
				helpers.assert_eq(api.is_ready(), true)
			end)
		end)
	end

	helpers.it("describes a response without a body", function()
		with_routes(function(world, api)
			world.warmup_client.post = function(_, _, _, callback)
				callback({ status = 200 })
				return true
			end
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(api.is_ready(), false)
			helpers.assert_eq(world.logged("warn", "status=200 has_tokens=false body_len=nil."), 1)
			helpers.assert_eq(#world.live(2), 1)
		end)
	end)
end)

helpers.describe("MLX warmup verdict, part 2", function()
	helpers.it("sends one request at a time", function()
		with_routes(function(world, api)
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(#posts(world), 1)
			helpers.assert_eq(world.logged("debug", "request already in flight"), 1)
			last_post(world).answer(500)
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(#posts(world), 2)
		end)
	end)

	helpers.it("applies an answer delivered inside the dispatch only once it committed", function()
		with_routes(function(world, api)
			world.warmup_client.post_outcomes = { "sync" }
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(api.is_ready(), true)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(#world.notices, 1)
		end)
	end)

	for _, outcome in ipairs({ "sync_false", "false", "nil", "throw" }) do
		helpers.it("discards the answers of a dispatch answering " .. outcome, function()
			with_routes(function(world, api, double)
				world.warmup_client.post_outcomes = { outcome }
				helpers.assert_eq(api.warmup("m", nil), false)
				helpers.assert_eq(#world.live(), 0)
				last_post(world).answer(200, READY_BODY)
				helpers.assert_eq(api.is_ready(), false)
				helpers.assert_eq(world.logged("error", "Warmup POST dispatch did not commit"), 1)
				helpers.assert_eq(keeps_intention(world, api, double), false)
				helpers.assert_eq(api.warmup("m", nil), true)
				helpers.assert_eq(#posts(world), 2)
			end)
		end)
	end
end)





-- ====================================
-- ====================================
-- ======= 3/ Superseded Answer =======
-- ====================================
-- ====================================

local revocations = {
	reset = function(api) api.reset_endpoints() end,
	stop = function(api) api.stop_warmup() end,
	failure = function(api) api.mark_load_failed("m", false) end,
}

helpers.describe("MLX warmup superseded answer", function()
	for name, revoke in pairs(revocations) do
		helpers.it("cannot make the backend ready after a " .. name, function()
			with_routes(function(world, api)
				api.warmup("m", nil)
				revoke(api)
				helpers.assert_eq(#world.live(), 0)
				last_post(world).answer(200, READY_BODY)
				helpers.assert_eq(api.is_ready(), false)
				helpers.assert_eq(#world.live(), 0)
				helpers.assert_eq(#world.notices, 0)
				helpers.assert_eq(world.logged("debug", "Discarding stale warmup response (gen 0 != 1)"), 1)
			end)
		end)
	end

	helpers.it("leaves the next request its own hard timeout", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.fire(30)
			world.fire(2)
			helpers.assert_eq(#world.live(30), 1)
			posts(world)[1].answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), false)
			helpers.assert_eq(#world.live(30), 1)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), true)
		end)
	end)

	helpers.it("starts the new model right after a reset", function()
		with_routes(function(world, api)
			api.warmup("old", nil)
			api.reset_endpoints()
			helpers.assert_eq(api.warmup("new", nil), true)
			helpers.assert_eq(Json.decode(last_post(world).body).model, "new")
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), true)
			api.reset_endpoints()
			helpers.assert_eq(api.is_ready(), false)
		end)
	end)
end)
