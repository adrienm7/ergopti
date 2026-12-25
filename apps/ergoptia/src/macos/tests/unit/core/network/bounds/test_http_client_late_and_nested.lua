--- tests/unit/core/network/bounds/test_http_client_late_and_nested.lua

--- ==============================================================================
--- MODULE: HttpClient Late and Nested Calls
--- DESCRIPTION:
--- What one HttpClient instance does when a native call, a timer or an observer
--- calls back into it, or arrives after its request ended: nothing twice, nothing
--- for the wrong request, and a report that names the operation that failed.
---
--- WHY:
--- The native bridge gives no order between a cancel, an answer and a timeout. A
--- backend waits for its settlement: one missed notice leaves the AI paused, one
--- early notice stops a model server that still answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.network.http_client_scripted_fixture")

local run, answer, collector, levels = Fixture.run, Fixture.answer, Fixture.collector, Fixture.levels
local URL = "http://api.test/v1"
local BOTH = { URL, "https://api.test/v1" }

--- An observer that keeps what the client said of itself when it ran.
local function watch(client)
	local seen = {}
	helpers.assert_eq(client.onSettled(function() seen[#seen + 1] = client.isSettled() end), true)
	return seen
end

--- A native task that counts its cancels, and may do something first.
local function task(action)
	local native = { cancels = 0 }
	function native:cancel()
		self.cancels = self.cancels + 1
		if action and self.cancels == 1 then action() end
		return true
	end
	return native
end

helpers.describe("HttpClient: a native call that ends its request before it returns", function()
	for _, url in ipairs(BOTH) do
		helpers.it("releases the task it then returns and tells its observers, on " .. url, function()
			run(function(HttpClient, world)
				local client, late, seen = HttpClient.new(), task(), nil
				world.native = function() seen = watch(client); client.cancel(); return late end
				client.get(url, {}, function() end)
				helpers.assert_eq({ late.cancels, seen, client.isSettled() }, { 1, { true }, true })
				helpers.assert_eq(world.logs, {})
			end)
		end)

		helpers.it("reports nothing for the task it does not return, on " .. url, function()
			run(function(HttpClient, world)
				local client = HttpClient.new()
				world.native = function() client.cancel() end
				client.get(url, {}, function() end)
				helpers.assert_eq({ levels(world), client.isSettled() }, { {}, false })
			end)
		end)

		helpers.it("leaves alone the task of an answered request, on " .. url, function()
			run(function(HttpClient, world)
				local client, done = HttpClient.new(), task()
				world.native = function() answer(world, 1, 200, "ok", {}); return done end
				client.get(url, {}, function() end)
				client.cancel()
				helpers.assert_eq(done.cancels, 0)
			end)
		end)

		helpers.it("tells its observers when it raises after a cancel, on " .. url, function()
			run(function(HttpClient, world)
				local client, callback, results = HttpClient.new(), collector()
				local seen
				world.native = function() seen = watch(client); client.cancel(); error("bridge", 0) end
				helpers.assert_eq(client.get(url, {}, callback), false)
				helpers.assert_eq({ seen, results, client.isSettled() }, { { true }, {}, true })
			end)
		end)
	end

	helpers.it("reports an exception that follows the answer once, by the operation that raised", function()
		run(function(HttpClient, world)
			local callback, results = collector()
			world.native = function() answer(world, #world.calls, 200, "ok", {}); error("bridge", 0) end
			HttpClient.new().get(URL, {}, callback)
			helpers.assert_eq({ #results, levels(world) }, { 1, { "error" } })
			helpers.assert_contains(world.logs[1].text, "after terminal completion")
			HttpClient.new().get("https://api.test/v1", {}, callback)
			-- The hop policy answered: the exception behind the answer changes nothing.
			helpers.assert_eq({ #results, #world.logs }, { 2, 1 })
		end)
	end)
end)

helpers.describe("HttpClient: a timeout that meets another call", function()
	helpers.it("tells the observers when the task's cancel cancelled the client", function()
		run(function(HttpClient, world)
			local client, callback, results = HttpClient.new(), collector()
			world.native = function() return task(function() client.cancel() end) end
			client.get(URL, {}, callback)
			local seen = watch(client)
			world.timers[1].fire()
			helpers.assert_eq({ seen, results }, { { true }, {} })
		end)
	end)

	helpers.it("answers nothing after an answer, nor for the next request", function()
		run(function(HttpClient, world)
			world.cancel = function(handle) handle.timer = nil; return true end
			local client, callback, results = HttpClient.new(), collector()
			client.get(URL, {}, callback)
			answer(world, 1, 200, "ok", {})
			world.timers[1].fire()
			client.get(URL, {}, callback)
			world.timers[1].fire()
			helpers.assert_eq({ #results, client.isActive(), levels(world) }, { 1, true, {} })
		end)
	end)

	helpers.it("names what could not release the timer, and what could not arm it", function()
		run(function(HttpClient, world)
			local client = HttpClient.new()
			world.cancel = function() return false end
			client.get(URL, {}, function() end)
			answer(world, 1, 200, "", {})
			helpers.assert_contains(world.logs[1].text, "Current request could not release")
			client.cancel()
			helpers.assert_contains(world.logs[2].text, "Timeout cleanup retry could not release")
			client.get(URL, {}, function() end)
			helpers.assert_contains(world.logs[#world.logs].text, "refused while native cancellation remains pending")
		end)
		run(function(HttpClient, world)
			local client = HttpClient.new()
			world.after = function() return nil, false end
			client.get(URL, {}, function() end)
			world.after = function() error("no scheduler", 0) end
			client.get(URL, {}, function() end)
			helpers.assert_contains(world.logs[1].text, "timer unavailable")
			helpers.assert_contains(world.logs[2].text, "no scheduler")
		end)
	end)

	helpers.it("gives back a timer armed for a request that a nested one replaced", function()
		run(function(HttpClient, world)
			local client, nested = HttpClient.new(), nil
			world.after = function(handle)
				if nested == nil then nested = false; nested = client.get(URL, {}, function() end) end
				return handle, true
			end
			world.cancel = function(handle) return handle ~= world.timers[1].handle end
			helpers.assert_eq({ client.get(URL, {}, function() end), nested }, { false, true })
			helpers.assert_true(rawequal(world.cancelled[1], world.timers[1].handle))
			helpers.assert_contains(world.logs[1].text, "Superseded request admission could not release")
			helpers.assert_eq(#world.calls, 1)
		end)
	end)
end)

helpers.describe("HttpClient: an observer that acts at once", function()
	helpers.it("starts the request it wants in place of the one being admitted", function()
		run(function(HttpClient, world)
			world.native = function() return task() end
			local client, outer, inner = HttpClient.new(), {}, {}
			client.get(URL, {}, function() end)
			client.onSettled(function() client.get(URL .. "/inner", {}, function(result) inner[#inner + 1] = result end) end)
			helpers.assert_eq(client.get(URL .. "/outer", {}, function(result) outer[#outer + 1] = result end), false)
			helpers.assert_eq({ #world.calls, world.calls[2].args[1] }, { 2, URL .. "/inner" })
			answer(world, 2, 200, "", {})
			helpers.assert_eq({ #outer, #inner }, { 0, 1 })
		end)
	end)

	helpers.it("runs after the cancel that settled the last timer, not inside it", function()
		run(function(HttpClient, world)
			local client = HttpClient.new()
			world.cancel = function() return false end
			client.get(URL, {}, function() end)
			answer(world, 1, 200, "", {})
			local seen = watch(client)
			world.cancel = function() world.settled[1].notify(); return true end
			helpers.assert_eq(client.cancel(), true)
			helpers.assert_eq(seen, { true })
		end)
	end)

	helpers.it("is asked for again when a settled timer handle is owed once more", function()
		run(function(HttpClient, world)
			local handle = { timer = {} }
			world.after = function() return handle, false end
			local client = HttpClient.new()
			client.get(URL, {}, function() end)
			world.settled[1].notify()
			handle.timer = {}
			client.get(URL, {}, function() end)
			helpers.assert_eq(#world.settled, 2)
		end)
	end)
end)

helpers.describe("HttpClient: addresses", function()
	for _, case in ipairs({
		{ "http://a1:80/x", "http://a:180/next" }, { "http://sx:443/x", "https://x:443/next" },
	}) do
		helpers.it("takes " .. case[1] .. " and " .. case[2] .. " for two origins", function()
			run(function(HttpClient, world)
				HttpClient.new().get(case[1], { Authorization = "k" }, function() end)
				answer(world, 1, 307, "", { Location = case[2] })
				helpers.assert_eq(world.calls[2].args[1], case[2])
				helpers.assert_eq(world.calls[2].args[4], {})
			end)
		end)
	end

	helpers.it("admits a padded port and refuses an address that starts with a user mark", function()
		run(function(HttpClient, world)
			local client = HttpClient.new()
			helpers.assert_eq(client.get("http://api.test:0000080/x", {}, function() end), true)
			helpers.assert_eq(client.get("http://@api.test/x", {}, function() end), false)
			helpers.assert_eq(client.get("http://api.test:99999999999999999999999/x", {}, function() end), false)
			helpers.assert_eq(#world.calls, 1)
		end)
	end)

	helpers.it("answers a status of 0 as it is", function()
		run(function(HttpClient, world)
			local callback, results = collector()
			HttpClient.new().get(URL, {}, callback)
			answer(world, 1, 0, "cut", {})
			helpers.assert_eq({ results[1][1].status, results[1][1].error }, { 0, "HTTP 0" })
		end)
	end)

	helpers.it("encodes a query without the native encoder, and says why", function()
		run(function(HttpClient, world)
			local native = hs.http
			for index, http in ipairs({ false, {} }) do
				hs.http = http or nil
				helpers.assert_eq(HttpClient.encodeForQuery("a&b"), "a%26b")
				helpers.assert_contains(world.logs[index].text, "is unavailable")
			end
			hs.http = native
			hs.http.encodeForQuery = function() return 5 end
			HttpClient.encodeForQuery("a&b")
			helpers.assert_contains(world.logs[3].text, "unexpected number result")
			hs.http.encodeForQuery = function() error("secret a&b") end
			HttpClient.encodeForQuery("a&b")
			helpers.assert_contains(world.logs[4].text, "native exception")
		end)
	end)
end)

return true
