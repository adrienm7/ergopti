--- tests/unit/diagnostics/engine/test_hid_diagnostic_mailbox_limits.lua

--- ==============================================================================
--- MODULE: HID Diagnostic Mailbox Limits
--- DESCRIPTION:
--- The failure count stays at the largest exact integer, a record queued after
--- a full drain is delivered and a pump firing before its start is
--- acknowledged delivers nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.engine.hid_diagnostic_mailbox"
local LARGEST_EXACT_INTEGER = 9007199254740991

--- Runs body(mailbox, seen) over a scheduler and a sink the case controls.
local function pumped(body)
	local seen = { errors = {} }
	local stubs = { "core.logger.engine.logger", "core.events.timer_scheduler", MODULE }
	helpers.with_stub_scope(stubs, function()
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...)
			if seen.sink_raises then error("sink refused", 0) end
			seen.errors[#seen.errors + 1] = string.format(format, ...)
		end
		package.loaded[stubs[1]] = logger
		package.loaded[stubs[2]] = {
			every = function(_, callback)
				seen.pump = callback
				if seen.fires_while_arming then callback() end
				return {}, true
			end,
			cancel = function() return true end,
		}
		package.loaded[MODULE] = nil
		body(require(MODULE), seen)
	end)
end

--- Sets a private counter of the mailbox, which no test can reach by counting.
local function preload(mailbox, name, value)
	local index = 1
	while true do
		local upvalue = debug.getupvalue(mailbox.status, index)
		assert(upvalue, "no upvalue named " .. name)
		if upvalue == name then
			debug.setupvalue(mailbox.status, index, value)
			return
		end
		index = index + 1
	end
end

local function preview(index)
	return "Preview provider #" .. index .. " raised; static fallback retained (failure content withheld)."
end

helpers.describe("HID mailbox: limits", function()
	helpers.it("keeps the failure count at the largest exact integer", function()
		pumped(function(mailbox, seen)
			mailbox.start()
			preload(mailbox, "_delivery_failures", LARGEST_EXACT_INTEGER)
			seen.sink_raises = true
			mailbox.report_preview_provider_failure(1)
			seen.pump()
			helpers.assert_eq(mailbox.status().delivery_failures, LARGEST_EXACT_INTEGER)
		end)
	end)

	helpers.it("delivers a failure queued after a full drain", function()
		pumped(function(mailbox, seen)
			mailbox.start()
			mailbox.report_preview_provider_failure(1)
			seen.pump()
			mailbox.report_preview_provider_failure(2)
			helpers.assert_eq(mailbox.status().pending, 1)
			seen.pump()
			helpers.assert_eq(seen.errors, { preview(1), preview(2) })
		end)
	end)

	helpers.it("delivers nothing from a pump that fires before the start is acknowledged", function()
		pumped(function(mailbox, seen)
			seen.fires_while_arming = true
			mailbox.report_preview_provider_failure(1)
			helpers.assert_eq(mailbox.start(), true)
			helpers.assert_eq(seen.errors, {})
			helpers.assert_eq(mailbox.status().pending, 1)
		end)
	end)
end)
