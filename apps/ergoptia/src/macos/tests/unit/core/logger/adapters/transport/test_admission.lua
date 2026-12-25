--- tests/unit/core/logger/adapters/transport/test_admission.lua

--- ==============================================================================
--- MODULE: Log Transport Admission Tests
--- DESCRIPTION:
--- What each queue bound admits, sheds or refuses, and what a refused line is
--- answered: a bound one line off loses the warning that explains an outage.
--- ==============================================================================

local helpers = require("tests.helpers")
local Driver = require("tests.support.core.logger.transport_driver")

local with_transport, tick, run_until = Driver.with_transport, Driver.tick, Driver.run_until

helpers.describe("log transport admission", function()
	helpers.it("answers a refused line with its reason", function()
		with_transport(nil, function(context)
			local transport = context.transport
			for _, case in ipairs({
				{ "", "info", "line must be a non-empty string" }, { 5, "info", "line must be a non-empty string" },
				{ "x", "", "variant must be a non-empty string" }, { "x", 5, "variant must be a non-empty string" },
				{ "x", "fatal", "variant is not canonical" },
			}) do
				helpers.assert_eq({ transport.enqueue(case[1], case[2]) }, { nil, case[3] })
			end
			helpers.assert_eq(transport.status().queued, 0)
			helpers.assert_eq(transport.stop(), true)
			helpers.assert_eq({ transport.enqueue("x", "info") }, { nil, "asynchronous logger transport is not accepting" })
		end)
	end)

	helpers.it("admits the eight variants, marks the critical ones and stamps the day", function()
		with_transport(nil, function(context)
			local original = os.date
			os.date = function(format) return "date " .. format end
			local ok, err = pcall(function()
				for _, case in ipairs({
					{ "debug", false }, { "trace", false }, { "done", false }, { "info", false }, { "START", false },
					{ "success", false }, { "warn", true }, { "Error", true },
				}) do
					helpers.assert_eq({ context.transport.enqueue("x", case[1]) }, { {
						line = "x", variant = case[1]:lower(), critical = case[2], enqueue_calendar_date = "date %Y-%m-%d",
					} })
				end
			end)
			os.date = original
			if not ok then error(err, 0) end
			helpers.assert_eq(context.transport.status().queued, 8)
		end)
	end)

	helpers.it("admits a line of 65536 bytes and counts each longer one", function()
		with_transport(nil, function(context)
			local transport = context.transport
			helpers.assert_eq(type(transport.enqueue(string.rep("x", 65536), "info")), "table")
			local refusal = "asynchronous logger record exceeds the 65536 bytes admission ceiling"
			for _, variant in ipairs({ "info", "error", "error", "warn" }) do
				helpers.assert_eq({ transport.enqueue(string.rep("x", 65537), variant) }, { nil, refusal })
			end
			local status = transport.status()
			helpers.assert_eq({ status.dropped_total, status.dropped_critical, status.dropped_noncritical }, { 4, 3, 1 })
			helpers.assert_eq(status.dropped_by_variant, { info = 1, error = 2, warn = 1 })
			helpers.assert_eq({ status.queued, status.rejected_error_fallback_queued, status.last_error }, { 1, 0, refusal })
			status.dropped_by_variant.info = 9
			helpers.assert_eq(transport.status().dropped_by_variant.info, 1, "a caller reads a copy")
		end)
	end)
end)

helpers.describe("log transport queue bounds", function()
	helpers.it("bounds ordinary lines at 7168, all lines at 8192 and refused errors at 64", function()
		with_transport({ batch_records = 64 }, function(context)
			local transport, refusal = context.transport, "asynchronous logger queue capacity was exhausted"
			local function admitted(variant, attempts)
				local total = 0
				for _ = 1, attempts do if transport.enqueue("x", variant) then total = total + 1 end end
				return total
			end
			helpers.assert_eq(admitted("info", 7170), 7168)
			helpers.assert_eq(admitted("warn", 1025), 1024)
			for index = 1, 66 do
				local record, detail, rejected = transport.enqueue("lost " .. index, "error")
				helpers.assert_eq({ record, detail }, { nil, refusal })
				helpers.assert_eq(rejected, index <= 64
					and { line = "lost " .. index, variant = "error", critical = true, rejected = true } or nil)
			end
			local status = transport.status()
			helpers.assert_eq({ status.queued, status.dropped_total, status.dropped_critical, status.dropped_noncritical,
				status.rejected_error_fallback_queued, status.rejected_error_fallback_overflow },
				{ 8192, 69, 67, 2, 64, 2 })
			helpers.assert_eq(status.dropped_by_variant, { info = 2, warn = 1, error = 66 })

			-- Refused errors leave eight per tick, oldest first, before the queue moves.
			tick(context)
			helpers.assert_eq(#context.state.rejected, 8)
			helpers.assert_eq({ context.state.rejected[1].line, context.state.rejected[8].line }, { "lost 1", "lost 8" })
			context:ack(64)
			helpers.assert_eq(admitted("info", 65), 64, "each acknowledged ordinary line frees one place")
			for _ = 1, 9 do tick(context) end
			helpers.assert_eq({ #context.state.rejected, context.state.rejected[64].line }, { 64, "lost 64" })
			helpers.assert_eq(transport.status().rejected_error_fallback_queued, 0)
		end)
	end)

	helpers.it("frees no ordinary place for an acknowledged warning", function()
		with_transport(nil, function(context)
			context.transport.enqueue("critical", "warn")
			for _ = 1, 7168 do context.transport.enqueue("x", "info") end
			tick(context)
			context:ack(1)
			helpers.assert_nil((context.transport.enqueue("x", "info")))
			tick(context)
			context:ack(2)
			helpers.assert_eq(type((context.transport.enqueue("x", "info"))), "table")
		end)
	end)
end)

helpers.describe("log transport shedding", function()
	helpers.it("sheds low-importance lines from the 1025th while stalled, and only then", function()
		with_transport({ batch_records = 1 }, function(context)
			local transport = context.transport
			for _ = 1, 1025 do transport.enqueue("x", "debug") end
			tick(context)
			helpers.assert_eq(transport.status().stalled, false)
			helpers.assert_eq(type(transport.enqueue("x", "debug")), "table", "a worker that keeps up sheds nothing")
			run_until(context, 0.5)
			helpers.assert_eq(transport.status().stalled, true)
			for _, variant in ipairs({ "debug", "trace", "done" }) do
				helpers.assert_eq({ transport.enqueue("x", variant) },
					{ false, "native logger is stalled; low-importance record shed" })
			end
			helpers.assert_eq({ transport.status().stall_shed, transport.status().stall_shed_total }, { 3, 3 })
			context:ack(1)
			helpers.assert_eq({ transport.status().stalled, transport.status().stall_shed,
				transport.status().stall_shed_total, transport.status().stalls_recovered }, { false, 0, 3, 1 })
			tick(context)
			helpers.assert_eq(context.state.recoveries, { { stalled_ms = 500, shed = 3 } })
			-- 1024 lines are left once the second one is acknowledged: the bound itself.
			context:ack(2)
			tick(context)
			run_until(context, 2)
			helpers.assert_eq({ transport.status().stalled, transport.status().queued }, { true, 1024 })
			helpers.assert_eq((transport.enqueue("x", "debug")), false)
			context:ack(3)
			tick(context)
			run_until(context, 4)
			helpers.assert_eq({ transport.status().stalled, transport.status().queued }, { true, 1023 })
			helpers.assert_eq(type((transport.enqueue("x", "debug"))), "table")
			helpers.assert_eq((transport.enqueue("x", "debug")), false)
		end)
	end)
end)

return true
