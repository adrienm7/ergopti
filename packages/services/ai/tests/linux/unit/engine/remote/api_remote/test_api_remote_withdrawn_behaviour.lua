--- tests/unit/ai/engine/remote/api_remote/test_api_remote_withdrawn_behaviour.lua

--- ==============================================================================
--- MODULE: Requests Withdrawn Inside One Of Their Steps
--- DESCRIPTION:
--- An authorization that ends while a line is logged, a body is encoded or an
--- answer is read stops the request there: nothing more is sent, said or logged.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local QUESTIONS = { q = { type = "boolean" } }
local JEV = { id = "t", provider = "typesafe", token = "k", model = "jev-1" }
local BACKBOARD = { id = "b", provider = "backboard", token = "bk", model = "typesafe/jev-1" }
local ANSWERS = { answers = { q = true } }

--- Runs one action whenever a debug line holding a text is written.
--- @param text string
--- @param action function
local function on_debug(text, action)
	local logger = package.loaded["core.logger.engine.shim"]
	local write = logger.debug
	logger.debug = function(tag, format, ...)
		write(tag, format, ...)
		if format:find(text, 1, true) then action() end
	end
end

--- An authorization allowed for a number of checks, then refused.
--- @return function admission, function allow allow(count)
local function counted()
	local left = math.huge
	return function() left = left - 1; return left >= 0 end, function(count) left = count end
end

helpers.describe("api_remote withdrawn: a decision", function()

	helpers.it("posts nothing once withdrawn while it is announced", function()
		World.run(function(remote, world)
			local allowed = true
			on_debug("decide()", function() allowed = false end)
			local on_done, done = World.sink()
			helpers.assert_eq(remote.decide(JEV, "s", QUESTIONS, on_done, function() return allowed end), false)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#done, 0)
		end)
	end)

	helpers.it("posts nothing when its body cannot be encoded, and says so", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			local original = Json.encode
			Json.encode = function() return nil end
			local ok, sent = pcall(remote.decide, JEV, "s", QUESTIONS, on_done)
			Json.encode = original
			helpers.assert_eq(ok, true)
			helpers.assert_eq(sent, false)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(done[1][2], "request could not be encoded")
		end)
	end)

	helpers.it("logs no failure that arrives after its withdrawal", function()
		World.run(function(remote, world)
			local admission, allow = counted()
			local on_done, done = World.sink()
			remote.decide(JEV, "s", QUESTIONS, on_done, admission)
			allow(0)
			local lines = #world.logs
			world.posts[1].callback({ ok = false, status = 500 })
			helpers.assert_eq(#world.logs, lines)
			helpers.assert_eq(#done, 0)
			helpers.assert_eq(remote.is_active(), false)
		end)
	end)

	helpers.it("logs no answer read once withdrawn while it is decoded", function()
		World.run(function(remote, world)
			local admission, allow = counted()
			local on_done, done = World.sink()
			remote.decide(BACKBOARD, "s", QUESTIONS, on_done, admission)
			World.answer(world.posts[1], { assistant_id = "a" })
			helpers.assert_eq(#world.posts, 2)
			allow(1)
			local lines = #world.logs
			World.answer(world.posts[2], { system_one = ANSWERS })
			helpers.assert_eq(#world.logs, lines)
			helpers.assert_eq(#done, 0)
		end)
	end)

end)

helpers.describe("api_remote withdrawn: the Backboard assistant", function()

	helpers.it("announces the creation of the assistant, unless withdrawn before it", function()
		for _, stays in ipairs({ true, false }) do
			World.run(function(remote, world)
				local allowed = true
				on_debug("decide()", function() allowed = stays end)
				remote.decide(BACKBOARD, "s", QUESTIONS, nil, function() return allowed end)
				helpers.assert_eq(#world.posts, stays and 1 or 0)
				helpers.assert_eq(World.logged(world, "info", "Creating the Backboard assistant"), stays)
			end)
		end
	end)

	helpers.it("logs nothing of a creation withdrawn while its answer is read", function()
		World.run(function(remote, world)
			local admission, allow = counted()
			local on_done, done = World.sink()
			remote.decide(BACKBOARD, "s", QUESTIONS, on_done, admission)
			-- The reply's arrival and its decoding each ask once
			allow(2)
			local lines = #world.logs
			World.answer(world.posts[1], { unexpected = true })
			helpers.assert_eq(#world.logs, lines)
			helpers.assert_eq(#done, 0)
		end)
	end)

	helpers.it("never lends one account's assistant to another address and key", function()
		World.run(function(remote, world)
			local function entry(path, key)
				return { id = path, provider = "backboard", token = key, model = "typesafe/jev-1",
					base_url = "https://host.example/" .. path }
			end
			remote.decide(entry("a", "bkey"), "s", QUESTIONS)
			World.answer(world.posts[1], { assistant_id = "first" })
			remote.decide(entry("ab", "key"), "s", QUESTIONS)
			helpers.assert_eq(#world.posts, 3)
			helpers.assert_nil(world.posts[3].body:find("first", 1, true), "a creation, not a message")
			helpers.assert_nil(world.posts[3].url:find("first", 1, true))
		end)
	end)

end)
