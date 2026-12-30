--- tests/unit/core/network/bounds/test_http_client_superseded.lua

--- ==============================================================================
--- MODULE: HttpClient Superseded Requests
--- DESCRIPTION:
--- What a request says once another call took its place: nothing to its caller,
--- one notice to those who wait for the client to settle, and no error for a task
--- that had already answered.
---
--- WHY:
--- A caller answered for a request it had replaced shows the old result over the
--- new one, and an observer never told keeps a model server alive for nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.network.http_client_scripted_fixture")

local run, answer, collector, levels = Fixture.run, Fixture.answer, Fixture.collector, Fixture.levels
local URL = "http://api.test/v1"

helpers.describe("HttpClient: a request another call replaced", function()
	helpers.it("answers nothing when it was replaced while its timer was armed", function()
		run(function(HttpClient, world)
			local client, callback, results = HttpClient.new(), collector()
			local nested = false
			world.after = function(handle)
				if not nested then nested = true; client.get(URL, {}, function() end) end
				return handle, true
			end
			helpers.assert_eq(client.get(URL, {}, callback), false)
			helpers.assert_eq({ results, client.isActive() }, { {}, true })
		end)
	end)

	helpers.it("reports no error for a task that answers while it is cancelled", function()
		run(function(HttpClient, world)
			world.native = function()
				return { cancel = function() answer(world, 1, 200, "", {}); return false end }
			end
			local client = HttpClient.new()
			client.get(URL, {}, function() end)
			helpers.assert_eq(client.cancel(), true)
			helpers.assert_eq({ levels(world), client.isSettled() }, { { "debug" }, true })
		end)
	end)

	helpers.it("tells its observers when its timeout is what released the last task", function()
		run(function(HttpClient, world)
			local client, cancels, notices = HttpClient.new(), 0, 0
			world.native = function()
				return { cancel = function()
					cancels = cancels + 1
					if cancels > 1 then return false end
					client.cancel()
					return true
				end }
			end
			client.get(URL, {}, function() end)
			client.onSettled(function() notices = notices + 1 end)
			world.timers[1].fire()
			helpers.assert_eq({ cancels, notices, client.isSettled() }, { 2, 1, true })
		end)
	end)
end)

helpers.describe("HttpClient: a redirect to a fragment", function()
	helpers.it("is refused as a loop on an address without a query", function()
		run(function(HttpClient, world)
			local callback, results = collector()
			HttpClient.new().get(URL, { Authorization = "k" }, callback)
			answer(world, 1, 307, "", { Location = "#part" })
			helpers.assert_eq({ #world.calls, #results, results[1][1].ok }, { 1, 1, false })
		end)
	end)
end)

return true
