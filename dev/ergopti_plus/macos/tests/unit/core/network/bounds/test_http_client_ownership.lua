--- tests/unit/core/network/bounds/test_http_client_ownership.lua

--- ==============================================================================
--- MODULE: HttpClient Request and Timer Ownership
--- DESCRIPTION:
--- What one HttpClient instance still owns after each cancel, timeout and
--- replacement, and the exact receipt its callers get. A backend pauses on that
--- receipt: a false "settled" stops a model server with a request still running,
--- a lost debt blocks every later request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.network.http_client_scripted_fixture")

local run, answer, collector, levels = Fixture.run, Fixture.answer, Fixture.collector, Fixture.levels
local URL = "http://api.test/v1"

local function refused(reason) return { { ok = false, status = 0, body = "", error = reason }, n = 1 } end

--- What an instance reports of itself.
local function state(client) return { active = client.isActive(), settled = client.isSettled() } end

--- A native task whose cancel() answers as told.
local function task_of(outcome, calls)
	return { cancel = function(self)
		calls[#calls + 1] = self
		if outcome == "raises" then error("task is gone", 0) end
		return outcome
	end }
end

helpers.describe("HttpClient ownership: cancel()", function()
	helpers.it("settles at once with nothing in flight", function()
		run(function(HttpClient, world)
			local client = HttpClient.new()
			helpers.assert_eq(state(client), { active = false, settled = true })
			helpers.assert_eq(table.pack(client.cancel()), { true, nil, n = 2 })
			helpers.assert_eq({ world.cancelled, world.logs }, { {}, {} })
		end)
	end)

	helpers.it("reports a request without a task as pending until it answers", function()
		run(function(HttpClient, world)
			local client, callback, results = HttpClient.new(), collector()
			client.get(URL, {}, callback)
			helpers.assert_eq(state(client), { active = true, settled = false })
			helpers.assert_eq(table.pack(client.cancel()), { false, "pending", n = 2 })
			helpers.assert_eq(state(client), { active = false, settled = false })
			helpers.assert_eq(world.cancelled, { world.timers[1].handle })
			answer(world, 1, 200, "late", {})
			helpers.assert_eq({ results, state(client) }, { {}, { active = false, settled = true } })
			helpers.assert_eq(table.pack(client.cancel()), { true, nil, n = 2 })
		end)
	end)

	for _, url in ipairs({ URL, "https://api.test/v1" }) do
		helpers.it("releases a task that acknowledges on " .. url, function()
			run(function(HttpClient, world)
				local stopped = {}
				local task = task_of(true, stopped)
				world.native = function() return task end
				local client, callback, results = HttpClient.new(), collector()
				client.get(url, {}, callback)
				helpers.assert_eq(table.pack(client.cancel()), { true, nil, n = 2 })
				helpers.assert_eq({ #stopped, stopped[1] == task, state(client).settled }, { 1, true, true })
				answer(world, 1, 200, "late", {})
				helpers.assert_eq({ #results, #world.logs }, { 0, 0 })
			end)
		end)
	end
end)

helpers.describe("HttpClient ownership: a task that will not stop", function()
	for _, outcome in ipairs({ false, "raises", "yes" }) do
		helpers.it("keeps a task whose cancel answers " .. tostring(outcome), function()
			run(function(HttpClient, world)
				local stopped = {}
				world.native = function(index) if index == 1 then return task_of(outcome, stopped) end end
				local client, callback, results = HttpClient.new(), collector()
				client.get(URL, {}, callback)
				helpers.assert_eq(table.pack(client.cancel()), { false, nil, n = 2 })
				helpers.assert_eq(levels(world), { "error" })
				-- The debt refuses a successor with its own reason, and sends nothing
				helpers.assert_eq(client.get(URL, {}, callback), false)
				helpers.assert_eq(results, { refused("timeout cleanup pending") })
				helpers.assert_eq({ #world.calls, #stopped, #world.timers }, { 1, 2, 1 })
				answer(world, 1, 200, "late", {})
				helpers.assert_eq({ #results, state(client).settled }, { 1, true })
				helpers.assert_eq(client.get(URL, {}, callback), true)
				helpers.assert_eq(#world.calls, 2)
			end)
		end)
	end

	helpers.it("keeps a handle that cannot be cancelled", function()
		run(function(HttpClient, world)
			world.native = function() return {} end
			local client = HttpClient.new()
			client.get(URL, {}, function() end)
			helpers.assert_eq(table.pack(client.cancel()), { false, nil, n = 2 })
			helpers.assert_eq(levels(world), { "error" })
		end)
	end)

	helpers.it("names the refused task, not the pending one, when both remain", function()
		run(function(HttpClient, world)
			world.native = function(index) if index == 2 then return task_of(false, {}) end end
			local client = HttpClient.new()
			client.get(URL, {}, function() end)
			client.get(URL, {}, function() end)
			helpers.assert_eq(#world.calls, 2, "a request without a task never blocks its successor")
			helpers.assert_eq(table.pack(client.cancel()), { false, nil, n = 2 })
			answer(world, 2, 200, "", {})
			helpers.assert_eq(table.pack(client.cancel()), { false, "pending", n = 2 })
		end)
	end)
end)

helpers.describe("HttpClient ownership: a timer that will not stop", function()
	for _, outcome in ipairs({ false, "raises", "yes" }) do
		helpers.it("is retried until released after answering " .. tostring(outcome), function()
			run(function(HttpClient, world)
				world.native = function() return task_of(true, {}) end
				world.cancel = function()
					if outcome == "raises" then error("timer is gone", 0) end
					return outcome
				end
				local client, callback, results = HttpClient.new(), collector()
				client.get(URL, {}, callback)
				local handle = world.timers[1].handle
				helpers.assert_eq(table.pack(client.cancel()), { false, nil, n = 2 })
				helpers.assert_eq(world.cancelled, { handle, handle })
				helpers.assert_eq({ #world.settled, world.settled[1].handle }, { 1, handle })
				helpers.assert_eq(levels(world), { "error", "error" })
				helpers.assert_eq(client.get(URL, {}, callback), false)
				helpers.assert_eq(results, { refused("timeout cleanup pending") })
				helpers.assert_eq({ #world.calls, #world.settled }, { 1, 1 }, "one handle is observed once")
				world.cancel = nil
				helpers.assert_eq(client.get(URL, {}, callback), true)
				helpers.assert_eq({ #world.calls, #world.timers }, { 2, 2 })
				helpers.assert_eq(table.pack(client.cancel()), { true, nil, n = 2 })
			end)
		end)
	end

	helpers.it("settles its owner when the timer settles by itself", function()
		run(function(HttpClient, world)
			world.cancel = function() return false end
			local client, observer, seen = HttpClient.new(), collector()
			client.get(URL, {}, function() end)
			answer(world, 1, 200, "", {})
			helpers.assert_eq(state(client), { active = false, settled = false })
			helpers.assert_eq(client.onSettled(observer), true)
			helpers.assert_eq(seen, {})
			world.settled[1].notify()
			helpers.assert_eq({ seen, state(client).settled }, { { { { settled = true }, n = 1 } }, true })
			-- The same handle may be retained, and so observed, again
			helpers.assert_eq(client.get(URL, {}, function() end), true)
			answer(world, 2, 200, "", {})
			helpers.assert_eq(#world.settled, 2)
		end)
	end)
end)

helpers.describe("HttpClient ownership: a timer observed until it settles", function()
	helpers.it("asks again to observe a handle whose observer was refused", function()
		run(function(HttpClient, world)
			local handle = { timer = {} }
			world.after = function() return handle, false end
			world.cancel = function() return false end
			world.register = function() return false end
			local client = HttpClient.new()
			client.get(URL, {}, function() end)
			helpers.assert_eq(#world.settled, 1)
			world.cancel = nil
			client.cancel()
			handle.timer = {}
			client.get(URL, {}, function() end)
			helpers.assert_eq(#world.settled, 2)
		end)
	end)

	helpers.it("does not observe twice a handle it already observes", function()
		run(function(HttpClient, world)
			local handle = { timer = {} }
			world.after = function() return handle, false end
			world.cancel = function() return false end
			local client = HttpClient.new()
			client.get(URL, {}, function() end)
			world.cancel = nil
			client.cancel()
			handle.timer = {}
			client.get(URL, {}, function() end)
			helpers.assert_eq(#world.settled, 1)
		end)
	end)

	helpers.it("retains only what still has a native timer", function()
		run(function(HttpClient, world)
			world.cancel = function(handle) handle.timer = nil; return false end
			local client = HttpClient.new()
			client.get(URL, {}, function() end)
			answer(world, 1, 200, "", {})
			helpers.assert_eq({ #world.settled, state(client).settled }, { 0, true })
		end)
	end)
end)

helpers.describe("HttpClient ownership: the timeout", function()
	for _, url in ipairs({ URL, "https://api.test/v1" }) do
		helpers.it("answers once and stops the task on " .. url, function()
			run(function(HttpClient, world)
				local stopped = {}
				world.native = function() return task_of(true, stopped) end
				local client, callback, results = HttpClient.new({ timeout_ms = 1500 }), collector()
				client.get(url, {}, callback)
				world.timers[1].fire()
				helpers.assert_eq(results, { refused("timeout") })
				helpers.assert_eq({ #stopped, state(client) }, { 1, { active = false, settled = true } })
				helpers.assert_eq(levels(world), { "warn" })
				helpers.assert_contains(world.logs[1].text, "1500ms")
				world.timers[1].fire()
				answer(world, 1, 200, "late", {})
				helpers.assert_eq({ #results, #world.cancelled }, { 1, 0 })
			end)
		end)
	end

	helpers.it("keeps the native timer it could not release", function()
		run(function(HttpClient, world)
			local client = HttpClient.new()
			client.get(URL, {}, function() end)
			answer(world, 1, 200, "", {})
			client.get(URL, {}, function() end)
			world.timers[2].fire(true)
			answer(world, 2, 200, "", {})
			helpers.assert_eq({ #world.settled, state(client).settled }, { 1, false })
			world.settled[1].notify()
			helpers.assert_eq(state(client).settled, true)
		end)
	end)

	helpers.it("ignores a delivery after the answer, a cancel or a replacement", function()
		run(function(HttpClient, world)
			local client, callback, results = HttpClient.new(), collector()
			client.get(URL, {}, callback)
			answer(world, 1, 200, "", {})
			world.timers[1].fire()
			client.get(URL, {}, callback)
			client.cancel()
			world.timers[2].fire()
			client.get(URL, {}, callback)
			world.timers[1].fire()
			world.timers[2].fire()
			helpers.assert_eq({ #results, state(client).active }, { 1, true })
			world.timers[3].fire()
			helpers.assert_eq(results[2], refused("timeout"))
		end)
	end)

	for _, case in ipairs({
		{ "raises", function() error("no timer", 0) end, 0 },
		{ "answers no handle", function() return nil, true end, 0 },
		{ "is not armed", function(handle) return handle, false end, 1 },
		{ "has no native timer", function() return {}, true end, 0 },
	}) do
		helpers.it("refuses the request when the timer " .. case[1], function()
			run(function(HttpClient, world)
				world.after = case[2]
				local client, callback, results = HttpClient.new(), collector()
				helpers.assert_eq(client.get(URL, {}, callback), false)
				helpers.assert_eq(results, { refused("timeout unavailable") })
				helpers.assert_eq({ #world.calls, client.isActive(), #world.settled }, { 0, false, case[3] })
				helpers.assert_eq(levels(world), { "error" })
				helpers.assert_eq(client.isSettled(), case[3] == 0)
				world.after = nil
				helpers.assert_eq(client.get(URL, {}, callback), true)
				helpers.assert_eq(#world.cancelled, case[3], "the unarmed timer is released first")
			end)
		end)
	end
end)

helpers.describe("HttpClient ownership: replacement", function()
	helpers.it("cancels the request in flight and answers only the last", function()
		run(function(HttpClient, world)
			local client, first, first_results = HttpClient.new(), collector()
			local second, second_results = collector()
			client.get(URL, {}, first)
			client.post(URL, {}, "b", second)
			helpers.assert_eq(world.cancelled, { world.timers[1].handle })
			answer(world, 1, 200, "stale", {})
			helpers.assert_eq({ #first_results, #second_results, client.isActive() }, { 0, 0, true })
			helpers.assert_eq(levels(world), { "debug" })
			answer(world, 2, 201, "fresh", {})
			helpers.assert_eq({ #first_results, second_results[1][1].body }, { 0, "fresh" })
		end)
	end)

	helpers.it("cancels a task handed over after its request was replaced", function()
		run(function(HttpClient, world)
			local stopped, client = {}, HttpClient.new()
			world.native = function(index)
				if index > 1 then return nil end
				client.get(URL, {}, function() end)
				return task_of(true, stopped)
			end
			client.get(URL, {}, function() end)
			helpers.assert_eq({ #world.calls, #stopped, client.isActive() }, { 2, 1, true })
			answer(world, 2, 200, "", {})
			helpers.assert_eq(client.isSettled(), true)
		end)
	end)

	helpers.it("keeps two instances apart", function()
		run(function(HttpClient, world)
			local one, two = HttpClient.new(), HttpClient.new()
			one.get(URL, {}, function() end)
			helpers.assert_eq({ two.isActive(), two.isSettled(), HttpClient.isActive() }, { false, true, false })
			two.get(URL, {}, function() end)
			helpers.assert_eq({ one.isActive(), #world.cancelled }, { true, 0 })
		end)
	end)
end)

helpers.describe("HttpClient ownership: settlement observers", function()
	helpers.it("run at once when settled, else once each, in order, after the answer", function()
		run(function(HttpClient, world)
			local client, observer, seen = HttpClient.new(), collector()
			helpers.assert_eq({ client.onSettled(nil), client.onSettled("x") }, { false, false })
			helpers.assert_eq(client.onSettled(observer), true)
			helpers.assert_eq(seen, { { { settled = true }, n = 1 } })
			local order = {}
			client.get(URL, {}, function() order[#order + 1] = "answer" end)
			for _, name in ipairs({ "first", "second" }) do
				helpers.assert_eq(client.onSettled(function() order[#order + 1] = name end), true)
			end
			helpers.assert_eq(order, {})
			answer(world, 1, 200, "", {})
			helpers.assert_eq(order, { "answer", "first", "second" })
			client.get(URL, {}, function() end)
			answer(world, 2, 200, "", {})
			helpers.assert_eq(#order, 3)
		end)
	end)

	for _, url in ipairs({ URL, "https://api.test/v1" }) do
		for _, ending in ipairs({ "timeout", "cancel", "late answer", "stale answer", "failed dispatch" }) do
			helpers.it("run after a " .. ending .. " on " .. url, function()
				run(function(HttpClient, world)
					local client, observer, seen = HttpClient.new(), collector()
					if ending == "timeout" or ending == "cancel" then
						world.native = function() return task_of(true, {}) end
					elseif ending == "failed dispatch" then
						world.native = function()
							client.onSettled(observer)
							return false
						end
					end
					client.get(url, {}, function() end)
					if ending ~= "failed dispatch" then client.onSettled(observer) end
					if ending == "timeout" then world.timers[1].fire()
					elseif ending == "cancel" then client.cancel()
					elseif ending == "late answer" then
						world.timers[1].fire()
						helpers.assert_eq(#seen, 0)
						answer(world, 1, 200, "", {})
					elseif ending == "stale answer" then
						client.get(url, {}, function() end)
						answer(world, 2, 200, "", {})
						helpers.assert_eq(#seen, 0)
						answer(world, 1, 200, "", {})
					end
					helpers.assert_eq(seen, { { { settled = true }, n = 1 } })
				end)
			end)
		end
	end

	helpers.it("see a settled owner only once cancel() has returned its receipt", function()
		run(function(HttpClient, world)
			local client, inside = HttpClient.new(), {}
			world.native = function() return { cancel = function()
				-- Reentrant: cancel() still owns the lifecycle here
				inside.settled = client.isSettled()
				return true
			end } end
			world.cancel = function()
				client.onSettled(function() inside.observed = client.isSettled() end)
				inside.early = inside.observed
				return true
			end
			client.get(URL, {}, function() end)
			helpers.assert_eq(table.pack(client.cancel()), { true, nil, n = 2 })
			helpers.assert_eq(inside, { settled = false, observed = true })
		end)
	end)
end)

return true
