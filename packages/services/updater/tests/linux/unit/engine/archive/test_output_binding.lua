--- tests/unit/updater/engine/archive/test_output_binding.lua

--- ==============================================================================
--- MODULE: Archive Output Binding Tests
--- DESCRIPTION:
--- One exact producer and reader bind to one attempt. The file closes only
--- after the stream ended, the child exited and no write or probe is running.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.output_world")

local function started(configure)
	local world = World.new(configure, true)
	world.ticket = assert(world.lease:begin())
	return world
end

helpers.describe("Archive output producer binding", function()
	helpers.it("refuses anything that is not a complete producer for the current ticket", function()
		local world = World.new()
		helpers.assert_eq(world.lease:bind({}, World.producer()), false)
		world.ticket = assert(world.lease:begin())
		local function method() return true end
		local refused = { 5, {}, { is_settled = method }, { on_settled = method } }
		for index, producer in ipairs(refused) do
			helpers.assert_eq(world.lease:bind(world.ticket, producer), false, "case " .. index)
		end
		helpers.assert_eq(world.lease:bind(world.ticket, nil), false)
		helpers.assert_eq(world.lease:bind({}, World.producer()), false)
		helpers.assert_eq(world.closes, 0)
		helpers.assert_eq(world.lease:bind(world.ticket, World.producer()), true)
		local second = World.producer()
		helpers.assert_eq(world.lease:bind(world.ticket, second), false)
		helpers.assert_eq(#second.listeners, 0)
	end)

	helpers.it("asks the owner nothing before refusing a second producer", function()
		local world = started()
		assert(world.lease:bind(world.ticket, World.producer()))
		local calls = world.current_calls
		helpers.assert_eq(world.lease:bind(world.ticket, World.producer()), false)
		helpers.assert_eq(world.current_calls, calls)
	end)

	helpers.it("registers nothing for an owner that stopped being current", function()
		local world = started()
		world.current = false
		local producer = World.producer()
		helpers.assert_eq(world.lease:bind(world.ticket, producer), false)
		helpers.assert_eq(#producer.listeners, 0)
		helpers.assert_eq(world.closes, 1)
	end)

	helpers.it("retires the lease when the producer refuses its listener", function()
		for _, answer in ipairs({ function() return false end, function() return "yes" end,
			function() error("no listener") end }) do
			local world = started()
			local producer = World.producer()
			producer.subscribe = answer
			helpers.assert_eq(world.lease:bind(world.ticket, producer), false)
			helpers.assert_true(world.timer_cancels > 0)
			helpers.assert_eq(world.closes, 0)
			assert(world.lease:eof(world.ticket))
			producer:ack()
			helpers.assert_eq(world.closes, 1)
		end
	end)

	helpers.it("requires every reader method before binding, without retiring", function()
		local world = started()
		for _, input in ipairs({ 5, "reader" }) do
			helpers.assert_eq(world.lease:bind_input(world.ticket, World.producer(), input), false)
		end
		helpers.assert_eq(world.lease:bind_input(world.ticket, World.producer(), nil), false)
		for _, name in ipairs({ "abort", "reader_closed", "on_reader_closed" }) do
			local input = World.input()
			input[name] = nil
			helpers.assert_eq(world.lease:bind_input(world.ticket, World.producer(), input), false, name)
			helpers.assert_eq(#input.listeners, 0)
		end
		helpers.assert_eq(world.timer_cancels, 0)
		helpers.assert_eq(world.lease:bind_input(world.ticket, World.producer(), World.input()), true)
	end)

	helpers.it("retires the lease when the reader refuses its listener", function()
		for _, answer in ipairs({ function() return false end, function() return "yes" end,
			function() error("no listener") end }) do
			local world = started()
			local input = World.input()
			input.subscribe = answer
			helpers.assert_eq(world.lease:bind_input(world.ticket, World.producer(), input), false)
			helpers.assert_true(world.timer_cancels > 0)
		end
	end)

end)

helpers.describe("Archive output reader latching", function()
	helpers.it("latches a reader close it was told about, and only a real one", function()
		local world = World.new()
		local input = World.input()
		world:begin(input)
		input:ack()
		input.closed = false
		helpers.assert_eq(world:write("abc"), false)
		helpers.assert_eq(#world.writes, 0)

		local early = World.new()
		local reader = World.input()
		early:begin(reader)
		reader:notify()
		helpers.assert_true(early:write("abc"))
	end)

	helpers.it("latches a reader close first seen while admitting a write", function()
		local world = World.new()
		local input = World.input()
		world:begin(input)
		input.closed = true
		helpers.assert_eq(world:write("abc"), false)
		input.closed = false
		helpers.assert_eq(world:write("abc"), false)
		helpers.assert_eq(#world.writes, 0)
	end)

	helpers.it("ignores the listener of an attempt that was replaced", function()
		local world = World.new()
		local first = World.input()
		world:begin(first)
		world:finish_stream()
		world.ticket = assert(world.lease:begin(world.ticket))
		local producer, second = World.producer(), World.input()
		assert(world.lease:bind_input(world.ticket, producer, second))
		world.lease:cancel()
		local probes, asked = producer.probes, second.probes
		first:ack()
		helpers.assert_eq(producer.probes, probes)
		helpers.assert_eq(second.probes, asked)
	end)
end)

helpers.describe("Archive output physical closure", function()
	helpers.it("asks no physical owner anything while the lease is live", function()
		local world = World.new()
		local input = World.input()
		world:begin(input)
		assert(world.lease:eof(world.ticket))
		world.producer:ack()
		input:ack()
		helpers.assert_eq(world.producer.probes, 0)
		helpers.assert_eq(world.closes, 0)
	end)

	helpers.it("asks a closed lease's producer nothing more", function()
		local world = World.new()
		world:begin()
		world.lease:cancel()
		world:finish_stream()
		local probes = world.producer.probes
		helpers.assert_eq(world.closes, 1)
		world.producer:ack()
		helpers.assert_eq(world.producer.probes, probes)
	end)

	helpers.it("never nests a closing probe inside another", function()
		local world = World.new()
		world:begin()
		assert(world.lease:eof(world.ticket))
		local depth, deepest = 0, 0
		world.producer.probe = function()
			depth = depth + 1
			deepest = math.max(deepest, depth)
			if depth < 3 then assert(world.lease:eof(world.ticket)) end
			depth = depth - 1
		end
		world.producer.settled = true
		world.lease:cancel()
		helpers.assert_eq(deepest, 1)
		helpers.assert_eq(world.closes, 1)
	end)

	helpers.it("keeps the file when the reader reopens during the closing probe", function()
		local world = World.new()
		local input = World.input()
		world:begin(input)
		world.lease:cancel()
		input.closed = true
		world.producer.settled = true
		world.producer.probe = function() input.closed = false end
		input:notify()
		helpers.assert_eq(world.closes, 0)
		world.producer.probe = nil
		input:ack()
		helpers.assert_eq(world.closes, 1)
	end)

end)

helpers.describe("Archive output abort signals", function()
	helpers.it("signals abort, timer and close once through reentrant cancellations", function()
		local world = World.new()
		local input = World.input()
		world:begin(input)
		local nested = 0
		local function again()
			nested = nested + 1
			if nested < 5 then world.lease:cancel() end
		end
		input.on_abort = again
		world.on_timer_cancel = again
		world.lease:cancel()
		helpers.assert_eq(input.aborts, 1)
		helpers.assert_eq(world.timer_cancels, 1)
		helpers.assert_eq(input.aborted, { world.ticket, world.producer })
	end)

	helpers.it("does not abort a producer that already retired", function()
		local world = World.new()
		local input = World.input()
		world:begin(input)
		world.producer.settled = true
		world.lease:cancel()
		helpers.assert_eq(input.aborts, 0)
	end)
end)

helpers.describe("Archive output attempt settlement", function()
	helpers.it("is false until the stream ended, the child exited and writes are done", function()
		local world = World.new()
		helpers.assert_eq(world.lease:attempt_settled({}), false)
		world.ticket = assert(world.lease:begin())
		helpers.assert_eq(world.lease:attempt_settled(world.ticket), false)
		helpers.assert_eq(world.lease:eof(world.ticket), false)
		local producer = World.producer()
		assert(world.lease:bind(world.ticket, producer))
		assert(world:write("abc"))
		assert(world.lease:eof(world.ticket))
		producer.settled = true
		helpers.assert_eq(world.lease:attempt_settled(world.ticket), false)
		world:ack(1, nil, 3)
		helpers.assert_eq(world.lease:attempt_settled(world.ticket), true)
		helpers.assert_eq(world.lease:attempt_settled({}), false)
	end)

	helpers.it("probes neither owner before the stream ended", function()
		local world = World.new()
		local input = World.input()
		world:begin(input)
		world.producer.settled = true
		input.closed = true
		helpers.assert_eq(world.lease:attempt_settled(world.ticket), false)
		helpers.assert_eq(world.producer.probes, 0)
		helpers.assert_eq(input.probes, 0)
	end)

	helpers.it("probes no child while a write is still pending", function()
		local world = World.new()
		world:begin()
		assert(world:write("abc"))
		world:finish_stream()
		local probes = world.producer.probes
		helpers.assert_eq(world.lease:attempt_settled(world.ticket), false)
		helpers.assert_eq(world.producer.probes, probes)
	end)

	helpers.it("answers nil for a foreign ticket on every ledger question", function()
		local world = World.new()
		helpers.assert_nil(world.lease:write_pending({}))
		helpers.assert_nil(world.lease:base({}))
		helpers.assert_nil(world.lease:bytes({}))
		helpers.assert_nil(world.lease:failure({}))
		world:begin()
		helpers.assert_nil(world.lease:write_pending({}))
		helpers.assert_nil(world.lease:base({}))
		helpers.assert_nil(world.lease:bytes({}))
		helpers.assert_nil(world.lease:failure({}))
		helpers.assert_nil(world.lease:failure(world.ticket))
		helpers.assert_eq(world.lease:write_pending(world.ticket), false)
		assert(world:write("abc"))
		helpers.assert_eq(world.lease:write_pending(world.ticket), true)
	end)
end)
