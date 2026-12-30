--- tests/unit/hotstrings/engine/expander/eventtap/test_ignored_window_typing_pause.lua

--- ==============================================================================
--- MODULE: Ignored-Window Read At A Typing Pause
--- DESCRIPTION:
--- Issue 122: the read of the focused window holds the thread that serves the
--- keys. While someone types it happens at a pause, the deadline stays, and the
--- timer that waits for the pause stops with the tracking.
--- ==============================================================================

local helpers = require("tests.helpers")
local new_fixture = require("tests.support.hotstrings.ignored_window_fixture").new

local TTL = 5.0

--- Tracks a normal window and returns the fixture.
local function tracked()
	local f = new_fixture()
	f.Utils.start_ignored_win_tracking(f.titles, f.patterns)
	helpers.assert_eq(f.Utils.prewarm_ignored_win_watchers(f.titles, f.patterns), true)
	return f
end

--- Types a key at a time, answering as the event tap does.
local function key(f, at)
	f.state.now = at
	return (f.Utils.is_ignored_window(f.titles, f.patterns, at))
end

--- Fires the timers other than the deadline's at a time.
local function pause_timers(f, at)
	f.state.now = at
	for index = 1, #f.scheduler.timers do
		local handle = f.scheduler.timers[index]
		if handle.running and handle.delay ~= TTL then handle:fire() end
	end
end

helpers.describe("ignored-window cache: read at a typing pause (issue-122)", function()
	helpers.it("reads the window again between two bursts, not under a key", function()
		local f = tracked()
		local reads = f.state.ax_reads
		helpers.assert_eq(key(f, 100.1), false)
		helpers.assert_eq(key(f, 102.9), false)
		pause_timers(f, 103)
		helpers.assert_eq(f.state.ax_reads, reads, "a key was pressed a moment ago: another one is coming")
		pause_timers(f, 103.4)
		helpers.assert_eq(f.state.ax_reads, reads + 1, "the hands rest: the read holds no key")
		helpers.assert_eq(f.scheduler.running_count(TTL), 1, "the deadline is counted again from that read")
		helpers.assert_eq(key(f, 108.3), false, "the fresh answer serves the next burst past the old deadline")
	end)

	helpers.it("arms one timer for a burst and none for an idle Mac", function()
		local f = tracked()
		helpers.assert_eq(f.scheduler.running_count(), 1, "idle, the deadline is the only timer")
		for step = 1, 20 do key(f, 100 + step / 10) end
		helpers.assert_eq(f.scheduler.running_count(), 2)
	end)

	helpers.it("keeps the deadline for a typist who never pauses", function()
		local f = tracked()
		local reads = f.state.ax_reads
		for step = 1, 48 do
			key(f, 100 + step / 10)
			if step >= 30 then pause_timers(f, 100 + step / 10) end
		end
		helpers.assert_eq(f.state.ax_reads, reads)
		helpers.assert_eq(f.scheduler.running_count(), 1, "no pause fits any more: only the deadline is left")
		f.state.now = 105
		f.scheduler.fire_all(TTL)
		helpers.assert_eq(f.state.ax_reads, reads + 1)
	end)
end)

helpers.describe("ignored-window cache: what stops the wait for a typing pause (issue-122)", function()
	helpers.it("leaves an answer the focus invalidated to its own refresh", function()
		local f = tracked()
		key(f, 100.1)
		f.state.now = 103.5
		f.state.app_callback("Other", f.hs.application.watcher.activated)
		local reads = f.state.ax_reads
		pause_timers(f, 103.5)
		helpers.assert_eq(f.state.ax_reads, reads + 1, "the switch is read once, not twice")
	end)

	helpers.it("reads nothing early when the deadline timer refuses to be canceled", function()
		local f = tracked()
		local reads = f.state.ax_reads
		key(f, 100.1)
		f.scheduler.cancel_results = { false }
		pause_timers(f, 103.5)
		helpers.assert_eq(f.state.ax_reads, reads)
		helpers.assert_eq(f.scheduler.running_count(TTL), 1, "the deadline still owns the next read")
	end)

	helpers.it("stops with the tracking, and keeps a timer that refused", function()
		local f = tracked()
		key(f, 100.1)
		helpers.assert_eq(f.Utils.stop(), true)
		helpers.assert_eq(f.scheduler.running_count(), 0)

		f = tracked()
		key(f, 100.1)
		-- The deadline's timer is canceled first, then the pause's.
		f.scheduler.cancel_results = { true, false }
		helpers.assert_eq(f.Utils.stop(), false)
		local reads = f.state.ax_reads
		pause_timers(f, 103.5)
		helpers.assert_eq(f.state.ax_reads, reads, "a timer left behind reads nothing once stopped")
	end)
end)
