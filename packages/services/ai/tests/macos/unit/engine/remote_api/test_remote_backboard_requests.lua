--- tests/unit/ai/engine/remote_api/test_remote_backboard_requests.lua

--- ==============================================================================
--- MODULE: Remote Backboard Requests (macOS)
--- DESCRIPTION:
--- Pins the two-step Backboard exchange: one assistant per address and key,
--- then one message naming it, the failure each step reports, and the
--- authority the caller must still hold right before each request leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local BASE = "https://app.backboard.io/api"

--- Asks one Backboard answer for the agent; "asked" records what comes back.
local function ask(world, changes)
	changes = changes or {}
	world.remote.set_entries({ { id = "b", provider = "backboard", token = "stored", base_url = changes.base_url } })
	local asked = { answers = {}, failures = {} }
	local spec = changes.spec or { model = "openai/m", system = "sys", text = "hello" }
	world.remote.request_backboard("backboard", spec, function(answer) asked.answers[#asked.answers + 1] = answer end,
		function(reason) asked.failures[#asked.failures + 1] = reason end, nil, changes.current)
	world.reads[#world.reads].done(true, changes.key or "bb")
	return asked
end




-- =========================================
-- =========================================
-- ======= 1/ Assistant ====================
-- =========================================
-- =========================================

helpers.describe("remote Backboard: the assistant of a key", function()
	helpers.it("is created once per address and key", function()
		World.with(nil, function(world)
			ask(world)
			helpers.assert_eq(world.last().url, BASE .. "/assistants")
			helpers.assert_eq(world.last().client, "vision")
			world.reply(world.last(), 200, { assistant_id = "one" })
			helpers.assert_eq(world.last().url, BASE .. "/threads/messages")
			ask(world)
			helpers.assert_eq(world.last().url, BASE .. "/threads/messages", "the assistant is known")
			helpers.assert_eq(world.body(world.last()).assistant_id, "one")
			ask(world, { key = "other" })
			helpers.assert_eq(world.last().url, BASE .. "/assistants", "another key has its own")
			ask(world, { base_url = "https://eu.backboard.example" })
			helpers.assert_eq(world.last().url, "https://eu.backboard.example/assistants", "another address too")
			ask(world, { base_url = "https://eu.backboard.example/a", key = "bc" })
			world.reply(world.last(), 200, { assistant_id = "two" })
			ask(world, { base_url = "https://eu.backboard.example/ab", key = "c" })
			helpers.assert_eq(world.last().url, "https://eu.backboard.example/ab/assistants", "the two never run together")
		end)
	end)

	helpers.it("a failed creation reports its status and is not remembered", function()
		World.with(nil, function(world)
			for _, case in ipairs({
				{ { ok = false, status = 401, body = '{"message":"bad"}' }, "assistant_http_401", "HTTP 401 (bad)" },
				{ { ok = false, error = "offline" }, "assistant_http_unknown", "HTTP nil (offline)" },
				{ "no table", "assistant_http_unknown", "HTTP nil ()" },
				{ { ok = true, status = 200, body = '{"name":"x"}' }, "assistant_missing", "no assistant_id (keys: name)" },
				{ { ok = true, status = 200, body = "<html>" }, "assistant_missing", "no assistant_id (keys: nil)" },
				{ { ok = true, status = 200, body = "" }, "assistant_missing", "no assistant_id (keys: nil)" },
				{ { ok = true, status = 200, body = '"text"' }, "assistant_missing", "no assistant_id (keys: nil)" },
				{ { ok = true, status = 200 }, "assistant_missing", "no assistant_id (keys: nil)" },
			}) do
				world.logs = {}
				local before = #world.requests
				local asked = ask(world)
				helpers.assert_eq(world.last().url, BASE .. "/assistants")
				world.last().done(case[1])
				helpers.assert_eq(asked.failures, { case[2] })
				helpers.assert_eq(#world.requests, before + 1, "no message without an assistant")
				helpers.assert_eq(world.logged("error", case[3]), 1)
			end
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Message ======================
-- =========================================
-- =========================================

helpers.describe("remote Backboard: the message", function()
	helpers.it("names the assistant, the model, the texts and the questions", function()
		World.with(nil, function(world)
			local questions = { ok = { type = "text", instructions = "?" } }
			local asked = ask(world, { spec = { model = "openai/m/x", system = "sys", text = "hello", questions = questions } })
			world.reply(world.last(), 200, { assistant_id = "one" })
			helpers.assert_eq(world.body(world.last()), { content = "hello", assistant_id = "one", llm_provider = "openai",
				model_name = "m/x", system_prompt = "sys", memory = "off", stream = false, system_one = { questions = questions } })
			helpers.assert_eq(world.last().headers["X-API-Key"], "bb")
			world.reply(world.last(), 200, { content = "salut" })
			helpers.assert_eq(asked.answers, { { content = "salut" } })
			helpers.assert_eq(asked.failures, {})
		end)
	end)

	helpers.it("sends empty texts for missing ones", function()
		World.with(nil, function(world)
			ask(world, { spec = { model = "openai/m" } })
			world.reply(world.last(), 200, { assistant_id = "one" })
			helpers.assert_eq(world.body(world.last()).content, "")
			helpers.assert_eq(world.body(world.last()).system_prompt, "")
		end)
	end)

	helpers.it("refuses a model naming no provider before any request", function()
		World.with(nil, function(world)
			local asked = ask(world, { spec = { model = "m", text = "x" } })
			helpers.assert_eq(asked.failures, { "invalid_model" })
			helpers.assert_eq(#world.requests, 0)
			helpers.assert_eq(world.logged("error", "model 'm' names no provider"), 1)
		end)
	end)

	for _, step in ipairs({ "assistant", "message" }) do
		helpers.it("reports a body that cannot be encoded: " .. step, function()
			World.with(nil, function(world)
				local asked = step == "message" and ask(world) or nil
				local codec = require("core.fs.adapters.json_codec")
				local encode = codec.encode
				codec.encode = function() return nil, "no memory" end
				if step == "assistant" then asked = ask(world)
				else world.last().done({ ok = true, status = 200, body = '{"assistant_id":"one"}' }) end
				codec.encode = encode
				helpers.assert_eq(asked.failures, { "encode_failed" })
				helpers.assert_eq(#world.requests, step == "message" and 1 or 0)
				helpers.assert_eq(world.logged("error", "encode failed: no memory"), 1)
			end)
		end)
	end

	helpers.it("details a body that cannot be encoded to a prediction, and refuses a warmup over it", function()
		World.with(nil, function(world)
			world.select({ id = "b", provider = "backboard", token = "bb", model = "openai/m" })
			local codec = require("core.fs.adapters.json_codec")
			local encode, details = codec.encode, {}
			world.remote.request_raw(nil, "sys", "text", "", 0, 8, error, function(detail) details[#details + 1] = detail end)
			codec.encode = function() return nil, "no memory" end
			world.last().done({ ok = true, status = 200, body = '{"assistant_id":"one"}' })
			helpers.assert_eq(details, { { reason = "encode_failed", status = 0, message = "" } })
			world.remote.set_entries({ { id = "b", provider = "backboard", token = "other", model = "openai/m" } })
			helpers.assert_eq(world.remote.warmup("m"), false)
			codec.encode = encode
			helpers.assert_eq(#world.requests, 1)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Caller Authority =============
-- =========================================
-- =========================================

helpers.describe("remote Backboard: the caller's authority", function()
	helpers.it("is asked before each request, and only true admits it", function()
		World.with(nil, function(world)
			local asks = 0
			local asked = ask(world, { current = function() asks = asks + 1; return true end })
			helpers.assert_eq(asks, 1)
			world.reply(world.last(), 200, { assistant_id = "one" })
			helpers.assert_eq(asks, 2)
			helpers.assert_eq(#world.requests, 2)
			for _, refusal in ipairs({ false, "yes", "nothing" }) do
				asked = ask(world, { key = "k-" .. tostring(refusal), current = function()
					if refusal == "nothing" then return nil end
					return refusal
				end })
				helpers.assert_eq(asked.failures, { "cancelled" })
				helpers.assert_eq(#world.requests, 2)
			end
			helpers.assert_eq(world.logged("error", ""), 0, "a refusal is not an error")
		end)
	end)

	helpers.it("lost while the assistant is created, stops the message", function()
		World.with(nil, function(world)
			local held = true
			local asked = ask(world, { current = function() return held end })
			held = false
			world.reply(world.last(), 200, { assistant_id = "one" })
			helpers.assert_eq(asked.failures, { "cancelled" })
			helpers.assert_eq(#world.requests, 1)
		end)
	end)

	helpers.it("that cannot be read refuses and is reported", function()
		World.with(nil, function(world)
			local asked = ask(world, { current = function() error("owner exploded") end })
			helpers.assert_eq(asked.failures, { "cancelled" })
			helpers.assert_eq(#world.requests, 0)
			helpers.assert_eq(world.logged("error", "Backboard request authority check failed"), 1)
			local asks = 0
			asked = ask(world, { current = function() asks = asks + 1; assert(asks == 1, "owner exploded"); return true end })
			world.reply(world.last(), 200, { assistant_id = "one" })
			helpers.assert_eq(asked.failures, { "cancelled" })
			helpers.assert_eq(world.logged("error", "Backboard request authority check failed"), 2)
		end)
	end)

	helpers.it("a creation the client refuses leaves the warmup and the check unaccepted", function()
		World.with(nil, function(world)
			world.select({ id = "b", provider = "backboard", token = "bb", model = "openai/m" })
			world.clients.warmup.dispatch = false
			world.clients.check.dispatch = false
			helpers.assert_eq(world.remote.warmup("m"), false)
			helpers.assert_eq(world.remote.check_availability(nil, error, error, function() end), false)
			world.clients.warmup.dispatch = true
			helpers.assert_eq(world.remote.warmup("m"), true)
			world.reply(world.last(), 200, { assistant_id = "one" })
			helpers.assert_eq(world.remote.is_ready(), true)
			helpers.assert_eq(world.remote.warmup("m"), true, "a known assistant answers at once")
			helpers.assert_eq(world.remote.is_ready(), true)
		end)
	end)
end)
