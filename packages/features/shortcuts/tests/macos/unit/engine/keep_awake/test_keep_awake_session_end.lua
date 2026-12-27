--- tests/unit/shortcuts/engine/keep_awake/test_keep_awake_session_end.lua

--- ==============================================================================
--- MODULE: Keep-Awake Session Tests (macOS)
--- DESCRIPTION:
--- The life of one keep-awake session as the user and the dashboard see it: the
--- banners, what is credited to the metrics, what a refused activation leaves
--- behind, and what a driver pause and resume restore.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

local ENDED = "text:shortcuts.keep_awake_ended"

local function on(desk)
	assert(desk.system.toggle_awake() == true)
end

local function off(desk)
	return desk.system.toggle_awake()
end

local function banners(desk, message)
	local count = 0
	for _, banner in ipairs(desk.shown) do
		if banner.message == message then count = count + 1 end
	end
	return count
end

--- Ends a session by real input, well past the activation grace.
local function touch(desk, tap)
	desk.awake = desk.awake + 60
	desk.taps[tap or 1].callback(desk:event({ type = desk.types.scrollWheel }))
end

helpers.describe("keep-awake session", function()
	helpers.it("shows a lasting banner while on and a short one at the end, closing at once", function()
		Desk.with({}, function(desk)
			on(desk)
			helpers.assert_eq(desk.shown, { { message = "text:keepawake.started", duration = math.huge } })
			helpers.assert_eq(desk.closed, {})
			helpers.assert_eq(#desk.seeds, 1, "the jitter is reseeded for the session")
			helpers.assert_eq(off(desk), true)
			helpers.assert_eq(desk.shown[2], { message = ENDED, duration = 2 })
			helpers.assert_eq(desk.closed, { { id = "banner", fade = 0 } })
			helpers.assert_eq(desk.spoken, { "text:keepawake.started", ENDED })
			helpers.assert_contains(desk:log_text("info"), "Keep-awake enabled")
			helpers.assert_contains(desk:log_text("info"), "Keep-awake disabled")
		end)
	end)

	helpers.it("sweeps banners without an id once, only when one of its own is up", function()
		Desk.with({ alert_id = false }, function(desk)
			desk.alert_id = nil
			on(desk)
			off(desk)
			helpers.assert_eq(desk.closed, { { all = true, fade = 0 } })
			desk.system.stop_awake()
			helpers.assert_eq(#desk.closed, 1, "no banner of ours is up any more")
		end)
	end)

	helpers.it("announces no banner that could not be shown", function()
		Desk.with({ alert_raises = true }, function(desk)
			on(desk)
			off(desk)
			helpers.assert_eq(desk.spoken, {})
			helpers.assert_eq(desk.closed, {})
		end)
	end)

	helpers.it("credits each session once, with its duration and the app in front", function()
		for name, finish in pairs({
			toggle = off,
			stop = function(desk) desk.system.stop_awake() end,
			activity = function(desk) touch(desk); desk:run_deferred() end,
		}) do
			Desk.with({}, function(desk)
				on(desk)
				desk.epoch = desk.epoch + 90
				finish(desk)
				desk.system.stop_awake()
				helpers.assert_eq(desk.passive, { { kind = "awake", ms = 90000 } }, name)
				helpers.assert_eq(desk.focus, { { app = "Editor", ms = 90000 } }, name)
				helpers.assert_eq(desk:log_text("warn"), "", name)
			end)
		end
	end)

	helpers.it("credits nothing under one millisecond", function()
		for _, case in ipairs({ { seconds = 0, expected = 0 }, { seconds = 0.0015, expected = 1 } }) do
			Desk.with({ epoch = 0 }, function(desk)
				on(desk)
				desk.epoch = case.seconds
				off(desk)
				helpers.assert_eq(#desk.passive, case.expected, tostring(case.seconds))
			end)
		end
	end)
end)

helpers.describe("keep-awake session, part 2", function()
	helpers.it("does not credit a session to the app of the previous one", function()
		Desk.with({}, function(desk)
			on(desk)
			desk.epoch = desk.epoch + 1
			off(desk)
			desk.app_name = nil
			on(desk)
			desk.epoch = desk.epoch + 1
			off(desk)
			helpers.assert_eq(#desk.passive, 2)
			helpers.assert_eq(desk.focus, { { app = "Editor", ms = 1000 } })
		end)
	end)

	helpers.it("still ends the session when the metrics journal cannot take it", function()
		for _, case in ipairs({
			{ journal = false, warns = true },
			{ journal = "not a journal", warns = true },
			{ journal = {}, warns = false },
			{ journal_raises = true, warns = true },
		}) do
			Desk.with({ journal = case.journal, journal_raises = case.journal_raises }, function(desk)
				on(desk)
				desk.epoch = desk.epoch + 5
				helpers.assert_eq(off(desk), true)
				local warned = desk:log_text("warn"):find("not credited to the metrics", 1, true) ~= nil
				helpers.assert_eq(warned, case.warns, tostring(case.journal))
			end)
		end
	end)

	helpers.it("ignores an end queued by a session that is already over", function()
		Desk.with({}, function(desk)
			on(desk)
			touch(desk)
			off(desk)
			desk.epoch = desk.epoch + 10
			desk:run_deferred()
			helpers.assert_eq(banners(desk, ENDED), 1)
		end)
		Desk.with({}, function(desk)
			on(desk)
			touch(desk)
			off(desk)
			desk.epoch = desk.epoch + 10
			on(desk)
			desk:run_deferred()
			helpers.assert_eq(desk.system.is_awake_active(), true, "the newer session keeps running")
		end)
	end)

	helpers.it("logs why real input ended the session", function()
		Desk.with({}, function(desk)
			on(desk)
			touch(desk)
			desk:run_deferred()
			helpers.assert_eq(desk.system.is_awake_active(), false)
			helpers.assert_contains(desk:log_text("info"), "user activity detected")
		end)
	end)

	helpers.it("says nothing when stopped while off", function()
		Desk.with({}, function(desk)
			helpers.assert_eq(desk.system.stop_awake(), true)
			helpers.assert_eq(desk:log_text("info"), "")
			on(desk)
			helpers.assert_eq(desk.system.stop_awake(), true)
			helpers.assert_contains(desk:log_text("info"), "stopped by the driver's pause or shutdown")
		end)
	end)
end)

helpers.describe("keep-awake session, part 3", function()
	helpers.it("refuses to start over a timer it could not release", function()
		for _, index in ipairs({ 1, 2 }) do
			Desk.with({}, function(desk)
				on(desk)
				desk:fire(1)
				local handle = desk.timers[index == 1 and 3 or 2]
				handle.refuse = true
				helpers.assert_eq(off(desk), false)
				local taps = #desk.taps
				helpers.assert_eq(off(desk), false, "activation is refused while the debt remains")
				helpers.assert_eq(desk.system.is_awake_active(), false)
				helpers.assert_eq(#desk.taps, taps)
				helpers.assert_contains(desk:log_text("error"), "blocked by retained native cleanup debt")
				handle.refuse = false
				helpers.assert_eq(off(desk), true)
			end)
		end
	end)

	helpers.it("treats a cancel that raises as refused", function()
		Desk.with({}, function(desk)
			on(desk)
			desk:fire(1)
			desk.timers[2].raise_cancel = true
			helpers.assert_eq(off(desk), false)
			helpers.assert_contains(desk:log_text("error"), "cursor-return timer cleanup remains pending")
		end)
	end)

	helpers.it("refuses an activation whose watcher does not start", function()
		Desk.with({ tap_plans = { { enabled = false } } }, function(desk)
			helpers.assert_eq(off(desk), false)
			helpers.assert_eq(desk.system.is_awake_active(), false)
			helpers.assert_eq(desk.shown, {})
			helpers.assert_eq(#desk.timers, 0)
			helpers.assert_contains(desk:log_text("error"), "Eventtap 'keep-awake input watcher' activation")
			helpers.assert_contains(desk:log_text("error"), "input watcher did not commit")
		end)
	end)

	helpers.it("releases the watcher when the first tick cannot be armed", function()
		Desk.with({ timer_plans = { { committed = false } } }, function(desk)
			helpers.assert_eq(off(desk), false)
			helpers.assert_eq(desk.taps[1].enabled, false)
			helpers.assert_eq(desk.shown, {})
			helpers.assert_eq(off(desk), true)
		end)
		Desk.with({ timer_plans = { { committed = false } }, tap_plans = { { stop_false = true } } }, function(desk)
			helpers.assert_eq(off(desk), false)
			helpers.assert_eq(off(desk), false, "the watcher that refused to stop blocks the next one")
			helpers.assert_eq(desk.taps[1].stops, 2)
			helpers.assert_contains(desk:log_text("error"),
				"Eventtap 'keep-awake input watcher' cannot start while prior cleanup remains pending")
			desk.tap_plans[1].stop_false = false
			helpers.assert_eq(off(desk), true)
		end)
	end)
end)

helpers.describe("keep-awake across a driver pause", function()
	helpers.it("restores a running session, and only a running one", function()
		Desk.with({}, function(desk)
			on(desk)
			helpers.assert_eq(desk.system.pause_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), false)
			helpers.assert_eq(banners(desk, ENDED), 1)
			helpers.assert_eq(desk.system.resume_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), true)
			off(desk)
			helpers.assert_eq(desk.system.resume_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), false, "a consumed pause restores nothing")
		end)
		Desk.with({}, function(desk)
			helpers.assert_eq(desk.system.resume_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), false, "no pause, nothing to restore")
			helpers.assert_eq(desk.system.pause_awake(), true)
			helpers.assert_eq(banners(desk, ENDED), 0)
			helpers.assert_eq(desk.system.resume_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), false)
			on(desk)
			helpers.assert_eq(desk.system.pause_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), false, "the next pause reads the state again")
		end)
	end)

	helpers.it("keeps a session the user turned on during the pause", function()
		Desk.with({}, function(desk)
			on(desk)
			desk.system.pause_awake()
			on(desk)
			helpers.assert_eq(desk.system.resume_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), true)
			off(desk)
			helpers.assert_eq(desk.system.resume_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), false, "that pause is spent")
		end)
	end)

	helpers.it("settles a pause with nothing on at once, leaving an inert timer for later", function()
		Desk.with({}, function(desk)
			on(desk)
			desk.timers[1].refuse = true
			helpers.assert_eq(off(desk), false)
			helpers.assert_eq(desk.system.pause_awake(), true, "nothing was on: nothing to suspend")
		end)
	end)

	helpers.it("tells the end once when a refused pause is retried, and keeps the intent", function()
		Desk.with({}, function(desk)
			on(desk)
			desk.timers[1].refuse = true
			helpers.assert_eq(desk.system.pause_awake(), false)
			helpers.assert_eq(desk.system.resume_awake(), false, "the debt blocks the restore")
			desk.timers[1].refuse = false
			helpers.assert_eq(desk.system.pause_awake(), true)
			helpers.assert_eq(banners(desk, ENDED), 1)
			helpers.assert_eq(desk.system.resume_awake(), true)
			helpers.assert_eq(desk.system.is_awake_active(), true)
		end)
	end)
end)

return true
