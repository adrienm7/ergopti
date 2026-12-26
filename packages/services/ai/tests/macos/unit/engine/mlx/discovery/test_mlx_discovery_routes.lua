--- tests/unit/ai/engine/mlx/discovery/test_mlx_discovery_routes.lua

--- ==============================================================================
--- MODULE: MLX discovery — route probing and publication
--- DESCRIPTION:
--- Drives the real discovery module through its POST probes and pins which HTTP
--- answers prove a route, which payload each route receives, and which routes a
--- superseded cycle may still publish (none).
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")
local Json = require("core.fs.adapters.json_codec")

local BASE = World.BASE_URL

--- Returns the most recent POST probe.
local function last_probe(world) return world.probe.requests[#world.probe.requests] end





-- ================================
-- ================================
-- ======= 1/ Cached Routes =======
-- ================================
-- ================================

helpers.describe("MLX discovery cached routes", function()
	helpers.it("starts on the /v1 routes of the injected address and follows a new one", function()
		World.discovery(function(_, discovery)
			helpers.assert_eq(discovery.get_completions_endpoint(), BASE .. "/v1/completions")
			helpers.assert_eq(discovery.get_chat_endpoint(), BASE .. "/v1/chat/completions")
			helpers.assert_eq(discovery.is_discovered(), false)
			discovery.set_base_url("http://127.0.0.1:4000")
			helpers.assert_eq(discovery.get_completions_endpoint(), "http://127.0.0.1:4000/v1/completions")
			helpers.assert_eq(discovery.get_chat_endpoint(), "http://127.0.0.1:4000/v1/chat/completions")
		end)
	end)

	helpers.it("probes the address set last", function()
		World.discovery(function(world, discovery)
			discovery.set_base_url("http://127.0.0.1:4000")
			discovery.discover()
			World.reach_probes(world)
			helpers.assert_eq(world.tasks[1].args[#world.tasks[1].args], "http://127.0.0.1:4000/v1/models")
			helpers.assert_eq(last_probe(world).url, "http://127.0.0.1:4000/v1/completions")
		end)
	end)

	helpers.it("keeps the discovered routes across a reset", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.reach_probes(world)
			last_probe(world).answer(404)
			last_probe(world).answer(200)
			last_probe(world).answer(404)
			last_probe(world).answer(200)
			helpers.assert_eq(discovery.reset(), true)
			helpers.assert_eq(discovery.is_discovered(), false)
			helpers.assert_eq(discovery.get_completions_endpoint(), BASE .. "/completions")
			helpers.assert_eq(discovery.get_chat_endpoint(), BASE .. "/chat/completions")
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Accepted Status =======
-- ==================================
-- ==================================

helpers.describe("MLX discovery route verdict", function()
	for _, status in ipairs({ 200, 400, 403, 405, 422, 500 }) do
		helpers.it("accepts a route that answers " .. status, function()
			World.discovery(function(world, discovery)
				local answered = 0
				discovery.discover(function() answered = answered + 1 end)
				World.reach_probes(world)
				last_probe(world).answer(status)
				helpers.assert_eq(discovery.is_discovered(), true)
				helpers.assert_eq(answered, 1)
				helpers.assert_eq(discovery.get_completions_endpoint(), BASE .. "/v1/completions")
				helpers.assert_eq(world.logged("info", "(completions): /v1/completions -> HTTP " .. status), 1)
			end)
		end)
	end

	for _, status in ipairs({ 404, 199, 100, 0, -1, "200" }) do
		helpers.it("tries the next candidate after " .. type(status) .. " " .. tostring(status), function()
			World.discovery(function(world, discovery)
				discovery.discover()
				World.reach_probes(world)
				last_probe(world).answer(status)
				helpers.assert_eq(discovery.is_discovered(), false)
				helpers.assert_eq(#world.probe.requests, 2)
				helpers.assert_eq(last_probe(world).url, BASE .. "/completions")
				helpers.assert_eq(world.logged("debug", "trying next candidate"), 1)
				last_probe(world).answer(200)
				helpers.assert_eq(discovery.is_discovered(), true)
				helpers.assert_eq(discovery.get_completions_endpoint(), BASE .. "/completions")
			end)
		end)
	end
end)





-- ==============================
-- ==============================
-- ======= 3/ Probe Order =======
-- ==============================
-- ==============================

helpers.describe("MLX discovery probe sequence, part 1", function()
	helpers.it("sends each kind its own one-token JSON payload", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.reach_probes(world)
			local completions = last_probe(world)
			helpers.assert_eq(completions.method, "POST")
			helpers.assert_eq(completions.headers, { ["Content-Type"] = "application/json" })
			helpers.assert_eq(Json.decode(completions.body), { prompt = " ", max_tokens = 1 })
			completions.answer(200)
			local chat = last_probe(world)
			helpers.assert_eq(chat.url, BASE .. "/v1/chat/completions")
			helpers.assert_eq(chat.headers, { ["Content-Type"] = "application/json" })
			helpers.assert_eq(Json.decode(chat.body),
				{ messages = { { role = "user", content = " " } }, max_tokens = 1 })
		end)
	end)

	helpers.it("resolves on completions and learns the chat route in the background", function()
		World.discovery(function(world, discovery)
			local answered = 0
			discovery.discover(function() answered = answered + 1 end)
			World.reach_probes(world)
			last_probe(world).answer(200)
			helpers.assert_eq(answered, 1, "the critical path never waits for the chat probe")
			helpers.assert_eq(world.logged("warn", "MLX endpoints resolved: completions=" .. BASE
				.. "/v1/completions, chat=" .. BASE .. "/v1/chat/completions."), 1)
			last_probe(world).answer(404)
			helpers.assert_eq(discovery.get_chat_endpoint(), BASE .. "/v1/chat/completions")
			last_probe(world).answer(200)
			helpers.assert_eq(discovery.get_chat_endpoint(), BASE .. "/chat/completions")
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(#world.probe.requests, 3)
		end)
	end)

	helpers.it("keeps the known chat route when the background probe finds none", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.reach_probes(world)
			last_probe(world).answer(200)
			last_probe(world).answer(404)
			last_probe(world).answer(404)
			helpers.assert_eq(discovery.get_chat_endpoint(), BASE .. "/v1/chat/completions")
			helpers.assert_eq(discovery.is_discovered(), true)
			helpers.assert_eq(#world.probe.requests, 3)
		end)
	end)

	helpers.it("falls back to a server that only exposes chat", function()
		World.discovery(function(world, discovery)
			local answered = 0
			discovery.discover(function() answered = answered + 1 end)
			World.reach_probes(world)
			last_probe(world).answer(404)
			last_probe(world).answer(404)
			helpers.assert_eq(answered, 0)
			last_probe(world).answer(404)
			last_probe(world).answer(200)
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(discovery.is_discovered(), true)
			helpers.assert_eq(discovery.get_completions_endpoint(), BASE .. "/v1/completions")
			helpers.assert_eq(discovery.get_chat_endpoint(), BASE .. "/chat/completions")
			helpers.assert_eq(#world.probe.requests, 4)
		end)
	end)
end)

helpers.describe("MLX discovery probe sequence, part 2", function()
	helpers.it("answers its waiters but stays undiscovered when every route is 404", function()
		World.discovery(function(world, discovery)
			local answered = 0
			discovery.discover(function() answered = answered + 1 end)
			World.reach_probes(world)
			for _ = 1, 4 do last_probe(world).answer(404) end
			helpers.assert_eq(#world.probe.requests, 4)
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(discovery.is_discovered(), false)
			helpers.assert_eq(discovery.is_active(), false)
			helpers.assert_eq(world.logged("warn", "all candidates returned 404"), 1)
			helpers.assert_eq(world.logged("warn", "MLX endpoints resolved"), 0)
		end)
	end)

	helpers.it("ends one cycle once when its probe answers twice", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.reach_probes(world)
			local probe = last_probe(world)
			probe.answer(200)
			probe.answer(200)
			helpers.assert_eq(world.logged("warn", "MLX endpoints resolved"), 1)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Superseded Cycle =======
-- ===================================
-- ===================================

helpers.describe("MLX discovery superseded cycle", function()
	for _, revoke in ipairs({ "reset", "stop" }) do
		helpers.it("discards a completions route found after " .. revoke, function()
			World.discovery(function(world, discovery)
				local answered = 0
				discovery.discover(function() answered = answered + 1 end)
				World.reach_probes(world)
				last_probe(world).answer(404)
				local late = last_probe(world)
				helpers.assert_eq(discovery[revoke](), true)
				late.answer(200)
				helpers.assert_eq(discovery.get_completions_endpoint(), BASE .. "/v1/completions")
				helpers.assert_eq(discovery.is_discovered(), false)
				helpers.assert_eq(answered, 0)
				helpers.assert_eq(#world.probe.requests, 2, "a stale cycle must not probe chat")
				helpers.assert_eq(world.logged("debug", "stale completions probe discarded (gen 0 != 1)"), 1)
			end)
		end)

		helpers.it("discards a background chat route found after " .. revoke, function()
			World.discovery(function(world, discovery)
				discovery.discover()
				World.reach_probes(world)
				last_probe(world).answer(200)
				last_probe(world).answer(404)
				local late = last_probe(world)
				discovery[revoke]()
				late.answer(200)
				helpers.assert_eq(discovery.get_chat_endpoint(), BASE .. "/v1/chat/completions")
			end)
		end)

		helpers.it("discards a fallback chat route found after " .. revoke, function()
			World.discovery(function(world, discovery)
				discovery.discover()
				World.reach_probes(world)
				for _ = 1, 3 do last_probe(world).answer(404) end
				local late = last_probe(world)
				discovery[revoke]()
				late.answer(200)
				helpers.assert_eq(discovery.get_chat_endpoint(), BASE .. "/v1/chat/completions")
				helpers.assert_eq(discovery.is_discovered(), false)
				helpers.assert_eq(world.logged("debug", "stale chat-fallback probe discarded (gen 0 != 1)"), 1)
			end)
		end)
	end

	helpers.it("lets a new cycle run to success beside a superseded one", function()
		World.discovery(function(world, discovery)
			local answered = {}
			discovery.discover(function() answered[#answered + 1] = "old" end)
			World.reach_probes(world)
			local late = last_probe(world)
			discovery.reset()
			discovery.discover(function() answered[#answered + 1] = "new" end)
			late.answer(200)
			helpers.assert_eq(answered, {})
			World.reach_probes(world)
			last_probe(world).answer(200)
			helpers.assert_eq(answered, { "new" })
			helpers.assert_eq(discovery.is_discovered(), true)
		end)
	end)
end)
