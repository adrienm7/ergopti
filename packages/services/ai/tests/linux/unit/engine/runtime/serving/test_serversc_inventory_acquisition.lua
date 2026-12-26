--- tests/unit/ai/engine/runtime/serving/test_serversc_inventory_acquisition.lua

--- ==============================================================================
--- MODULE: Model Inventory Acquisition
--- DESCRIPTION:
--- What the inventory of installed models asks its server, publishes, and asks
--- again, when every native operation behaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.inventory_ports_world")

local eq = helpers.assert_eq

local function case(name, body, change)
	helpers.it(name, function() World.run(body, change) end)
end
--- What a projection knows, its identity left out.
local function status(world)
	local models, known, identity = world.inventory.peek_status()
	return { models = models, known = known, identified = identity ~= nil }
end
local UNKNOWN = { models = {}, known = false, identified = false }

helpers.describe("model inventory: one acquisition", function()
	case("asks the server after a turn of the loop, once the timer is closed", function(world)
		eq(world.inventory.pending(), false)
		eq(world.inventory.get(), {})
		eq(world.inventory.pending(), true)
		eq(#world.deferred, 1)
		eq(world.deferred[1].call, { instant = 1234 })
		eq(world.asked, { receipt = { number = 1 }, origin = World.ORIGIN })
		eq(#world.http, 0)
		world.deferred[1]:finish()
		eq(#world.http, 1)
		local call = world.http[1].call
		eq(call.url, World.ORIGIN .. "/api/tags")
		eq(call.headers, {})
		eq(call.options.authorized(), true)
		call.options.authorized = nil
		eq(call.options, { owner = "ollama_model_inventory", timeout_ms = 5000, follow_redirects = false,
			failure_log_level = "warn" })
	end)
	case("waits for both the timer's callback and its close", function(world)
		world.inventory.get()
		world.deferred[1]:close()
		eq(#world.http, 0, "closed without firing")
		world.deferred[1]:finish()
		eq(#world.http, 1)
	end)
	case("waits for the close of a timer that fired while it was created", function(world)
		world.alter_deferred = function(op) op.fire(); return op end
		world.inventory.get()
		eq(#world.http, 0)
		world.deferred[1]:close()
		eq(#world.http, 1)
	end)
	case("publishes the names once the request is physically closed", function(world)
		world.inventory.get()
		world.deferred[1]:finish()
		local request = world.http[1]
		request.result = World.answer({ { name = "first:1b", model = "ignored" }, { model = "second:2b" },
			{ name = "", model = "third:3b" } })
		for _, listener in ipairs(request.listeners) do listener() end
		eq(status(world), UNKNOWN)
		eq(world.changes, 0)
		request:finish()
		eq(world.changes, 1)
		eq(world.inventory.pending(), false)
		eq(status(world), { models = { "first:1b", "second:2b", "third:3b" }, known = true, identified = true })
		eq(world.logged("info", "Fetched 3 model(s)"), 1)
		eq(world.logged("warn", "unavailable"), 0)
		request:close()
		eq(world.changes, 1, "a repeated close publishes nothing")
	end)
	case("tells an empty server from an unknown one", function(world)
		world.inventory.get()
		world.acquire({})
		eq(status(world), { models = {}, known = true, identified = true })
	end)
	case("accepts a timer and a request that end while they are created", function(world)
		world.alter_deferred = function(op) op:finish(); return op end
		world.alter_http = function(op) op.result = World.answer({ { name = "inline" } }); op:finish(); return op end
		eq(world.inventory.get(), {})
		eq(world.inventory.get(), { "inline" })
		eq(#world.http, 1)
	end)
end)

helpers.describe("model inventory: projections", function()
	case("never let a caller change the cache", function(world)
		world.inventory.get()
		world.acquire({ { name = "kept" } })
		for _, projection in ipairs({ "get", "peek", "peek_status" }) do
			local models = world.inventory[projection]()
			models[1], models[2] = "changed", "added"
			eq(world.inventory.peek(), { "kept" }, projection)
		end
	end)
	case("peek without ever asking the server", function(world)
		eq(world.inventory.peek(), {})
		eq(status(world), UNKNOWN)
		eq(#world.deferred, 0)
		eq(world.inventory.pending(), false)
	end)
	case("answer one value each, the status aside", function(world)
		world.inventory.get()
		world.acquire({ { name = "kept" } })
		eq(select("#", world.inventory.get()), 1)
		eq(select("#", world.inventory.peek()), 1)
	end)
	case("identify each published list apart", function(world)
		world.inventory.get()
		world.acquire({ { name = "same" } })
		local _, _, first = world.inventory.peek_status()
		local _, _, again = world.inventory.peek_status()
		helpers.assert_true(rawequal(first, again))
		world.inventory.refresh()
		world.acquire({ { name = "same" } })
		local _, _, second = world.inventory.peek_status()
		eq(rawequal(first, second), false)
	end)
	case("know nothing of a source that changed", function(world)
		world.inventory.get()
		world.acquire({ { name = "kept" } })
		world.source_answer = false
		eq(status(world), UNKNOWN)
		eq(world.inventory.get(), {})
		eq(#world.deferred, 1)
	end)
	case("drop an answer overtaken by a read made during it", function(world)
		world.inventory.get()
		world.acquire({ { name = "kept" } })
		-- One check of the read's own source, one of the published list's.
		for at = 1, 2 do
			local inner
			local target = world.checks + at
			world.on_check = function(count)
				if count == target then inner = world.inventory.peek() end
			end
			eq(world.inventory.peek(), {}, "during check " .. at)
			eq(inner, { "kept" }, "during check " .. at)
		end
	end)
end)

helpers.describe("model inventory: repeated requests", function()
	case("a failed cold request is not repeated by projections", function(world)
		for _, result in ipairs({ { ok = false }, { ok = true, status = 500, body = "{}" }, { ok = true, status = 200, body = "{" } }) do
			world.changes = 0
			world.inventory.refresh()
			local asked = #world.http
			world.deferred[#world.deferred]:finish()
			world.http[asked + 1].result = result
			world.http[asked + 1]:finish()
			eq(world.changes, 1, "the settled failure is a change")
			eq(world.inventory.pending(), false)
			eq(status(world), UNKNOWN)
			eq(world.inventory.get(), {})
			eq(#world.http, asked + 1)
			eq(#world.deferred, asked + 1)
		end
		eq(world.logged("warn", "Ollama model inventory is unavailable."), 3)
	end)
	case("an explicit refresh asks again and forgets the earlier list", function(world)
		world.inventory.get()
		world.acquire({ { name = "old" } })
		eq(world.inventory.refresh(), {})
		eq(status(world), UNKNOWN)
		eq(#world.deferred, 2)
		world.acquire({ { name = "new" } })
		eq(world.inventory.get(), { "new" })
		eq(world.changes, 2)
	end)
	case("requests made during one join it", function(world)
		world.inventory.get()
		eq(world.inventory.get(), {})
		eq(world.inventory.refresh(), {})
		eq(#world.deferred, 1)
		world.acquire({ { name = "only" } })
		eq(world.inventory.get(), { "only" })
		eq(#world.http, 1)
	end)
	case("a list still held is answered while its notification runs", function(world)
		local seen
		world.on_change = function() seen = world.inventory.get() end
		world.inventory.get()
		world.acquire({ { name = "told" } })
		eq(seen, { "told" })
	end)
	case("a raising listener is reported and keeps the list", function(world)
		world.on_change = function() error("fixture listener") end
		world.inventory.get()
		world.acquire({ { name = "kept" } })
		eq(world.logged("error", "Model inventory notification raised."), 1)
		eq(world.inventory.get(), { "kept" })
	end)
	case("no listener at all is fine", function(world)
		world.inventory.get()
		world.acquire({ { name = "kept" } })
		eq(world.inventory.get(), { "kept" })
		eq(world.logged("error", "notification"), 0)
	end, function(world) world.context.changed = nil end)
end)

helpers.describe("model inventory: after an installation", function()
	case("asks at once when nothing runs", function(world)
		eq(world.inventory.refresh_after_mutation(), {})
		eq(#world.deferred, 1)
		world.acquire({ { name = "installed" } })
		eq(world.inventory.get(), { "installed" })
	end)
	case("asks again after a request that started before it, whose answer is dropped", function(world)
		world.inventory.get()
		world.deferred[1]:finish()
		eq(world.inventory.refresh_after_mutation(), {})
		eq(world.inventory.refresh_after_mutation(), {})
		eq(#world.deferred, 1, "the earlier request still owns the server")
		world.http[1].result = World.answer({ { name = "before" } })
		world.http[1]:finish()
		eq(world.changes, 0)
		eq(world.inventory.pending(), true)
		eq(status(world), UNKNOWN)
		eq(#world.deferred, 2, "two installations share one observation")
		eq(world.http[1].cancels, 0)
		world.acquire({ { name = "after" } })
		eq(world.inventory.get(), { "after" })
		eq(world.changes, 1)
		eq(#world.deferred, 2)
	end)
	case("asks nothing more for a source that changed meanwhile", function(world)
		world.inventory.get()
		world.deferred[1]:finish()
		world.inventory.refresh_after_mutation()
		world.source_answer = false
		world.http[1].result = World.answer({ { name = "before" } })
		world.http[1]:finish()
		eq(#world.deferred, 1)
		eq(world.changes, 0)
		eq(world.inventory.pending(), false)
	end)
	case("is forgotten with the request it waited for", function(world)
		world.inventory.get()
		world.deferred[1]:finish()
		world.inventory.refresh_after_mutation()
		eq(world.inventory.cancel(), true)
		eq(world.inventory.pending(), false)
		eq(#world.deferred, 1)
	end)
end)
