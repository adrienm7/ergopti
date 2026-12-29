--- tests/unit/updater/engine/check/test_manager_b_schedule.lua

--- ==============================================================================
--- MODULE: Restarted Check Schedule (Linux)
--- DESCRIPTION:
--- A restarted schedule keeps counting from the first start of this run, unless
--- the wall clock stepped behind it, and says what it waits for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local NOW = 1000000

--- A manager on a standalone installation with a settable clock.
local function boot()
	local timer = { HAS_ASYNC = true, delays = {} }
	function timer.after(delay) timer.delays[#timer.delays + 1] = delay; return { armed = true } end
	function timer.cancel() return true end
	local h = Transport.boot({ timer = timer })
	local m = h.manager
	h.now = NOW
	m._now = function() return h.now end
	m.current_version = function() return "v1.0.0" end
	m._resolve_installation = function() return { kind = "standalone" } end
	--- Starts the schedule at a wall-clock time and returns the delay it armed.
	function h.start(at)
		h.now = at
		helpers.assert_eq(m.start_background_checks(), true)
		return timer.delays[#timer.delays]
	end
	return h, m
end

helpers.describe("restarted schedule", function()
	helpers.it("(restart-elapsed) does not serve the boot delay twice", function()
		local h, m = boot()
		helpers.assert_eq(h.start(NOW), m.BOOT_CHECK_DELAY_SEC)
		helpers.assert_true(h.start(NOW + 1000) < m.BOOT_CHECK_DELAY_SEC)
	end)

	helpers.it("(restart-behind) counts again from a clock that stepped back", function()
		local h, m = boot()
		h.start(NOW)
		helpers.assert_eq(h.start(NOW - 100000), m.BOOT_CHECK_DELAY_SEC)
	end)
end)

helpers.describe("schedule announcement", function()
	helpers.it("(announce-wait) says the interval, channel and next evaluation", function()
		local h, m = boot()
		h.start(NOW)
		helpers.assert_true(h.said(string.format("start Background checks every %ds on channel '%s' (next evaluation in %ds, ",
			m.get_check_interval(), m.get_channel(), m.BOOT_CHECK_DELAY_SEC)))
	end)

	helpers.it("(announce-unreadable) says the record is unavailable and looks again later", function()
		local h, m = boot()
		h.storage.read_exact = function() return false end
		helpers.assert_eq(h.start(NOW), m.TIMING.reevaluate_sec)
		helpers.assert_true(h.said(string.format("(next evaluation in %ds, record_unavailable).", m.TIMING.reevaluate_sec)))
	end)
end)
