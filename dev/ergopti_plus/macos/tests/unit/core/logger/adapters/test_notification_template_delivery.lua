--- tests/unit/core/logger/adapters/test_notification_template_delivery.lua

--- ==============================================================================
--- MODULE: Error Notification Template Delivery Tests
--- DESCRIPTION:
--- Once the native worker owned the log, the transport rebuilt each ERROR's
--- notification with its module and message only. The error window then read the
--- template as "nil": every error of a module looked like the same one, so the
--- second was hidden, and a Karabiner lease failure that recovers by itself was
--- never recognized and opened a window. The synchronous path, the only one a
--- test covered, always passed the template.
--- ==============================================================================

local helpers = require("tests.helpers")
local AsyncFixture = require("tests.support.core.logger_async_sink_fixture")
local TransportFixture = require("tests.support.log_transport_fixture")

helpers.describe("error notification template (notification-template-transport)", function()
	helpers.it("hands the error window the template of each error after its native ACK", function()
		AsyncFixture.with_fixture(function(fixture)
			local shown = {}
			fixture.Logger.set_error_notification_handler(function(...)
				shown[#shown + 1] = { ... }
				return true
			end)
			fixture.Logger.error("karabiner.lease", "Karabiner lease %s failed: %s", 7, "PONG timed out")
			fixture.Logger.error("karabiner.lease", "Plain é failure")
			fixture.deliver_next()
			fixture.deliver_next()
			helpers.assert_eq(shown, {
				{ "karabiner.lease", "Karabiner lease 7 failed: PONG timed out", "Karabiner lease %s failed: %s" },
				{ "karabiner.lease", "Plain é failure", "Plain é failure" },
			})
		end)
	end)

	helpers.it("delivers each notification field whole, empty or longer than one fragment", function()
		TransportFixture.with_fixture(function()
			for _, notification in ipairs({
				{ module_name = "", message = "", template = "" },
				{ module_name = "m", message = string.rep("a", 7999) .. "é" .. string.rep("b", 9000), template = "%s" },
				{ module_name = "m", message = "x", template = string.rep("t", 8001) },
				{ module_name = "m", message = "no template" },
				{ module_name = 5, message = true, template = 7.5 },
			}) do
				local context = TransportFixture.new_context()
				TransportFixture.configure(context)
				context.transport.enqueue("2026-01-02 line", "error").notification = notification
				context.state.pump()
				context:ack(1)
				local expected = {}
				for name, value in pairs(notification) do expected[name] = tostring(value) end
				helpers.assert_eq(context.state.delivered[1].notification, expected)
				helpers.assert_eq(context.state.failures, {})
			end
		end)
	end)
end)

helpers.describe("error notification preparation", function()
	helpers.it("spends no scan budget on a template equal to its message, and still delivers it", function()
		TransportFixture.with_fixture(function()
			local message = string.rep("m", 25000)
			for _, case in ipairs({
				-- The line and the message take 50000 of the tick's 65536 bytes.
				{ template = message, ticks = 1 },
				{ template = string.rep("t", 25000), ticks = 2 },
			}) do
				local context = TransportFixture.new_context({ batch_records = 64 })
				TransportFixture.configure(context)
				context.transport.enqueue(message, "error").notification =
					{ module_name = "m", message = message, template = case.template }
				local ticks = 0
				repeat
					ticks = ticks + 1
					context.state.pump()
				until #context.state.sends > 1 or ticks == 5
				helpers.assert_eq(ticks, case.ticks)
				context:ack(context.state.sends[2].tag)
				local delivered = context.state.delivered[#context.state.delivered].notification
				helpers.assert_eq({ delivered.message == message, delivered.template == case.template }, { true, true })
			end
		end)
	end)

	helpers.it("reports a field that cannot become text without publishing the line", function()
		TransportFixture.with_fixture(function()
			local broken = setmetatable({}, { __tostring = function() error("no text") end })
			for _, field in ipairs({ "module_name", "message", "template" }) do
				local context = TransportFixture.new_context()
				TransportFixture.configure(context)
				local notification = { module_name = "m", message = "x", template = "x" }
				notification[field] = broken
				context.transport.enqueue("line", "error").notification = notification
				context.state.pump()
				helpers.assert_eq(context.state.failures, { "notification text conversion failed" }, field)
				helpers.assert_eq(#context.state.sends, 1, "only the configure datagram left")
				helpers.assert_eq(context.transport.status().queued, 1)
			end
		end)
	end)
end)

return true
