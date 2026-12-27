--- tests/unit/ai/engine/remote/api_remote/test_api_remote_moments_behaviour.lua

--- ==============================================================================
--- MODULE: Remote Provider Client Between Two Moments
--- DESCRIPTION:
--- Authorizations that end or start another request between two steps of one, the
--- wait for an access token, and the store of refused fields on a strange disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local MESSAGES = { { role = "user", content = "u" } }
local OPENAI = { id = "o", provider = "openai", model = "gpt-4o-mini", token = "k" }
local WATSONX = { id = "w", provider = "watsonx", token = "ibm-key", model = "m",
	base_url = "https://us-south.ml.cloud.ibm.com/ml/v1" }
local REPLY = { choices = { { message = { content = "Bonjour" } } } }
local REFUSAL = { status = 400, error_body = '{"message":"reasoning_effort is not supported"}' }
local MODEL = "gpt-oss-20b"

--- Runs body with some fields of a module replaced, the others kept.
--- @param name string
--- @param fields table
--- @param body function
local function with_fields(name, fields, body)
	local previous = require(name)
	package.loaded[name] = setmetatable(fields, { __index = previous })
	local ok, err = pcall(body)
	package.loaded[name] = previous
	if not ok then error(err, 0) end
end

--- Refuses the reasoning field of one request, which stores it.
--- @param remote table
local function refuse_field(remote)
	local body, added = remote.complete_body("openai", MODEL, {})
	remote.thinking_refusal("openai", MODEL, REFUSAL, added, body)
end

helpers.describe("api_remote moments: the caller's authorization", function()

	helpers.it("takes nothing but a function for an authorization", function()
		World.run(function(remote, world)
			local callable = setmetatable({}, { __call = function() return true end })
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, { authorized = callable }), false)
			helpers.assert_eq(#world.posts, 0)
		end)
	end)

	helpers.it("ends nothing when the authorization ends with the last text", function()
		World.run(function(remote, world)
			local allowed = true
			local on_done, done = World.sink()
			remote.chat(OPENAI, nil, MESSAGES, { authorized = function() return allowed end },
				function() allowed = false end, on_done)
			World.answer(world.posts[1], REPLY)
			helpers.assert_eq(#done, 0)
			helpers.assert_eq(remote.is_active(), false)
		end)
	end)

	helpers.it("keeps the request its last authorization check started", function()
		World.run(function(remote, world)
			local restart = false
			local on_old, old = World.sink()
			local on_new, new = World.sink()
			remote.chat(OPENAI, nil, MESSAGES, { authorized = function()
				if restart then
					restart = false
					remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_new)
				end
				return true
			end }, function() restart = true end, on_old)
			World.answer(world.posts[1], REPLY)
			helpers.assert_eq(#old, 0)
			helpers.assert_eq(remote.is_active(), true)
			World.answer(world.posts[2], REPLY)
			helpers.assert_eq(#new, 1)
			helpers.assert_eq(new[1][1], "Bonjour")
		end)
	end)

	helpers.it("asks no authorization for a finished request", function()
		World.run(function(remote, world)
			local asked = 0
			remote.decide({ id = "t", provider = "typesafe", token = "k" }, "s", { q = { type = "boolean" } }, function() end,
				function() asked = asked + 1; return true end)
			local authorized = world.posts[1].options.authorized
			helpers.assert_eq(authorized(), true)
			World.answer(world.posts[1], { answers = { q = true } })
			asked = 0
			helpers.assert_eq(authorized(), false)
			helpers.assert_eq(asked, 0)
		end)
	end)

end)

helpers.describe("api_remote moments: the access token", function()

	helpers.it("starts no exchange and logs nothing for an empty key", function()
		World.run(function(remote, world)
			helpers.assert_eq(remote.prewarm_access({ id = "w", provider = "watsonx", token = "" }), false)
			helpers.assert_eq(#world.logs, 0)
		end)
	end)

	helpers.it("names the entry that waits, and says a refusal without a reason", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.chat(WATSONX, nil, MESSAGES, nil, nil, on_done)
			helpers.assert_true(World.logged(world, "debug", "API entry 'w' waits for its access token"))
			remote.cancel()
			remote.prepare_access = function(_, on_ready) on_ready(false, nil) end
			remote.chat(WATSONX, nil, MESSAGES, nil, nil, on_done)
			helpers.assert_eq(done[1][2], "the access token could not be fetched")
		end)
	end)

	helpers.it("signs the next slice of an assertion at the next turn of the loop", function()
		local corpus = assert(io.open(helpers.driver_root() .. "/../_shared/tests/corpus/crypto/rs256_vectors.json", "r"))
		local spec = Json.decode(corpus:read("*a")).keys.rsa2048_pkcs8
		corpus:close()
		local key = Json.encode({ type = "service_account", client_email = "sa@example.com",
			private_key = "-----BEGIN PRIVATE KEY-----\n" .. spec.body .. "\n-----END PRIVATE KEY-----\n" })
		local delays = {}
		with_fields("core.events.timer_scheduler", { after = function(delay)
			delays[#delays + 1] = delay
			return { armed = false }
		end }, function()
			World.run(function(remote)
				local on_ready, ready = World.sink()
				remote.prepare_access({ id = "v", provider = "vertex", token = key }, on_ready)
				helpers.assert_eq(delays[1], 0, "no wait: the first prediction is behind this signature")
				helpers.assert_eq(ready[1][2], "the assertion signature could not be resumed")
			end)
		end)
	end)

	helpers.it("sends an Agent key exactly as it is typed", function()
		World.run(function(remote)
			for _, key in ipairs({ "pplx-1", "mutated" }) do
				local endpoint = remote.endpoint({ provider = "perplexity", token = key }, "m")
				helpers.assert_eq(endpoint.headers.Authorization, "Bearer " .. key)
			end
		end)
	end)

end)

helpers.describe("api_remote moments: the store of refused fields", function()

	helpers.it("closes the file it read and reports no fault in a good one", function()
		local real = require("core.fs.engine.regular_file_reader")
		World.run(function(remote, world)
			local closed = 0
			with_fields("core.fs.engine.regular_file_reader", { open_source = function(path)
				if path ~= world.refused_file then return real.open_source(path) end
				return { read = function() return "{}" end, close = function() closed = closed + 1; return true end }
			end }, function() remote.complete_body("openai", MODEL, {}) end)
			helpers.assert_eq(closed, 1)
			helpers.assert_eq(World.logged(world, "error", "refused thinking fields"), false)
		end)
	end)

	helpers.it("remembers nothing, not even of this second, without the model families", function()
		local real, now = require("core.text.engine.toml_codec.writer"), os.time()
		local clock = os.time
		with_fields("core.text.engine.toml_codec.writer", { read_classified = function(path)
			if path:find("thinking_off.json", 1, true) then return nil, "missing" end
			return real.read_classified(path)
		end }, function()
			World.run(function(remote, world)
				local file = assert(io.open(world.refused_file, "w"))
				file:write(Json.encode({ ["openai|" .. MODEL] = { reasoning_effort = now } }))
				file:close()
				os.time = function() return now end
				local ok, err = pcall(remote.complete_body, "openai", MODEL, {})
				os.time = clock
				assert(ok, err)
				helpers.assert_true(World.logged(world, "warn", "1 malformed refused thinking field"))
			end)
		end)
	end)

	helpers.it("reports a folder it cannot create, quietly in the terminal", function()
		local commands = {}
		with_fields("core.process.adapters.shell_runner", { run = function(command)
			commands[#commands + 1] = command
			return false
		end }, function()
			World.run(function(remote, world)
				remote._reset_for_test("/dev/null/refused/store.json")
				refuse_field(remote)
				helpers.assert_true(World.logged(world, "error", "could not be saved"))
			end)
		end)
		local pipe = assert(io.popen("{ " .. commands[1] .. "; } 2>&1", "r"))
		local printed = pipe:read("*a")
		pipe:close()
		helpers.assert_eq(printed, "", "the refusal of mkdir is for the log alone")
	end)

end)

helpers.describe("api_remote moments: a request that cannot be built", function()

	helpers.it("says a body cannot be encoded, and names a model that takes no temperature", function()
		World.run(function(remote, world)
			local original = Json.encode
			Json.encode = function() return nil end
			local ok, request, reason = pcall(remote.build_request, OPENAI, MESSAGES)
			Json.encode = original
			helpers.assert_eq(ok, true)
			helpers.assert_nil(request)
			helpers.assert_eq(reason, "request could not be encoded")
			remote.build_request({ provider = "anthropic", token = "k", model = "claude-opus-4-8" }, MESSAGES)
			helpers.assert_true(World.logged(world, "debug", "claude-opus-4-8 accepts only the default sampling"))
		end)
	end)

end)
