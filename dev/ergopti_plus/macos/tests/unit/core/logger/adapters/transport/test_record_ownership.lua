--- tests/unit/core/logger/adapters/transport/test_record_ownership.lua

--- ==============================================================================
--- MODULE: Log Transport Record Ownership
--- DESCRIPTION:
--- How far one tick prepares the queue, who receives the lines a full queue
--- refused, and that a line already delivered is no longer kept.
---
--- WHY:
--- The pump shares the thread that types. A tick that prepares more than it sends
--- delays a key, and a queue that keeps what it delivered grows for the whole
--- session.
--- ==============================================================================

local helpers = require("tests.helpers")
local Driver = require("tests.support.core.logger.transport_driver")

local with_transport, tick = Driver.with_transport, Driver.tick
local CAPACITY = 8192
local EXHAUSTED = "asynchronous logger queue capacity was exhausted"

--- Restarts the session of a context with other options.
local function restart(context, options)
	context.transport.stop()
	context.options.session = "other-session"
	for name, value in pairs(options) do context.options[name] = value or nil end
	helpers.assert_eq(context:start(), true)
	context.ack_as = function(self, sequence) self:ack(sequence, { session = "other-session" }) end
end

--- Fills the queue with lines it may not refuse, then has it refuse one more.
local function overflow(context)
	for _ = 1, CAPACITY do context.transport.enqueue("w", "warn") end
	return select(3, context.transport.enqueue("refused", "error"))
end

helpers.describe("log transport: the preparation of one tick", function()
	helpers.it("goes no further than the batch it sends", function()
		with_transport(nil, function(context)
			local prepared = {}
			restart(context, { prepare_line = function(line) prepared[#prepared + 1] = line; return line end })
			for index = 1, 3 do context.transport.enqueue("line " .. index, "info") end
			tick(context)
			tick(context)
			helpers.assert_eq(prepared, { "line 1" })
			context:ack_as(1)
			tick(context)
			helpers.assert_eq(prepared, { "line 1", "line 2" })
		end)
	end)

	helpers.it("asks once for an error window text that cannot be read", function()
		with_transport(nil, function(context)
			local asked = 0
			local broken = setmetatable({}, { __tostring = function() asked = asked + 1; error("no text") end })
			context.transport.enqueue("line", "error").notification = { module_name = broken, message = "m" }
			tick(context)
			helpers.assert_eq(asked, 1)
		end)
	end)

	helpers.it("asks once for a line whose preparation is refused", function()
		with_transport(nil, function(context)
			local asked = 0
			restart(context, { prepare_line = function() asked = asked + 1 end })
			context.transport.enqueue("line", "info")
			tick(context)
			helpers.assert_eq({ asked, context.state.failures }, { 1, { "log privacy preparation refused" } })
		end)
	end)
end)

helpers.describe("log transport: a line that left the queue", function()
	helpers.it("is no longer kept once delivered", function()
		with_transport(nil, function(context)
			local kept = setmetatable({}, { __mode = "v" })
			kept[1] = context.transport.enqueue("one", "info")
			context.transport.enqueue("two", "info")
			tick(context)
			context:ack(1)
			collectgarbage()
			helpers.assert_eq({ kept[1], context.transport.status().queued }, { nil, 1 })
		end)
	end)

	helpers.it("needs no observer", function()
		with_transport(nil, function(context)
			restart(context, { on_delivered = false })
			context.transport.enqueue("one", "info")
			tick(context)
			context:ack_as(1)
			helpers.assert_eq({ context.transport.status().queued, context.transport.status().last_error }, { 0, nil })
		end)
	end)
end)

helpers.describe("log transport: a line a full queue refused", function()
	helpers.it("needs no observer either, and is not kept after its tick", function()
		with_transport(nil, function(context)
			restart(context, { on_rejected = false })
			local kept = setmetatable({}, { __mode = "v" })
			kept[1] = overflow(context)
			context.transport.enqueue("refused too", "error")
			tick(context)
			collectgarbage()
			local status = context.transport.status()
			helpers.assert_eq({ kept[1], status.rejected_error_fallback_queued, status.last_error }, { nil, 0, EXHAUSTED })
		end)
	end)

	helpers.it("names itself when its observer refuses it", function()
		with_transport(nil, function(context)
			restart(context, { on_rejected = function() return false, "no window" end })
			overflow(context)
			tick(context)
			helpers.assert_eq(context.transport.status().last_error:match("^[^\n]*"), "rejected-record callback failed: no window")
		end)
	end)
end)

helpers.describe("log transport: the figures of a new session", function()
	helpers.it("start from nothing after a stall that shed and refused lines", function()
		with_transport({ batch_records = 64 }, function(context)
			local transport, sequence = context.transport, 0
			for _ = 1, 1024 do transport.enqueue("i", "info") end
			tick(context)
			tick(context, 1)
			helpers.assert_eq(transport.enqueue("d", "debug"), false)
			for _ = 1025, CAPACITY do transport.enqueue("w", "warn") end
			for _ = 1, 65 do transport.enqueue("e", "error") end
			local function figures()
				local status = transport.status()
				return { status.rejected_error_fallback_overflow, status.stall_shed_total, status.stalls_recovered }
			end
			helpers.assert_eq(figures(), { 1, 1, 0 })
			while sequence < CAPACITY do
				sequence = sequence + 64
				context:ack(sequence)
				tick(context)
			end
			helpers.assert_eq(figures(), { 1, 1, 1 })
			restart(context, {})
			helpers.assert_eq(figures(), { 0, 0, 0 })
		end)
	end)
end)

return true
