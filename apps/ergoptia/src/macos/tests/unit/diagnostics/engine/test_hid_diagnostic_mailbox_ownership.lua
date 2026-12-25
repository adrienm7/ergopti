--- tests/unit/diagnostics/engine/test_hid_diagnostic_mailbox_ownership.lua

--- ==============================================================================
--- MODULE: HID Diagnostic Mailbox Timer Ownership
--- DESCRIPTION:
--- The mailbox owns a timer only when the scheduler hands one back, says so when
--- it cannot arm one, and never lets a late cancel answer disown a successor.
--- ==============================================================================

local helpers = require("tests.helpers")

local STUBS = {
	"core.logger.engine.logger",
	"core.events.timer_scheduler",
	"diagnostics.engine.hid_diagnostic_mailbox",
}

--- Runs body(mailbox, seen) over a scheduler whose two answers the case sets.
local function owned(body)
	local seen = { errors = {}, armed = {}, cancelled = {}, cancel = true }
	helpers.with_stub_scope(STUBS, function()
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...)
			seen.errors[#seen.errors + 1] = string.format(format, ...)
		end
		package.loaded[STUBS[1]] = logger
		package.loaded[STUBS[2]] = {
			every = function(_, callback)
				if seen.every then return seen.every() end
				local timer = { pump = callback }
				seen.armed[#seen.armed + 1] = timer
				return timer, true
			end,
			cancel = function(timer)
				seen.cancelled[#seen.cancelled + 1] = timer
				if seen.on_cancel then
					local hook = seen.on_cancel
					seen.on_cancel = nil
					hook()
				end
				return seen.cancel
			end,
		}
		package.loaded[STUBS[3]] = nil
		body(require(STUBS[3]), seen)
	end)
end

helpers.describe("HID mailbox: what it owns", function()
	local unusable = {
		["a scheduler that raises"] = function() error("refused", 0) end,
		["a committed answer without a timer"] = function() return "timer", true end,
	}
	for name, every in pairs(unusable) do
		helpers.it("keeps nothing from " .. name .. " and says so", function()
			owned(function(mailbox, seen)
				seen.every, seen.cancel = every, false
				helpers.assert_eq(mailbox.start(), false)
				helpers.assert_eq(mailbox.is_running(), false)
				helpers.assert_eq(seen.cancelled, {})
				helpers.assert_eq(seen.errors,
					{ "HID diagnostic pump could not be armed; key capture must remain stopped." })
				seen.every = nil
				helpers.assert_eq(mailbox.start(), true)
			end)
		end)
	end

	helpers.it("keeps the successor armed while its predecessor was being cancelled", function()
		owned(function(mailbox, seen)
			mailbox.start()
			seen.on_cancel = function() mailbox.start() end
			helpers.assert_eq(mailbox.stop(), true)
			helpers.assert_eq(#seen.armed, 2)
			helpers.assert_eq(mailbox.is_running(), true)
			mailbox.report_preview_provider_failure(1)
			seen.armed[2].pump()
			helpers.assert_eq(mailbox.status().pending, 0)
		end)
	end)
end)
