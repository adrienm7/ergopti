--- _shared/tests/lua/keyboard/tap_hold_copy_report_contract.lua

--- ==============================================================================
--- MODULE: Copy Check Report and Ports Contract
--- DESCRIPTION:
--- What the copy check refuses, the outcome names the drivers read, the log
--- line and the warning of each outcome, and what a stop or a newer copy does
--- with the timer it replaces.
--- ==============================================================================

local CopyCheck = require("tap_hold.engine.copy_check")

local M = {}

--- A checker whose timers are fired by hand.
local function world(over)
	local w = { counter = 1, timers = {}, cancelled = {}, reports = {}, sends = 0 }
	local ports = {
		verify_ms = 100,
		read_counter = function() return w.counter end,
		send_copy = function() w.sends = w.sends + 1 return true end,
		after = function(_, fn)
			w.timers[#w.timers + 1] = fn
			return #w.timers
		end,
		cancel = function(handle) w.cancelled[#w.cancelled + 1] = handle end,
		report = function(outcome, detail) w.reports[#w.reports + 1] = { outcome, detail } end,
	}
	for name, value in pairs(over or {}) do ports[name] = value end
	w.ports = ports
	w.checker = CopyCheck.new(ports)
	return w
end

local function refused(helpers, call, message)
	local ok, err = pcall(call)
	helpers.assert_true(not ok and tostring(err):find(message, 1, true) ~= nil, tostring(err))
end

local function port_cases(helpers)
	helpers.it("names each outcome the drivers read", function()
		helpers.assert_eq({ CopyCheck.COPIED, CopyCheck.COPIED_ON_RETRY, CopyCheck.NOT_COPIED, CopyCheck.RETRY_REFUSED,
			CopyCheck.COUNTER_UNREADABLE, CopyCheck.TIMER_REFUSED, CopyCheck.SUPERSEDED, CopyCheck.CONTEXT_CHANGED },
			{ "copied", "copied_on_retry", "not_copied", "retry_refused", "counter_unreadable", "timer_refused",
				"superseded", "context_changed" })
	end)

	helpers.it("refuses ports it cannot use, saying which", function()
		refused(helpers, function() CopyCheck.new(nil) end, "copy_check.new: ports must be a table")
		for _, name in ipairs({ "read_counter", "send_copy", "after", "report" }) do
			refused(helpers, function() world({ [name] = 1 }) end, "copy_check.new: port '" .. name .. "' must be a function")
		end
		refused(helpers, function() world({ cancel = 1 }) end, "copy_check.new: cancel must be a function")
		for _, value in ipairs({ 0, -1, "100" }) do
			refused(helpers, function() world({ verify_ms = value }) end, "copy_check.new: verify_ms must be a positive number")
		end
		helpers.assert_true(world({ verify_ms = 0.5 }).checker ~= nil)
		refused(helpers, function() world().checker:start(1, "s", 1) end, "copy_check.start: invalid retry guard")
	end)

	helpers.it("works without a cancel port", function()
		local w = { reports = {} }
		local timers = {}
		local checker = CopyCheck.new({ verify_ms = 100, read_counter = function() return 1 end,
			send_copy = function() return true end, after = function(_, fn) timers[#timers + 1] = fn return 1 end,
			report = function(outcome) w.reports[#w.reports + 1] = outcome end })
		checker:start(1, "a"); checker:start(1, "b"); checker:stop()
		helpers.assert_eq(w.reports, { CopyCheck.SUPERSEDED })
	end)
end

local function timer_cases(helpers)
	helpers.it("cancels the timer of the check a newer copy or a stop replaces", function()
		local w = world()
		w.checker:start(1, "first")
		w.checker:start(1, "second")
		helpers.assert_eq(w.cancelled, { 1 })
		helpers.assert_eq(w.reports[1], { CopyCheck.SUPERSEDED, { source = "first", attempts = 1, waited_ms = 0 } })
		w.checker:stop()
		helpers.assert_eq(w.cancelled, { 1, 2 })
		helpers.assert_eq(w.checker:is_pending(), false)
		w.checker:stop()
		helpers.assert_eq(w.cancelled, { 1, 2 }, "nothing left to cancel")
		w.timers[2]()
		helpers.assert_eq(#w.reports, 1, "a timer that fires after the stop says nothing")
	end)

	helpers.it("cancels no timer once it has fired", function()
		local w = world()
		w.checker:start(1, "a")
		w.ports.send_copy = function() w.checker:stop() return true end
		w.timers[1]()
		helpers.assert_eq(w.cancelled, {})
		local v = world({ send_copy = function() return true end })
		v.checker:start(1, "a")
		v.ports.read_counter = function() v.checker:start(1, "b") return 1 end
		v.timers[1]()
		helpers.assert_eq(v.cancelled, {}, "the fired timer is no longer the check's")
	end)

	helpers.it("never lets the timer of an abandoned check act on a later one", function()
		local w = world()
		w.checker:start(1, "a")
		w.checker:stop()
		w.checker:start(1, "b")
		w.timers[1]()
		helpers.assert_eq({ w.sends, #w.reports, w.checker:is_pending() }, { 0, 0, true })
	end)

	helpers.it("leaves nothing waiting when a newer copy cannot be checked", function()
		local w = world()
		w.checker:start(1, "a")
		helpers.assert_eq(w.checker:start(nil, "b"), false)
		helpers.assert_eq(w.checker:is_pending(), false)
	end)

	helpers.it("does not start a check its own report stopped", function()
		local w
		w = world({ report = function(outcome) if outcome == CopyCheck.SUPERSEDED then w.checker:stop() end end })
		w.checker:start(1, "a")
		helpers.assert_eq(w.checker:start(1, "b"), false)
		helpers.assert_eq({ w.checker:is_pending(), #w.timers }, { false, 1 })
	end)

	helpers.it("asks to cancel no timer for a check whose timer is running", function()
		local asked = 0
		local w
		w = world({ cancel = function() asked = asked + 1 end,
			read_counter = function() w.checker:start(1, "b") return 1 end })
		w.checker:start(1, "a")
		w.timers[1]()
		helpers.assert_eq(asked, 0)
	end)
end

local function refused_timer_cases(helpers)
	helpers.it("tells of a counter it cannot read at the start", function()
		local w = world()
		helpers.assert_eq(w.checker:start(nil, 7), false)
		helpers.assert_eq(w.reports, { { CopyCheck.COUNTER_UNREADABLE, { source = "7", attempts = 1, waited_ms = 0 } } })
		helpers.assert_eq(w.checker:is_pending(), false)
	end)

	helpers.it("says a timer the port refused was refused", function()
		for _, handle in ipairs({ "none", false }) do
			local w = world({ after = function() if handle == "none" then return nil end return false end })
			helpers.assert_eq(w.checker:start(1, "a"), false)
			helpers.assert_eq(w.reports[1][1], CopyCheck.TIMER_REFUSED)
			helpers.assert_eq({ w.cancelled, w.checker:is_pending() }, { {}, false })
		end
	end)

	helpers.it("cancels only a timer a replaced check did get", function()
		for _, case in ipairs({ { handle = 9, cancels = { 9 } }, { handle = false, cancels = {} }, { cancels = {} },
			{ handle = 9, raise = true, cancels = {} } }) do
			local w
			w = world({ after = function()
				w.checker:stop()
				if case.raise then error("refused") end
				return case.handle
			end })
			helpers.assert_eq(w.checker:start(1, "a"), false)
			helpers.assert_eq(w.cancelled, case.cancels)
			helpers.assert_eq(w.reports, {})
		end
	end)

	helpers.it("retries once when its guard still holds, and measures the next wait from there", function()
		local w = world()
		w.checker:start(1, "a", function() return true end)
		w.timers[1]()
		helpers.assert_eq(w.sends, 1)
		w.timers[2]()
		helpers.assert_eq(w.reports, { { CopyCheck.NOT_COPIED, { source = "a", attempts = 2, waited_ms = 200 } } })
		local other = world()
		other.checker:start(5, "b")
		other.timers[1]()
		helpers.assert_eq(other.reports[1][1], CopyCheck.COPIED, "a counter that differs has moved")
		local retried = world()
		retried.checker:start(1, "c")
		retried.counter = 1
		retried.timers[1]()
		retried.counter = 2
		retried.timers[2]()
		helpers.assert_eq(retried.reports[1][1], CopyCheck.COPIED_ON_RETRY)
	end)
end

--- Runs a refused retry whose guard answers `later` the second time.
local function refused_retry(later)
	local answers, w = 0, nil
	w = world({ send_copy = function() return false end })
	w.checker:start(1, "a", function()
		answers = answers + 1
		if answers == 1 then return true end
		return later(w)
	end)
	w.timers[1]()
	return w
end

local function retry_cases(helpers)
	helpers.it("asks its guard again when the retry is refused", function()
		local kept = refused_retry(function() return true end)
		helpers.assert_eq(kept.reports[1][1], CopyCheck.RETRY_REFUSED)
		for _, later in ipairs({ function() return false end, function() return "yes" end, function() error("gone") end }) do
			local w = refused_retry(later)
			helpers.assert_eq(w.reports[1][1], CopyCheck.CONTEXT_CHANGED)
			helpers.assert_eq(#w.reports, 1)
		end
		local replaced = refused_retry(function(w) w.checker:stop() return false end)
		helpers.assert_eq(replaced.reports, {}, "a check replaced meanwhile says nothing")
	end)

	helpers.it("takes only true from its guard", function()
		local w = world()
		w.checker:start(1, "a", function() return 1 end)
		w.timers[1]()
		helpers.assert_eq({ w.sends, w.reports[1][1] }, { 0, CopyCheck.CONTEXT_CHANGED })
	end)
end

--- The log lines and warnings of one outcome.
local function said(outcome, detail)
	local lines, warned = {}, 0
	CopyCheck.reporter(function(level, format, ...) lines[#lines + 1] = level .. " " .. string.format(format, ...) end,
		function() warned = warned + 1 end)(outcome, detail)
	return lines, warned
end

local function report_cases(helpers)
	helpers.it("logs one line per outcome, and warns only for a copy that never landed", function()
		local detail = { source = "left_shift", waited_ms = 250.5, attempts = 1 }
		local from = "Tap-hold copy from left_shift "
		local cases = {
			{ CopyCheck.COPIED, "debug " .. from .. "verified: the clipboard changed within 251 ms.", 0 },
			{ CopyCheck.COPIED_ON_RETRY, "warn " .. from .. "reached the clipboard only when sent again (251 ms).", 0 },
			{ CopyCheck.SUPERSEDED, "debug Tap-hold copy check from left_shift superseded by a newer copy.", 0 },
			{ CopyCheck.CONTEXT_CHANGED,
				"warn " .. from .. "could not be retried because its original context is no longer proven.", 0 },
			{ CopyCheck.NOT_COPIED, "warn " .. from .. "never reached the clipboard (not_copied after 251 ms); the user is warned.", 1 },
			{ CopyCheck.RETRY_REFUSED,
				"warn " .. from .. "never reached the clipboard (retry_refused after 251 ms); the user is warned.", 1 },
			{ CopyCheck.TIMER_REFUSED, "warn " .. from .. "could not be checked (timer_refused).", 0 },
		}
		for _, case in ipairs(cases) do
			local lines, warned = said(case[1], detail)
			helpers.assert_eq({ lines, warned }, { { case[2] }, case[3] }, case[1])
		end
		helpers.assert_eq(said(CopyCheck.COPIED, nil),
			{ "debug Tap-hold copy from nil verified: the clipboard changed within ? ms." })
	end)

	helpers.it("needs a log and a warning", function()
		local function none() end
		for _, ports in ipairs({ { 1, none }, { none, 1 } }) do
			refused(helpers, function() CopyCheck.reporter(ports[1], ports[2]) end,
				"copy_check.reporter: log and warn_user must be functions")
		end
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	helpers.describe("tap-hold copy check: ports and reports (" .. driver .. ") (tap-copy-report)", function()
		port_cases(helpers)
		timer_cases(helpers)
		refused_timer_cases(helpers)
		retry_cases(helpers)
		report_cases(helpers)
	end)
end

return M
