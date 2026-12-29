--- tests/unit/ai/engine/remote_api/test_remote_repeated_reply.lua

--- ==============================================================================
--- MODULE: A Reply That Comes Twice (macOS)
--- DESCRIPTION:
--- The native layer that calls back again with a reply already handled changes
--- nothing: an answer is delivered once, a refusal that comes again does not
--- fail the second try it caused, and one created Backboard assistant gets one
--- message. The real HTTP client stands between the backend and the native calls.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local HTTP = "core.network.adapters.http_client"
local THINKING_REFUSED = '{"error":{"message":"Unknown parameter: reasoning_effort"}}'

--- Runs a callback over the backend and its real HTTP client.
--- @param entry table The active entry.
--- @param callback function Receives (world, native): native[i] answers the i-th native POST.
local function with_native(entry, callback)
	local native = {}
	World.with({ prepare = function()
		package.loaded[HTTP] = nil
		local function send(url, method, body, _, done)
			if method == "POST" then native[#native + 1] = { url = url, body = body, done = done } end
		end
		hs.http.doAsyncRequest = send
		hs.http.asyncPost = function(url, body, headers, done) send(url, "POST", body, headers, done) end
		hs.http.asyncGet = function(url, headers, done) send(url, "GET", nil, headers, done) end
	end }, function(world)
		world.select(entry)
		callback(world, native)
	end)
end

--- Records what a caller hears.
local function ear()
	local heard = {}
	return heard, function(answer) heard[#heard + 1] = { text = answer } end,
		function(reason) heard[#heard + 1] = { failed = reason } end
end

--- A chat completion holding a text.
local function completion(text)
	return '{"choices":[{"message":{"content":"' .. text .. '"}}]}'
end

helpers.describe("remote API: a native reply that comes twice", function()
	local OPENAI = { id = "a", provider = "openai", token = "sk", model = "gpt-6" }

	helpers.it("hands an agent's answer over once", function()
		with_native(OPENAI, function(world, native)
			local heard, on_text, on_fail = ear()
			world.remote.request_chat("openai", "gpt-6", { model = "gpt-6" }, on_text, on_fail)
			world.reads[1].done(true, "sk")
			native[1].done(200, completion("Hello"), {})
			native[1].done(200, completion("Hello"), {})
			helpers.assert_eq(heard, { { text = "Hello" } })
		end)
	end)

	helpers.it("keeps the second try of an agent request when its refusal comes again", function()
		with_native(OPENAI, function(world, native)
			local heard, on_text, on_fail = ear()
			world.remote.request_chat("openai", "gpt-6", { model = "gpt-6" }, on_text, on_fail)
			world.reads[1].done(true, "sk")
			native[1].done(400, THINKING_REFUSED, {})
			native[1].done(400, THINKING_REFUSED, {})
			helpers.assert_eq(#native, 2, "the request goes again once")
			helpers.assert_eq(heard, {})
			native[2].done(200, completion("Hello"), {})
			helpers.assert_eq(heard, { { text = "Hello" } })
		end)
	end)

	helpers.it("keeps the second try of a text request when its refusal comes again", function()
		with_native(OPENAI, function(world, native)
			local heard, on_text, on_fail = ear()
			world.remote.request_raw(nil, "Be brief.", "Hi", "", 0, 10, on_text, on_fail, {})
			native[1].done(400, THINKING_REFUSED, {})
			native[1].done(400, THINKING_REFUSED, {})
			helpers.assert_eq(#native, 2, "the request goes again once")
			native[2].done(200, completion("Hello"), {})
			native[2].done(200, completion("Hello"), {})
			helpers.assert_eq(heard, { { text = "Hello" } })
		end)
	end)

	helpers.it("sends one message for one created Backboard assistant", function()
		local entry = { id = "b", provider = "backboard", token = "bb", model = "openai/gpt-6" }
		with_native(entry, function(world, native)
			local heard, on_answer, on_fail = ear()
			world.remote.request_backboard("backboard", { model = "openai/gpt-6", text = "Hi" }, on_answer, on_fail)
			world.reads[1].done(true, "bb")
			native[1].done(200, '{"assistant_id":"one"}', {})
			native[1].done(200, '{"assistant_id":"one"}', {})
			helpers.assert_eq(#native, 2, "the assistant's creation, then one message")
			native[2].done(200, '{"content":"Hello"}', {})
			native[2].done(200, '{"content":"Hello"}', {})
			helpers.assert_eq(#heard, 1)
			helpers.assert_eq(heard[1].text.content, "Hello")
		end)
	end)
end)
