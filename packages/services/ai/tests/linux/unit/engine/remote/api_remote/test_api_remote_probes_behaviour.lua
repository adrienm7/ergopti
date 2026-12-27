--- tests/unit/ai/engine/remote/api_remote/test_api_remote_probes_behaviour.lua

--- ==============================================================================
--- MODULE: Key Tests Beside Other Requests, And Capability Reports
--- DESCRIPTION:
--- A key test whose authorization starts another request goes on only when that
--- request belongs to another owner; the background listing says how it ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local MESSAGES = { { role = "user", content = "u" } }
local OPENAI = { id = "o", provider = "openai", model = "gpt-4o-mini", token = "k" }
local JEV = { id = "t", provider = "typesafe", token = "k", model = "jev-1" }
local LISTED = { id = "r", provider = "openrouter", token = "FAKEkey-0123456789", model = "m" }

--- An authorization that runs one action at its nth check.
--- @param nth integer
--- @param action function
--- @return function admission
local function acting_at(nth, action)
	local checks = 0
	return function()
		checks = checks + 1
		if checks == nth then action() end
		return true
	end
end

--- The owners of the requests posted, in order.
--- @param world table
--- @return string
local function owners(world)
	local names = {}
	for index, post in ipairs(world.posts) do names[index] = post.options.owner end
	return table.concat(names, " ")
end

helpers.describe("api_remote probes: a key test beside other requests", function()

	helpers.it("refuses a test of either kind whose first check started any request", function()
		for _, case in ipairs({ { JEV, OPENAI, "llm_remote" }, { OPENAI, JEV, "llm_remote_probe" } }) do
			World.run(function(remote, world)
				local sent = remote.test(case[1], function() end, acting_at(1, function()
					if case[2] == OPENAI then remote.chat(OPENAI, nil, MESSAGES) else remote.test(JEV, function() end) end
				end))
				helpers.assert_eq(sent, false)
				helpers.assert_eq(owners(world), case[3], "only the request it started")
			end)
		end
	end)

	helpers.it("goes on beside a request of the other owner started by its second check", function()
		for _, case in ipairs({ { JEV, OPENAI, "llm_remote llm_remote_probe" }, { OPENAI, JEV, "llm_remote_probe llm_remote" } }) do
			World.run(function(remote, world)
				local on_done, done = World.sink()
				local sent = remote.test(case[1], on_done, acting_at(2, function()
					if case[2] == OPENAI then remote.chat(OPENAI, nil, MESSAGES) else remote.test(JEV, function() end) end
				end))
				helpers.assert_eq(sent, true)
				helpers.assert_eq(owners(world), case[3])
				helpers.assert_eq(#done, 0)
			end)
		end
	end)

	helpers.it("gives way to a newer test of the same owner started by its second check", function()
		for _, entry in ipairs({ JEV, OPENAI }) do
			World.run(function(remote, world)
				local on_new, new = World.sink()
				local on_old, old = World.sink()
				local sent = remote.test(entry, on_old, acting_at(2, function() remote.test(entry, on_new) end))
				helpers.assert_eq(sent, false)
				helpers.assert_eq(#world.posts, 1)
				helpers.assert_eq(#world.cancels, 0, "the newer test is not canceled")
				world.posts[1].callback({ ok = false, status = 401 })
				helpers.assert_eq(#old, 0)
				helpers.assert_eq(#new, 1)
				helpers.assert_eq(new[1].n, 3, "no receipt without transport evidence")
			end)
		end
	end)

	helpers.it("passes a decision whose answers cannot be written back", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.test(JEV, on_done)
			local original = Json.encode
			Json.encode = function() return nil end
			local ok, err = pcall(world.posts[1].callback, { ok = true, status = 200, body = '{"answers":{"q":true}}' })
			Json.encode = original
			assert(ok, err)
			helpers.assert_eq(done[1][1], true)
			helpers.assert_eq(done[1][2], "")
		end)
	end)

end)

helpers.describe("api_remote probes: what may authorize a key test", function()

	helpers.it("neither calls nor obeys an authorization that is no function", function()
		local called = 0
		local callable = setmetatable({}, { __call = function() called = called + 1; return true end })
		World.run(function(remote, world)
			local on_done, done = World.sink()
			for _, entry in ipairs({ OPENAI, JEV }) do
				helpers.assert_eq(remote.test(entry, on_done, callable), false)
			end
			remote.test_request_spec = function() return nil end
			helpers.assert_eq(remote.test(OPENAI, on_done, callable), false)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#done, 0, "an invalid list is not told to a refused caller")
		end)
		helpers.assert_eq(called, 0)
	end)

	helpers.it("gives way to a newer decision test started while its provider is read", function()
		World.run(function(remote, world)
			local on_new, new = World.sink()
			local on_old, old = World.sink()
			local provider = remote.provider
			remote.provider = function(id)
				remote.provider = provider
				remote.test(JEV, on_new)
				return provider(id)
			end
			helpers.assert_eq(remote.test(JEV, on_old, function() return true end), false)
			helpers.assert_eq(#world.cancels, 0)
			World.answer(world.posts[1], { answers = { q = true } })
			helpers.assert_eq(#old, 0)
			helpers.assert_eq(#new, 1)
		end)
	end)

end)

--- Runs the capability listing of one provider up to its request.
--- @param body function body(remote, world)
local function with_listing(body)
	World.run(function(remote, world)
		helpers.assert_eq(remote.refresh_capabilities(LISTED), true)
		body(remote, world)
		helpers.assert_nil(table.concat(world.logs, "\n"):find("FAKEkey", 1, true))
	end)
end

helpers.describe("api_remote probes: the reports of a capability listing", function()

	helpers.it("says it was requested and how many models it describes", function()
		with_listing(function(_, world)
			world.deferred[1]()
			helpers.assert_true(World.logged(world, "info", "provider openrouter requested"))
			World.answer(world.gets[1], { data = { { id = "a", supported_parameters = { "reasoning" } },
				{ id = "b", supported_parameters = { "temperature" } } } })
			helpers.assert_true(World.logged(world, "info", "provider openrouter: 2 model(s) described"))
		end)
	end)

	helpers.it("says why the old listing is kept", function()
		for _, case in ipairs({ { { ok = false, status = 503 }, "status=503" }, { "broken", "status=nil" } }) do
			with_listing(function(_, world)
				world.deferred[1]()
				world.gets[1].callback(case[1])
				helpers.assert_true(World.logged(world, "warn", "openrouter unavailable (" .. case[2] .. "): kept the old one"))
			end)
		end
		with_listing(function(_, world)
			world.refuse = "get"
			world.deferred[1]()
			helpers.assert_true(World.logged(world, "warn", "openrouter could not be sent"))
		end)
	end)

end)
