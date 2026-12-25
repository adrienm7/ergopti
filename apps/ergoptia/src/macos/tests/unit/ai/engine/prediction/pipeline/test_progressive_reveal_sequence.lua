--- tests/unit/ai/engine/prediction/pipeline/test_progressive_reveal_sequence.lua

--- ==============================================================================
--- MODULE: Progressive Reveal Sequence
--- DESCRIPTION:
--- Runs the reveal chain over the real timer scheduler and native timer doubles:
--- each delivery carries the partial list, the elapsed time and the two
--- « finished » flags the tooltip reads, and a timer that fails mid-chain ends in
--- one complete publication.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local REVEAL = "ai.engine.prediction.progressive_reveal"
local COMMON = "ai.engine.api.common"
local SCHEDULER = "core.events.timer_scheduler"
local LOGGER = "core.logger.engine.logger"
local TAG = "llm.progressive_reveal"

--- Loads the real chain over inspectable native timers.
--- @param callback function Receives { reveal, lines, timers, seen, receive, fire }.
local function with_reveal(callback)
	helpers.with_stub_scope({ REVEAL, COMMON, SCHEDULER, LOGGER }, function()
		local world = { timers = {}, seen = {} }
		local logger, lines = LogFixture.new()
		logger.callback = function(tag, label, fn, ...)
			local results = table.pack(xpcall(fn, debug.traceback, ...))
			if not results[1] then logger.error(tag, "Callback '%s' raised: %s.", label, tostring(results[2])) end
			return table.unpack(results, 1, results.n)
		end
		world.lines = lines
		package.loaded[LOGGER] = logger
		world.reveal = helpers.load_with_stubs(REVEAL, {
			timer = {
				new = function(delay, fn)
					if world.refuse_new then return nil end
					if world.raise_new then error("native timer construction raised") end
					local timer = { delay = delay, fn = fn, active = false, stops = 0 }
					function timer:start() self.active = not world.refuse_start; return self.active and self or nil end
					function timer:stop()
						self.stops = self.stops + 1
						if world.refuse_stop then return false end
						self.active = false
						return self
					end
					function timer:running() return self.active end
					world.timers[#world.timers + 1] = timer
					return timer
				end,
				absoluteTime = function() return 0 end,
				secondsSinceEpoch = function() return 0 end,
			},
		})
		-- Loading the scheduler and the API helpers logs on its own.
		for index = #lines, 1, -1 do lines[index] = nil end
		world.receive = function(...)
			world.seen[#world.seen + 1] = { n = select("#", ...), ... }
		end
		world.fire = function(index) world.timers[index].fn() end
		callback(world)
	end)
end

helpers.describe("progressive reveal sequence", function()
	helpers.it("reveals one more result per turn and marks only the last one final", function()
		with_reveal(function(world)
			helpers.assert_eq(world.reveal.deliver({ "a", "b", "c" }, world.receive, 42), true)
			helpers.assert_eq(#world.timers, 1, "one turn is armed at a time")
			helpers.assert_eq(world.timers[1].delay, 0)
			helpers.assert_eq(world.seen, { { n = 4, { "a" }, 42, false, true } })
			world.fire(1)
			world.fire(2)
			helpers.assert_eq(world.seen, {
				{ n = 4, { "a" }, 42, false, true },
				{ n = 4, { "a", "b" }, 42, false, true },
				{ n = 4, { "a", "b", "c" }, 42, true, false },
			})
			helpers.assert_eq(#world.timers, 2, "the final result arms nothing more")
			helpers.assert_eq({ world.timers[1].active, world.timers[2].active }, { false, false })
			helpers.assert_eq(#world.lines, 0)
		end)
	end)

	helpers.it("delivers a single result as final at once", function()
		with_reveal(function(world)
			helpers.assert_eq(world.reveal.deliver({ "only" }, world.receive, 5), true)
			helpers.assert_eq(world.seen, { { n = 4, { "only" }, 5, true, false } })
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("refuses anything that holds no result", function()
		with_reveal(function(world)
			for _, results in ipairs({ {}, "text", 7 }) do
				helpers.assert_eq(world.reveal.deliver(results, world.receive, 5), false)
			end
			helpers.assert_eq(world.reveal.deliver(nil, world.receive, 5), false)
			helpers.assert_eq({ #world.seen, #world.timers }, { 0, 0 })
		end)
	end)

	helpers.it("walks the whole chain without a receiver", function()
		with_reveal(function(world)
			helpers.assert_eq(world.reveal.deliver({ "a", "b" }, nil, 5), true)
			world.fire(1)
			helpers.assert_eq({ #world.timers, #world.lines }, { 1, 0 })
		end)
	end)
end)

helpers.describe("progressive reveal receivers and identity", function()
	helpers.it("continues after a receiver that raises", function()
		with_reveal(function(world)
			local sizes = {}
			world.reveal.deliver({ "a", "b" }, function(values)
				sizes[#sizes + 1] = #values
				error("tooltip failed")
			end, 5)
			world.fire(1)
			helpers.assert_eq(sizes, { 1, 2 })
			helpers.assert_eq(#world.lines, 2)
			helpers.assert_not_nil(LogFixture.find(world.lines, "error", "Callback 'on_success' raised"))
		end)
	end)

	helpers.it("publishes nothing for a request that is already stale", function()
		with_reveal(function(world)
			for _, answer in ipairs({ false, "yes" }) do
				world.reveal.deliver({ "a", "b" }, world.receive, 5, function() return answer end)
			end
			helpers.assert_eq({ #world.seen, #world.timers, #world.lines }, { 0, 0, 0 })
		end)
	end)

	helpers.it("stops and reports when the identity check raises", function()
		with_reveal(function(world)
			world.reveal.deliver({ "a", "b" }, world.receive, 5, function() error("identity lost") end)
			helpers.assert_eq({ #world.seen, #world.timers, #world.lines }, { 0, 0, 1 })
			local line = LogFixture.find(world.lines, "error", "identity check raised")
			helpers.assert_eq(line.tag, TAG)
			helpers.assert_true(line.text:find("identity lost", 1, true) ~= nil, "the cause is named")
		end)
	end)
end)

helpers.describe("progressive reveal falls forward to the complete result", function()
	for _, failure in ipairs({ "refuse_new", "raise_new", "refuse_start" }) do
		helpers.it("publishes the complete result once when the turn cannot be armed: " .. failure, function()
			with_reveal(function(world)
				world[failure] = true
				helpers.assert_eq(world.reveal.deliver({ "a", "b", "c" }, world.receive, 9), true)
				helpers.assert_eq(world.seen, {
					{ n = 4, { "a" }, 9, false, true },
					{ n = 4, { "a", "b", "c" }, 9, true, false },
				})
				helpers.assert_not_nil(LogFixture.find(world.lines, "error",
					"Progressive reveal timer did not commit; publishing complete result"))
			end)
		end)
	end

	helpers.it("publishes the complete result once when arming fails mid-chain", function()
		with_reveal(function(world)
			world.reveal.deliver({ "a", "b", "c" }, world.receive, 9)
			world.refuse_start = true
			world.fire(1)
			helpers.assert_eq(world.seen, {
				{ n = 4, { "a" }, 9, false, true },
				{ n = 4, { "a", "b" }, 9, false, true },
				{ n = 4, { "a", "b", "c" }, 9, true, false },
			})
		end)
	end)

	helpers.it("does not publish the complete result of a request gone stale while arming", function()
		with_reveal(function(world)
			local current = true
			world.refuse_new = true
			world.reveal.deliver({ "a", "b" }, function(...)
				world.receive(...)
				current = false
			end, 9, function() return current end)
			helpers.assert_eq(#world.seen, 1)
		end)
	end)

	helpers.it("jumps to the complete result when the fired timer cannot be stopped", function()
		with_reveal(function(world)
			world.reveal.deliver({ "a", "b", "c" }, world.receive, 9)
			world.refuse_stop = true
			world.fire(1)
			helpers.assert_eq(world.seen, {
				{ n = 4, { "a" }, 9, false, true },
				{ n = 4, { "a", "b", "c" }, 9, true, false },
			})
			helpers.assert_eq(#world.timers, 1, "no turn is armed behind a timer that is still running")
			helpers.assert_eq(LogFixture.find(world.lines, "error",
				"Progressive reveal timer cleanup was refused; retained exact handle.").tag, TAG)
			-- The native timer repeats: its later deliveries only retry the stop.
			world.fire(1)
			helpers.assert_eq(#world.seen, 2)
		end)
	end)
end)

helpers.describe("progressive reveal delivers each step once", function()
	--- Runs the chain over a scheduler port whose turns the scenario delivers.
	--- @param port table Behaviour: committed and cancel(handle).
	--- @param callback function Receives the delivered sizes and the armed turns.
	local function with_port(port, callback)
		helpers.with_fresh_modules({ REVEAL, SCHEDULER }, function()
			local turns, sizes = {}, {}
			package.loaded[SCHEDULER] = {
				after = function(_, fn)
					local handle = { fired = false, committed = port.committed, timer = port.timer }
					turns[#turns + 1] = { fn = fn, handle = handle }
					return handle, port.committed
				end,
				cancel = port.cancel,
			}
			require(REVEAL).deliver({ "a", "b", "c" }, function(values) sizes[#sizes + 1] = #values end, 9)
			callback(sizes, turns)
		end)
	end

	helpers.it("reveals each step once when a turn is delivered twice", function()
		with_port({ committed = true, cancel = function() return true end }, function(sizes, turns)
			turns[1].fn()
			turns[1].fn()
			helpers.assert_eq({ sizes, #turns }, { { 1, 2 }, 2 })
			turns[2].fn()
			turns[2].fn()
			helpers.assert_eq({ sizes, #turns }, { { 1, 2, 3 }, 2 }, "the final result is delivered once")
		end)
	end)

	helpers.it("publishes the complete result once while the stop stays refused", function()
		with_port({ committed = true, timer = {}, cancel = function() return false end }, function(sizes, turns)
			turns[1].fn()
			turns[1].fn()
			helpers.assert_eq(sizes, { 1, 3 })
		end)
	end)

	helpers.it("publishes the complete result and names the cause when arming raises", function()
		with_reveal(function(world)
			local scheduler = package.loaded[SCHEDULER]
			scheduler.after = function() error("scheduler gone") end
			world.reveal.deliver({ "a", "b", "c" }, world.receive, 9)
			helpers.assert_eq({ #world.seen, #world.seen[2][1] }, { 2, 3 })
			helpers.assert_not_nil(LogFixture.find(world.lines, "error", "scheduler gone"))
			scheduler.after = function() return "refusal detail", false end
			world.reveal.deliver({ "a", "b", "c" }, world.receive, 9)
			helpers.assert_not_nil(LogFixture.find(world.lines, "error", "publishing complete result: refusal detail."))
		end)
	end)

	helpers.it("keeps the exact handle of an uncommitted turn to retry its stop", function()
		local stops = {}
		with_port({ committed = false, timer = {}, cancel = function(handle)
			stops[#stops + 1] = handle
			return false
		end }, function(sizes, turns)
			helpers.assert_eq({ sizes, #stops }, { { 1, 3 }, 1 })
			turns[1].fn()
			helpers.assert_eq({ sizes, #stops }, { { 1, 3 }, 2 })
			helpers.assert_true(rawequal(stops[2], turns[1].handle))
		end)
	end)
end)
