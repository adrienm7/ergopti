--- tests/unit/diagnostics/engine/test_hid_diagnostic_mailbox_pump.lua

--- ==============================================================================
--- MODULE: HID Diagnostic Mailbox Pump Fences
--- DESCRIPTION:
--- A pump callback queued before a stop or a restart stays inert, a sink that
--- re-enters the mailbox gets no second delivery, one coalesced failure is
--- still summed up and each refused cancel names the operation that asked.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.engine.hid_diagnostic_mailbox"

--- Runs body(mailbox, seen) over a scheduler whose answers the case sets.
local function pumped(body)
	local seen = { errors = {}, pumps = {}, every = nil, cancel = true }
	local stubs = { "core.logger.engine.logger", "core.events.timer_scheduler", MODULE }
	helpers.with_stub_scope(stubs, function()
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...)
			local line = string.format(format, ...)
			seen.errors[#seen.errors + 1] = line
			if seen.on_error then seen.on_error(line) end
		end
		package.loaded[stubs[1]] = logger
		package.loaded[stubs[2]] = {
			every = function(_, callback)
				seen.pumps[#seen.pumps + 1] = callback
				if seen.every then return seen.every() end
				return {}, true
			end,
			cancel = function()
				if seen.cancel == "raise" then error("no timer", 0) end
				return seen.cancel
			end,
		}
		package.loaded[MODULE] = nil
		body(require(MODULE), seen)
	end)
end

local function refused(reason, answer)
	return "HID diagnostic pump " .. reason .. " did not commit; exact handle retained for retry — " .. answer .. "."
end

helpers.describe("HID mailbox: a callback from an earlier pump", function()
	helpers.it("delivers nothing after a stop whose cancel was refused", function()
		pumped(function(mailbox, seen)
			mailbox.start()
			seen.cancel = false
			helpers.assert_eq(mailbox.stop(), false)
			mailbox.report_preview_provider_failure(1)
			seen.pumps[1]()
			helpers.assert_eq(mailbox.status().pending, 1)
			helpers.assert_eq(seen.errors, { refused("cancellation", "false") })
		end)
	end)

	helpers.it("cleans the retained timer before a restart and keeps the old callback inert", function()
		pumped(function(mailbox, seen)
			mailbox.start()
			seen.cancel = false
			mailbox.stop()
			helpers.assert_eq(mailbox.start(), false)
			helpers.assert_eq(seen.errors[2], refused("pre-start cleanup", "false"))
			helpers.assert_eq(seen.errors[3], "HID diagnostic pump cannot start while prior timer cleanup is pending.")
			seen.cancel = true
			helpers.assert_eq(mailbox.start(), true)
			mailbox.report_preview_provider_failure(1)
			seen.pumps[1]()
			helpers.assert_eq(mailbox.status().pending, 1)
			seen.pumps[2]()
			helpers.assert_eq(mailbox.status().pending, 0)
		end)
	end)

	helpers.it("keeps the callback of a rolled back start inert and names the rollback", function()
		pumped(function(mailbox, seen)
			seen.every = function() return {}, false end
			seen.cancel = "raise"
			helpers.assert_eq(mailbox.start(), false)
			helpers.assert_eq(seen.errors[1], refused("startup rollback", "no timer"))
			mailbox.report_preview_provider_failure(1)
			seen.pumps[1]()
			helpers.assert_eq(mailbox.status().pending, 1)
			helpers.assert_eq(mailbox.is_running(), true)
		end)
	end)

	helpers.it("retains nothing from a scheduler that hands back no timer", function()
		pumped(function(mailbox, seen)
			for _, case in ipairs({ function() return "timer", true end, function() error("refused", 0) end }) do
				seen.every = case
				helpers.assert_eq(mailbox.start(), false)
				helpers.assert_eq(mailbox.is_running(), false)
			end
		end)
	end)
end)

helpers.describe("HID mailbox: delivery edges", function()
	helpers.it("delivers once when the sink re-enters the mailbox", function()
		pumped(function(mailbox, seen)
			mailbox.start()
			mailbox.report_preview_provider_failure(4)
			local reentered = 0
			seen.on_error = function()
				reentered = reentered + 1
				if reentered == 1 then mailbox.stop() end
			end
			seen.pumps[1]()
			helpers.assert_eq(#seen.errors, 2)
			helpers.assert_eq(seen.errors[2], "HID diagnostic pump stop retained pending records after a sink failure.")
		end)
	end)

	helpers.it("sums up a single coalesced failure of either kind", function()
		for _, report in ipairs({ "report_preview_provider_failure", "report_resolver_failure" }) do
			pumped(function(mailbox, seen)
				mailbox.start()
				for _ = 1, mailbox.DEFAULT_STATE.capacity + 1 do mailbox[report](1) end
				seen.pumps[1]()
				local summary = seen.errors[#seen.errors]
				local preview = report == "report_preview_provider_failure" and 1 or 0
				helpers.assert_eq(summary, "HID diagnostic mailbox reached its 64-record bound; " .. preview
					.. " preview-provider and " .. (1 - preview) .. " resolver failure(s) were coalesced without content.")
			end)
		end
	end)
end)
