--- tests/unit/metrics/ui/test_dashboard_write_queue.lua

--- ==============================================================================
--- MODULE: Dashboard Requests Queued Behind A Write (Linux)
--- DESCRIPTION:
--- While the statistics are written, a page's requests wait for one
--- notification; these cases pin which of them are answered when it comes.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local function statistics(subscribe)
	local world = { pending = true, generation = 1, subscribers = {} }
	world.keystats = {
		get_flush_status = function()
			return { phase = "x", pending = world.pending, has_debt = false, read_safe = not world.pending,
				committed = true, stopping = false, generation = world.generation }
		end,
		is_flush_pending = function() return world.pending end,
		has_flush_debt = function() return false end,
		when_flush_settled = subscribe or function(callback)
			world.subscribers[#world.subscribers + 1] = callback
			return true
		end,
	}
	function world.settle()
		world.pending = false
		local due = world.subscribers
		world.subscribers = {}
		for _, callback in ipairs(due) do callback() end
	end
	return world
end

local function with_queue(body)
	World.with({}, { "metrics.ui.flush_bridge" }, function(lines)
		local Flush = require("metrics.ui.flush_bridge")
		local pushed = {}
		local requests = Flush.new("app", function(result) pushed[#pushed + 1] = result.name; return true end)
		local function ask(world, name, mutation)
			return requests.run({ keystats = world.keystats }, nil, function() return { name = name } end, mutation)
		end
		body({ requests = requests, pushed = pushed, ask = ask, lines = lines })
	end)
end

H.describe("dashboard requests queued behind a write", function()
	H.it("one notification answers the latest read and every change, in order (queue-order)", function()
		with_queue(function(Q)
			local world = statistics()
			H.assert_nil(Q.ask(world, "old read"))
			Q.ask(world, "change 1", true)
			Q.ask(world, "read")
			Q.ask(world, "change 2", true)
			H.assert_eq(#world.subscribers, 1)
			world.settle()
			H.assert_eq(Q.pushed, { "change 1", "read", "change 2" })
		end)
	end)

	H.it("a notification is served once (queue-once)", function()
		with_queue(function(Q)
			local world = statistics()
			Q.ask(world, "change", true)
			local callback = world.subscribers[1]
			world.settle()
			callback()
			H.assert_eq(Q.pushed, { "change" })
			world.pending = true
			Q.ask(world, "next", true)
			H.assert_eq(#world.subscribers, 1, "a new write subscribes again")
		end)
	end)

	H.it("a later write or other statistics start their own queue (queue-new)", function()
		with_queue(function(Q)
			local first, second = statistics(), statistics()
			Q.ask(first, "first", true)
			Q.ask(second, "second", true)
			H.assert_eq({ #first.subscribers, #second.subscribers }, { 1, 1 })
			local late = first.subscribers[1]
			first.pending = false
			late()
			H.assert_eq(#Q.pushed, 0, "a replaced queue is not served")
			second.settle()
			H.assert_eq(Q.pushed, { "second" })
			second.pending = true
			Q.ask(second, "one", true)
			second.generation = 2
			Q.ask(second, "two", true)
			H.assert_eq(#second.subscribers, 2)
			second.settle()
			H.assert_eq(Q.pushed, { "second", "two" })
		end)
	end)

	H.it("a subscription answered at once is served once (queue-inline)", function()
		with_queue(function(Q)
			local world
			world = statistics(function(callback) world.pending = false; callback(); return true end)
			H.assert_nil(Q.ask(world, "change", true))
			H.assert_eq(Q.pushed, { "change" })
		end)
	end)
end)

H.describe("dashboard requests queued behind a write, continued", function()
	H.it("a refused subscription drops the request and the next one tries again (queue-refused)", function()
		for _, refusal in ipairs({ function() return false end, function() return "later" end,
			function() error("closed") end }) do
			with_queue(function(Q)
				local asked, kept = 0, nil
				local world = statistics(function(callback) asked, kept = asked + 1, callback; return refusal() end)
				H.assert_nil(Q.ask(world, "change", true))
				H.assert_contains(World.said(Q.lines, "error"), "subscription was refused")
				Q.ask(world, "again", true)
				H.assert_eq(asked, 2)
				world.pending = false
				kept()
				H.assert_eq(#Q.pushed, 0)
			end)
		end
	end)

	H.it("statistics that are stopping, or a closed page, are not waited for (queue-nobody)", function()
		with_queue(function(Q)
			local world = statistics()
			local status = world.keystats.get_flush_status
			world.keystats.get_flush_status = function()
				local out = status()
				out.stopping = true
				return out
			end
			Q.ask(world, "change", true)
			world.keystats.get_flush_status = status
			Q.requests.close(2)
			local host = { keystats = world.keystats, webview_manager = { page_current = function() return true end } }
			Q.requests.run(host, { app_name = "app", epoch = 1 }, function() return {} end, true)
			H.assert_eq(#world.subscribers, 0)
		end)
	end)

	H.it("a refusal does not drop the queue another owner started meanwhile (queue-reentry)", function()
		with_queue(function(Q)
			local second = statistics()
			local first = statistics(function()
				Q.ask(second, "second", true)
				return false
			end)
			Q.ask(first, "first", true)
			Q.ask(second, "third", true)
			H.assert_eq(#second.subscribers, 1, "the second queue is still the current one")
			second.settle()
			H.assert_eq(Q.pushed, { "second", "third" })
		end)
	end)

	H.it("a reset cancels what waits (queue-reset)", function()
		with_queue(function(Q)
			local world = statistics()
			Q.ask(world, "change", true)
			Q.requests.reset()
			world.settle()
			H.assert_eq(#Q.pushed, 0)
			world.pending = true
			Q.ask(world, "after", true)
			world.settle()
			H.assert_eq(Q.pushed, { "after" })
		end)
	end)
end)
