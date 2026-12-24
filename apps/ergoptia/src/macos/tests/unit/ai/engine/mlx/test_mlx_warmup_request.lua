--- tests/unit/ai/engine/mlx/test_mlx_warmup_request.lua

--- ==============================================================================
--- MODULE: MLX warmup — request, verdict and retry
--- DESCRIPTION:
--- Drives the real warmup over known routes. Pins the payload each profile
--- primes, which response makes the backend ready, the hard timeout, the retry
--- chain and the budgets that end it, and every refused acquisition.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")
local Json = require("core.fs.adapters.json_codec")

local COMPLETIONS = World.BASE_URL .. "/v1/completions"
local CHAT = World.BASE_URL .. "/v1/chat/completions"
local READY_BODY = '{"choices":[{"text":"a"}]}'

--- Runs one scenario with routes already discovered.
--- @param scenario function Receives (world, api, discovery_double).
local function with_routes(scenario)
	local double = World.known_discovery()
	World.run({ discovery = double }, function(world, api) scenario(world, api, double) end)
end

--- Returns every warmup POST sent so far.
local function posts(world) return world.warmup_client.requests end

--- Returns the latest warmup POST.
local function last_post(world) return posts(world)[#posts(world)] end

--- Tells whether a pause then a resume would restart the warmup: the public
--- effect of the intention the controller still owns.
local function keeps_intention(world, api, double)
	local before = #posts(world) + (double.calls.discover or 0)
	assert(api.pause_warmup() == true, "the pause must settle")
	api.resume_warmup()
	return #posts(world) + (double.calls.discover or 0) > before
end





-- ==========================
-- ==========================
-- ======= 1/ Payload =======
-- ==========================
-- ==========================

helpers.describe("MLX warmup payload", function()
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

helpers.describe("MLX warmup verdict", function()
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





-- =================================
-- =================================
-- ======= 3/ Superseded Answer ====
-- =================================
-- =================================

helpers.describe("MLX warmup superseded answer", function()
	local revocations = {
		reset = function(api) api.reset_endpoints() end,
		stop = function(api) api.stop_warmup() end,
		failure = function(api) api.mark_load_failed("m", false) end,
	}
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





-- ===============================
-- ===============================
-- ======= 4/ Hard Timeout =======
-- ===============================
-- ===============================

helpers.describe("MLX warmup hard timeout", function()
	helpers.it("abandons the request after 30 seconds and retries it", function()
		with_routes(function(world, api, double)
			local profile = { prompt = "plain" }
			api.warmup("m", profile)
			local entry = world.fire(30)
			helpers.assert_eq(#world.live(), 1)
			helpers.assert_eq(world.logged("warn", "timed out after 30s — unblocking and retrying in 2s (gen 1)"), 1)
			posts(world)[1].answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), false, "the abandoned request answers nobody")
			entry.fn()
			helpers.assert_eq(#world.live(2), 1)
			world.fire(2)
			helpers.assert_eq(#posts(world), 2)
			helpers.assert_eq(last_post(world).body, posts(world)[1].body)
			entry.fn()
			helpers.assert_eq(#world.live(30), 1, "an old timer cannot end the new request")
			helpers.assert_eq(keeps_intention(world, api, double), true)
		end)
	end)

	helpers.it("does nothing while its fired timer holds cleanup debt", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.live(30)[1].fn()
			helpers.assert_eq(#world.live(2), 0)
			helpers.assert_eq(world.logged("error", "hard timeout fired with exact timer cleanup debt retained"), 1)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), true)
		end)
	end)

	helpers.it("does nothing for a request already answered or revoked", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.cancel_outcomes = { "false" }
			last_post(world).answer(500)
			helpers.assert_eq({ #world.live(30), #world.live(2) }, { 1, 1 })
			world.fire(30)
			helpers.assert_eq(#world.live(2), 1)
			helpers.assert_eq(world.logged("warn", "timed out"), 0)
		end)
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.cancel_outcomes = { "false" }
			api.reset_endpoints()
			api.warmup("m", nil)
			helpers.assert_eq(#posts(world), 2)
		end)
	end)

	helpers.it("cannot end a newer request once its own was revoked", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(api.reset_endpoints(), false)
			world.fire(30)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(world.logged("warn", "timed out"), 0)
		end)
	end)

	for _, outcome in ipairs({ "refuse", "throw", "nil", "debt" }) do
		helpers.it("sends nothing when its timer answers " .. outcome, function()
			with_routes(function(world, api, double)
				world.after_outcomes = { outcome }
				helpers.assert_eq(api.warmup("m", nil), false)
				helpers.assert_eq(#posts(world), 0)
				helpers.assert_eq(#world.live(30), outcome == "debt" and 1 or 0)
				helpers.assert_eq(world.logged("error", "hard-timeout timer did not commit; POST dispatch refused"), 1)
				helpers.assert_eq(world.logged("error", "SCRIPTED_AFTER"), outcome == "throw" and 1 or 0)
				if outcome ~= "debt" then
					helpers.assert_eq(keeps_intention(world, api, double), false)
				end
				helpers.assert_eq(api.warmup("m", nil), true)
				helpers.assert_eq(#world.live(30), 1)
			end)
		end)
	end

	helpers.it("sends nothing while the previous timeout cannot be cancelled", function()
		for _, outcome in ipairs({ "false", "nil", "throw" }) do
			with_routes(function(world, api)
				world.after_outcomes = { "debt" }
				api.warmup("m", nil)
				world.cancel_outcomes = { outcome }
				helpers.assert_eq(api.warmup("m", nil), false)
				helpers.assert_eq(#posts(world), 0)
				helpers.assert_eq(world.logged("error", "Warmup timeout timer cleanup was refused"), 1)
				helpers.assert_eq(world.logged("error", "predecessor hard-timeout cleanup remains pending"), 1)
			end)
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 5/ Retry Chain =======
-- ==============================
-- ==============================

helpers.describe("MLX warmup retry chain", function()
	--- Brings the warmup to its first scheduled retry.
	local function fail_once(world, api)
		api.warmup("m", nil)
		last_post(world).answer(500)
	end

	helpers.it("is an ordinary event that logs no error", function()
		with_routes(function(world, api)
			fail_once(world, api)
			world.fire(2)
			helpers.assert_eq(#posts(world), 2)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("ends when the retried request cannot be dispatched", function()
		with_routes(function(world, api, double)
			fail_once(world, api)
			world.warmup_client.post_outcomes = { "false" }
			world.fire(2)
			helpers.assert_eq({ #posts(world), #world.live() }, { 2, 0 })
			helpers.assert_eq(keeps_intention(world, api, double), false)
		end)
	end)

	helpers.it("keeps one retry when another failure arrives first", function()
		with_routes(function(world, api)
			fail_once(world, api)
			local first = world.live(2)[1]
			api.warmup("m", nil)
			last_post(world).answer(500)
			helpers.assert_eq(#world.live(2), 1)
			first.fn()
			helpers.assert_eq(#posts(world), 2, "a replaced retry is inert")
		end)
	end)

	helpers.it("arms no second retry over one it cannot cancel", function()
		with_routes(function(world, api)
			fail_once(world, api)
			api.warmup("m", nil)
			world.cancel_outcomes = { "ok", "false" }
			last_post(world).answer(500)
			helpers.assert_eq(#world.live(2), 1)
			helpers.assert_eq(world.after_calls, 3)
			helpers.assert_eq(world.logged("error", "Warmup retry timer cleanup was refused"), 1)
			helpers.assert_eq(world.logged("error", "predecessor retry cleanup remains pending"), 1)
		end)
	end)

	helpers.it("does nothing while its fired timer holds cleanup debt", function()
		with_routes(function(world, api)
			fail_once(world, api)
			world.live(2)[1].fn()
			helpers.assert_eq(#posts(world), 1)
			helpers.assert_eq(world.logged("error", "retry fired with exact timer cleanup debt retained"), 1)
		end)
	end)

	for name, revoke in pairs({
		reset = function(api) return api.reset_endpoints() end,
		stop = function(api) return api.stop_warmup() end,
	}) do
		helpers.it("ends with a " .. name .. ", even one that could not cancel it", function()
			with_routes(function(world, api)
				fail_once(world, api)
				helpers.assert_eq(revoke(api), true)
				helpers.assert_eq(#world.live(), 0)
			end)
			with_routes(function(world, api)
				fail_once(world, api)
				world.cancel_outcomes = { "false" }
				helpers.assert_eq(revoke(api), false)
				world.fire(2)
				helpers.assert_eq(#posts(world), 1)
			end)
		end)
	end

	for _, outcome in ipairs({ "refuse", "throw", "nil", "debt" }) do
		helpers.it("gives its intention up when its timer answers " .. outcome, function()
			for _, trigger in ipairs({ "answer", "timeout" }) do
				with_routes(function(world, api, double)
					api.warmup("m", nil)
					world.after_outcomes = { outcome }
					if trigger == "answer" then last_post(world).answer(500) else world.fire(30) end
					helpers.assert_eq(world.logged("error", "Warmup retry timer did not commit: "), 1)
					helpers.assert_eq(world.logged("error", "SCRIPTED_AFTER"), outcome == "throw" and 1 or 0)
					helpers.assert_eq(#world.live(2), outcome == "debt" and 1 or 0)
					world.warmup_client.active = false
					helpers.assert_eq(keeps_intention(world, api, double), outcome == "debt",
						"only a retained native timer still counts as work")
				end)
			end
		end)
	end
end)





-- ==========================
-- ==========================
-- ======= 6/ Budgets =======
-- ==========================
-- ==========================

helpers.describe("MLX warmup budgets", function()
	helpers.it("gives a model up after 120 seconds of failures and tells the user once", function()
		with_routes(function(world, api, double)
			api.warmup("big", nil)
			last_post(world).answer(500)
			local started = world.now
			world.now = started + 117.9
			world.fire(2)
			helpers.assert_eq(#posts(world), 2)
			last_post(world).answer(500)
			world.now = started + 118
			world.fire(2)
			helpers.assert_eq(#posts(world), 2)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(world.notices, {
				{ title = "tr:mlx.model_incompatible_title", body = "incompatible <big>", kind = "error" },
			})
			helpers.assert_eq(world.logged("error", "MLX warmup for 'big' gave up after 120s"), 1)
			helpers.assert_eq(api.warmup("big", nil), false)
			helpers.assert_eq(#posts(world), 2)
			helpers.assert_eq(world.logged("debug", "model 'big' already marked as failed to load"), 1)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(keeps_intention(world, api, double), false)
		end)
	end)

	helpers.it("answers false to the caller that exhausts the budget", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(500)
			world.now = world.now + 120
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)

	helpers.it("gives the next model a fresh budget", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(500)
			world.now = world.now + 100
			api.reset_endpoints()
			api.warmup("n", nil)
			last_post(world).answer(500)
			world.now = world.now + 100
			helpers.assert_eq(api.warmup("n", nil), true)
			helpers.assert_eq(api.is_load_failed(), false)
			api.mark_load_failed("n", true)
			api.reset_endpoints()
			helpers.assert_eq(api.is_load_failed(), false)
			api.mark_load_failed("o", true)
			helpers.assert_eq(#world.notices, 2, "a new launch may fail audibly again")
		end)
	end)

	helpers.it("waits 300 seconds for discovery, apart from the warmup budget", function()
		with_routes(function(world, api, double)
			double.discovered = false
			helpers.assert_eq(api.warmup("m", nil), true)
			world.now = world.now + 299.9
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(double.calls.discover, 2)
			double.discovered = true
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(#posts(world), 1, "discovery time is not warmup time")
		end)
		with_routes(function(world, api, double)
			double.discovered = false
			api.warmup("m", nil)
			world.now = world.now + 300
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(double.calls.discover, 1)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.logged("error", "MLX discovery for 'm' gave up after 300s"), 1)
			api.reset_endpoints()
			helpers.assert_eq(api.warmup("m", nil), true)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 7/ Discovery Hand-Off ====
-- ==================================
-- ==================================

helpers.describe("MLX warmup discovery hand-off", function()
	helpers.it("discovers first, for the expected model, then sends the request", function()
		with_routes(function(world, api, double)
			double.discovered = false
			local profile = { prompt = "plain" }
			helpers.assert_eq(api.warmup("m", profile), true)
			helpers.assert_eq(double.expected, "m")
			helpers.assert_eq(#posts(world), 0)
			helpers.assert_eq(world.logged("debug",
				"model='m' _is_ready=false _warmup_in_flight=false _endpoints_discovered=false"), 1)
			helpers.assert_eq(world.logged("debug", "triggering discovery"), 1)
			double.discovered = true
			double.on_done()
			helpers.assert_eq(#posts(world), 1)
			local payload = Json.decode(last_post(world).body)
			helpers.assert_eq({ payload.model, payload.prompt }, { "m", "plain" })
			helpers.assert_eq(double.calls.discover, 1)
		end)
	end)

	helpers.it("still owns its intention while discovery runs", function()
		with_routes(function(world, api, double)
			double.discovered = false
			api.warmup("m", nil)
			helpers.assert_eq(keeps_intention(world, api, double), true)
		end)
	end)

	for name, discover in pairs({
		["false"] = function() return false end,
		["nil"] = function() return nil end,
		["throw"] = function() error("DISCOVER") end,
	}) do
		helpers.it("is refused when discovery answers " .. name, function()
			with_routes(function(world, api, double)
				double.discovered = false
				local real = double.discover
				double.discover = discover
				helpers.assert_eq(api.warmup("m", nil), false)
				helpers.assert_eq(world.logged("error", "Warmup discovery dispatch did not commit"), 1)
				double.discover = real
				helpers.assert_eq(keeps_intention(world, api, double), false)
			end)
		end)
	end
end)





-- ===============================
-- ===============================
-- ======= 8/ Declared Failure ===
-- ===============================
-- ===============================

helpers.describe("MLX declared load failure", function()
	helpers.it("ends the running warmup and notifies at most once", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			api.mark_load_failed("m", false)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq({ api.is_load_failed(), api.is_ready(), #world.notices }, { true, false, 0 })
			api.mark_load_failed("m", true)
			api.mark_load_failed("m", true)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.logged("error", "MLX model 'm' marked as failed to load"), 1)
			world.warmup_client.active = false
			helpers.assert_eq(keeps_intention(world, api, double), false)
		end)
	end)

	helpers.it("revokes a ready backend", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(200, READY_BODY)
			api.mark_load_failed("m", false)
			helpers.assert_eq(api.is_ready(), false)
		end)
	end)

	helpers.it("ends the retry chain", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(500)
			api.mark_load_failed("m", false)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)

	helpers.it("survives a notification that raises", function()
		with_routes(function(world, api)
			world.notify_throws = true
			api.mark_load_failed(nil, true)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(world.notices[1].body, "incompatible <nil>")
		end)
	end)
end)
