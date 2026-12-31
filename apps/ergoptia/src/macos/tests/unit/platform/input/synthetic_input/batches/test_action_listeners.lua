--- tests/unit/platform/input/synthetic_input/batches/test_action_listeners.lua

--- ==============================================================================
--- MODULE: Synthetic Action Listener Registration
--- DESCRIPTION:
--- Registers, replaces and removes the consumers told about synthetic actions.
--- A refused registration changes nothing, a removed consumer is never called,
--- and a dispatcher that keeps failing retries with growing delays, then stops.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local REGISTER = "adapters.synthetic_input.register_action_listener: "
local UNREGISTER = "adapters.synthetic_input.unregister_action_listener: "


--- Hands one action over through a callback return.
--- @param world table Batches world.
local function act(world)
	local record = world.open("action")
	local batch = world.input.begin_callback(record.tx)
	world.input.keyStroke(batch, {}, "a")
	world.input.finish_callback(batch, true)
	world.input.seal(record.tx)
end


--- Finds the retained dispatcher that serves the listeners: the only delayed
--- timer created after the adapter loaded.
--- @param world table Batches world.
--- @return table handle
local function dispatcher(world)
	return world.fixture.delayed_handles[3]
end


--- Makes the dispatcher refuse to start while a flag is up, and counts its calls.
--- @param world table Batches world.
--- @return table control { refuse, starts, stops, delays }
local function control_dispatcher(world)
	local handle = dispatcher(world)
	local control = { refuse = false, stops = 0, delays = {} }
	local native_start, native_stop = handle.start, handle.stop
	handle.start = function(self, delay)
		control.delays[#control.delays + 1] = delay
		if control.refuse then return nil end
		return native_start(self, delay)
	end
	handle.stop = function(self) control.stops = control.stops + 1; return native_stop(self) end
	return control
end


--- Runs run-loop turns while the dispatcher bookkeeping cannot run.
--- @param callback function
local function with_broken_sort(callback)
	local sort = table.sort
	table.sort = function() error("bookkeeping unavailable", 0) end
	local ok, failure = pcall(callback)
	table.sort = sort
	if not ok then error(failure, 0) end
end


helpers.describe("synthetic input batches: who may listen to actions", function()
	helpers.it("explains every malformed registration and removal", function()
		Batches.run(function(world)
			local input = world.input
			for name, id in pairs({ number = 5, empty = "", table = {} }) do
				Batches.assert_refused(REGISTER .. "listener_id must be non-empty", "a " .. name .. " id",
					input.register_action_listener, id, function() end)
				Batches.assert_refused(UNREGISTER .. "listener_id must be non-empty", "a " .. name .. " id",
					input.unregister_action_listener, id)
			end
			Batches.assert_refused(REGISTER .. "listener_id must be non-empty", "a missing id",
				input.register_action_listener, nil, function() end)
			Batches.assert_refused(REGISTER .. "callback must be a function", "a missing callback",
				input.register_action_listener, "unit", nil)
			helpers.assert_eq(#world.fixture.delayed_handles, 2, "a refused registration must create no timer")
		end)
	end)

	helpers.it("bounds the consumers, and frees a slot only when one leaves", function()
		Batches.run(function(world)
			local input = world.input
			local function listen(id) return input.register_action_listener(id, function() end) end
			for index = 1, input.CONSUMER_LIMIT do
				helpers.assert_eq(listen("unit." .. index), true, "consumer " .. index .. " must be admitted")
			end
			helpers.assert_eq(listen("unit.1"), true, "a consumer may replace itself when every slot is taken")
			Batches.assert_refused("action listener limit exhausted", "one consumer too many", listen, "unit.extra")
			helpers.assert_eq(input.unregister_action_listener("unit.2"), true, "a registered consumer may leave")
			helpers.assert_eq(input.unregister_action_listener("unit.2"), false, "leaving twice changes nothing")
			helpers.assert_eq(listen("unit.extra"), true, "the freed slot must be usable")
			Batches.assert_refused("action listener limit exhausted", "one consumer too many", listen, "unit.2")
			helpers.assert_eq(#world.fixture.delayed_handles, 3, "every consumer shares one dispatcher")
		end)
	end)

	helpers.it("refuses to register without a usable dispatcher, and says what the timer answered", function()
		for _, case in ipairs(Batches.UNUSABLE_TIMERS) do
			Batches.run(function(world)
				local native = world.fixture.timer.delayed.native
				world.fixture.make_delayed = case.make
				Batches.assert_refused("cannot create retained action dispatcher - " .. case.cause,
					"a dispatcher that is " .. case.name, world.input.register_action_listener, "unit", function() end)
				helpers.assert_eq(world.input.unregister_action_listener("unit"), false,
					"a refused consumer must not be registered")
				world.fixture.make_delayed = native
				local calls = 0
				helpers.assert_eq(world.input.register_action_listener("unit", function() calls = calls + 1 end), true,
					"the next registration must recover")
				act(world)
				world.settle()
				helpers.assert_eq(calls, 1, "the recovered consumer must hear the action")
			end, nil, function(fixture)
				local native = fixture.timer.delayed.new
				fixture.timer.delayed.native = native
				fixture.timer.delayed.new = function(...) return (fixture.make_delayed or native)(...) end
			end)
		end
	end)
end)


helpers.describe("synthetic input batches: a consumer that missed an action", function()
	helpers.it("starts from the current action unless it names an older one", function()
		Batches.run(function(world)
			local input = world.input
			local before = input.current_action_epoch()
			act(world)
			world.settle()
			local calls = {}
			local function listen(id, epoch)
				input.register_action_listener(id, function(token, time_ms)
					calls[#calls + 1] = { id = id, token = token, time_ms = time_ms }
				end, epoch)
			end
			listen("current")
			listen("named", input.current_action_epoch())
			helpers.assert_eq(#world.fixture.timers, 0, "an up-to-date consumer needs no wake")
			listen("late", before)
			helpers.assert_eq(world.fixture.fire_next_timer(), 0, "a late consumer is woken at once")
			helpers.assert_eq(#calls, 1, "only the late consumer missed something")
			helpers.assert_eq(calls[1].id, "late", "the late consumer must be the one called")
			local epoch, time_ms = input.current_action_epoch()
			helpers.assert_true(calls[1].token == epoch, "it must receive the current action")
			helpers.assert_eq(calls[1].time_ms, time_ms, "it must receive the handoff time")
		end)
	end)

	helpers.it("puts the previous consumer back when a replacement cannot be woken", function()
		Batches.run(function(world)
			local input = world.input
			local before = input.current_action_epoch()
			local heard = {}
			input.register_action_listener("unit", function() heard[#heard + 1] = "previous" end)
			local control = control_dispatcher(world)
			act(world)
			world.settle()
			control.refuse = true
			helpers.assert_eq(input.register_action_listener("unit", function() heard[#heard + 1] = "next" end, before),
				false, "a consumer nobody can wake must be refused")
			helpers.assert_eq(control.stops, 0, "the previous consumer still needs its dispatcher")
			control.refuse = false
			act(world)
			world.settle()
			helpers.assert_eq(table.concat(heard, ","), "previous,previous", "the previous consumer must keep listening")
			helpers.assert_eq(input.unregister_action_listener("unit"), true, "the previous consumer still holds its slot")
			helpers.assert_eq(control.stops, 1, "the last consumer to leave stops the dispatcher")
		end)
	end)

	helpers.it("frees the slot of a new consumer that cannot be woken", function()
		Batches.run(function(world)
			local input = world.input
			local before = input.current_action_epoch()
			input.register_action_listener("probe", function() end)
			local control = control_dispatcher(world)
			input.unregister_action_listener("probe")
			act(world)
			world.settle()
			control.refuse, control.stops = true, 0
			for _ = 1, input.CONSUMER_LIMIT + 1 do
				helpers.assert_eq(input.register_action_listener("unit", function() end, before), false,
					"a consumer nobody can wake must be refused")
			end
			helpers.assert_eq(control.stops, input.CONSUMER_LIMIT + 1, "each refusal leaves the dispatcher at rest")
			helpers.assert_eq(input.unregister_action_listener("unit"), false, "a refused consumer is not registered")
			local wakes = #control.delays
			act(world)
			world.settle()
			helpers.assert_eq(#control.delays, wakes, "without a consumer an action wakes nobody")
		end)
	end)
end)


helpers.describe("synthetic input batches: a refused registration beside other consumers", function()
	helpers.it("still serves the consumers that waited before a refused registration", function()
		Batches.run(function(world)
			local input = world.input
			local before = input.current_action_epoch()
			local calls = 0
			input.register_action_listener("waiting", function() calls = calls + 1 end)
			local control = control_dispatcher(world)
			control.refuse = true
			act(world)
			helpers.assert_eq(input.register_action_listener("late", function() end, before), false,
				"a consumer nobody can wake must be refused")
			helpers.assert_eq(control.stops, 0, "a waiting consumer still needs its dispatcher")
			control.refuse = false
			world.settle()
			helpers.assert_eq(calls, 1, "the waiting consumer must hear the action from the next turn")
		end)
	end)

	helpers.it("wakes nobody after a refused registration when every consumer is up to date", function()
		Batches.run(function(world)
			local input = world.input
			local before = input.current_action_epoch()
			local record = world.open("action")
			local batch = input.begin_callback(record.tx)
			input.keyStroke(batch, {}, "a")
			input.finish_callback(batch, true)
			input.seal(record.tx)
			local confirmation = table.remove(world.fixture.timers, 1)
			input.register_action_listener("current", function() end)
			local control = control_dispatcher(world)
			control.refuse = true
			helpers.assert_eq(input.register_action_listener("late", function() end, before), false,
				"a consumer nobody can wake must be refused")
			local wakes = #control.delays
			confirmation.callback()
			helpers.assert_eq(#control.delays, wakes, "an up-to-date consumer must not be woken again")
		end)
	end)
end)


helpers.describe("synthetic input batches: consumers that leave", function()
	helpers.it("calls many consumers in the order of their names", function()
		-- Lua walks a table in an order of its own, new at each start: several sets of
		-- names, so that no lucky order hides a wrong comparison.
		for round = 1, 12 do
			Batches.run(function(world)
				local heard, sorted = {}, {}
				for index = 1, world.input.CONSUMER_LIMIT do
					local name = string.format("%02d.%d", (index * 7) % 17, round)
					sorted[#sorted + 1] = name
					world.input.register_action_listener(name, function() heard[#heard + 1] = name end)
				end
				table.sort(sorted)
				act(world)
				world.settle()
				helpers.assert_eq(heard, sorted)
				helpers.assert_eq(#world.logged("error"), 0, "sorting them is no failure")
			end)
		end
	end)

	helpers.it("keeps the others served, and stops the dispatcher after the last one", function()
		Batches.run(function(world)
			local input = world.input
			local heard = {}
			for _, id in ipairs({ "first", "second" }) do
				input.register_action_listener(id, function() heard[#heard + 1] = id end)
			end
			local control = control_dispatcher(world)
			act(world)
			input.unregister_action_listener("second")
			helpers.assert_eq(control.stops, 0, "the remaining consumer still needs its dispatcher")
			world.settle()
			helpers.assert_eq(table.concat(heard, ","), "first", "only the remaining consumer may be called")
			act(world)
			local wakes = #control.delays
			input.unregister_action_listener("first")
			helpers.assert_eq(control.stops, 1, "the last consumer to leave stops the dispatcher")
			world.settle()
			helpers.assert_eq(table.concat(heard, ","), "first", "a consumer that left is never called")
			helpers.assert_eq(#control.delays, wakes, "nothing may wake the dispatcher for nobody")
		end)
	end)
end)


--- Fires turns until the dispatcher has run the given number of times.
--- @param world table Batches world.
--- @param control table Dispatcher control.
--- @return string delays Delays the dispatcher was asked for.
local function run_failures(world, control)
	with_broken_sort(world.settle)
	local delays = {}
	for _, delay in ipairs(control.delays) do delays[#delays + 1] = string.format("%.2f", delay) end
	control.delays = {}
	return table.concat(delays, " ")
end


helpers.describe("synthetic input batches: a dispatcher that keeps failing", function()
	helpers.it("retries with growing delays, gives the action up, then serves the next one", function()
		Batches.run(function(world)
			local input = world.input
			local before = input.current_action_epoch()
			local calls = 0
			input.register_action_listener("unit", function() calls = calls + 1 end)
			local control = control_dispatcher(world)
			act(world)
			-- The confirmation turn wakes a waiting consumer once more, at no delay.
			local delays = run_failures(world, control):gsub("^0%.00 ", ""):gsub("0%.00 ", "")
			helpers.assert_eq(delays, "0.05 0.10 0.20 0.40", "each retry must wait twice as long")
			helpers.assert_eq(#world.logged("error", "bookkeeping unavailable"), input.ACTION_LISTENER_MAX_ATTEMPTS,
				"every failed attempt names its cause")
			world.assert_one_line("error", "failed " .. input.ACTION_LISTENER_MAX_ATTEMPTS .. " times", "giving up is said once")
			helpers.assert_eq(calls, 0, "no consumer was reached")

			local late = 0
			input.register_action_listener("late", function() late = late + 1 end, before)
			world.settle()
			helpers.assert_eq(late, 1, "a consumer that comes later still catches up")
			helpers.assert_eq(calls, 0, "an action given up is not delivered again")
			act(world)
			world.settle()
			helpers.assert_eq(calls, 1, "the next action must reach the consumer")
			helpers.assert_eq(late, 2, "the next action must reach every consumer")
		end)
	end)

	helpers.it("is left alone by output that is no action once it gave up", function()
		Batches.run(function(world)
			world.input.register_action_listener("unit", function() end)
			local control = control_dispatcher(world)
			act(world)
			run_failures(world, control)
			local record = world.open("replacement")
			local batch = world.input.begin_callback(record.tx)
			world.input.keyStroke(batch, {}, "a")
			world.input.finish_callback(batch, true)
			world.input.seal(record.tx)
			world.settle()
			helpers.assert_eq(record.completions, { "complete" })
			helpers.assert_eq(control.delays, {}, "only a later action wakes it again")
		end)
	end)
end)

helpers.describe("synthetic input batches: a new action after a dispatcher that failed", function()
	helpers.it("gives a new action its own short delay and its own budget", function()
		Batches.run(function(world)
			world.input.register_action_listener("unit", function() end)
			local control = control_dispatcher(world)
			act(world)
			with_broken_sort(function()
				world.fixture.fire_next_timer()
				for _, delay in ipairs({ 0.05, 0.1, 0.2 }) do
					helpers.assert_not_nil(world.fixture.fire_timer_matching(delay), "a retry after " .. delay)
				end
			end)
			control.delays = {}
			act(world)
			with_broken_sort(function()
				for _ = 1, 4 do world.fixture.fire_timer_matching(0) end
			end)
			local retry = nil
			for _, delay in ipairs(control.delays) do retry = retry or (delay > 0 and delay or nil) end
			helpers.assert_eq(retry, world.input.ACTION_LISTENER_RETRY_SEC, "the failures of the action before are not counted")
			helpers.assert_eq(#world.logged("error", "quarantining"), 0, "nor do they end its budget")
		end)
	end)

	helpers.it("restarts the delays for a new action, and after a success", function()
		Batches.run(function(world)
			local input = world.input
			local before = input.current_action_epoch()
			input.register_action_listener("unit", function() end)
			local control = control_dispatcher(world)
			act(world)
			with_broken_sort(function()
				world.fixture.fire_next_timer()
				world.fixture.fire_timer_matching(input.ACTION_LISTENER_RETRY_SEC)
			end)
			control.delays = {}
			act(world)
			with_broken_sort(function() world.fixture.fire_timer_matching(0, true) end)
			world.settle()
			control.delays = {}
			input.register_action_listener("late", function() end, before)
			with_broken_sort(function() world.fixture.fire_next_timer() end)
			helpers.assert_eq(control.delays[2], input.ACTION_LISTENER_RETRY_SEC,
				"after a success the first retry must be the short one again")
		end)
	end)
end)
