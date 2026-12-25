--- tests/unit/onboarding/test_accessibility_monitor.lua

--- ==============================================================================
--- MODULE: Accessibility Monitor Tests
--- DESCRIPTION:
--- The permission can be refused, granted a week later, or removed while the app
--- runs. These check that each change moves the event tap gate once, that a
--- grant the running reset can still revoke does not count, and that an
--- unreadable state changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A started monitor over a recorded gate.
--- @param trusted boolean|nil Permission at start.
--- @param open boolean Gate at start.
--- @return table h { trusted, log, tick, monitor, may_open }
local function harness(trusted, open)
	local h = { trusted = trusted, log = {}, may_open = true, armed = true }
	local function note(text) h.log[#h.log + 1] = text end
	h.monitor = helpers.load_with_stubs("onboarding.engine.accessibility_monitor")
	h.monitor._reset_for_test()
	h.opts = {
		permission = { is_trusted = function() return h.trusted, "unreadable" end },
		gate = {
			is_open = function() return open end,
			open = function() open = true; note("open") end,
			close = function() open = false; note("close") end,
			retry_refused = function() note("retry") end,
		},
		poll_seconds = 1,
		every = function(seconds, fn) h.seconds, h.tick = seconds, fn; return {}, h.armed end,
		may_open = function() return h.may_open end,
		before_open = function() note("before") end,
		after_open = function() note("after") end,
		after_removal = function() note("removed") end,
	}
	return h
end

helpers.describe("accessibility monitor (boot-without-accessibility)", function()
	helpers.it("opens the gate once, whenever the grant comes", function()
		local h = harness(false, false)
		helpers.assert_eq(h.monitor.start(h.opts), true)
		for _ = 1, 700 do h.tick() end
		helpers.assert_eq(#h.log, 0, "a refusal is waited out without a word")
		h.trusted = true
		h.tick()
		helpers.assert_eq(table.concat(h.log, ","), "before,open,after")
		h.tick()
		helpers.assert_eq(table.concat(h.log, ","), "before,open,after,retry")
	end)

	helpers.it("waits while the grant can still be revoked by the running reset", function()
		local h = harness(true, false)
		h.may_open = false
		h.monitor.start(h.opts)
		h.tick()
		helpers.assert_eq(#h.log, 0)
		h.may_open = true
		h.monitor.check()
		helpers.assert_eq(h.log[2], "open")
	end)

	helpers.it("closes the gate when the permission is removed, and opens it again", function()
		local h = harness(true, true)
		h.monitor.start(h.opts)
		h.trusted = false
		h.tick(); h.tick()
		helpers.assert_eq(table.concat(h.log, ","), "close,removed", "the user is told once")
		h.trusted = true
		h.tick()
		helpers.assert_eq(table.concat(h.log, ","), "close,removed,before,open,after")
	end)

	helpers.it("changes nothing while the state is unreadable", function()
		local h = harness(nil, true)
		h.monitor.start(h.opts)
		h.tick(); h.tick()
		helpers.assert_eq(#h.log, 0)
	end)

	helpers.it("reports a timer that did not arm, and refuses a second monitor", function()
		local h = harness(true, true)
		h.armed = false
		helpers.assert_eq((h.monitor.start(h.opts)), false)
		h.armed = true
		helpers.assert_eq(h.monitor.start(h.opts), true)
		helpers.assert_eq((h.monitor.start(h.opts)), false)
	end)
end)
