--- tests/unit/updater/engine/check/test_manager_background.lua

--- ==============================================================================
--- MODULE: Background Checks (Linux)
--- DESCRIPTION:
--- When the automatic check runs, what it records and when it tells the user:
--- once per release, only from a check that succeeded and a schedule that is
--- still running.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local NOW = 1000000

--- A scheduler whose timers the test fires.
local function scheduler(setup)
	local s = { armed = {}, cancelled = 0, HAS_ASYNC = true }
	function s.after(delay, fn)
		s.armed[#s.armed + 1] = { delay = delay, fn = fn }
		return { armed = not (setup and setup.refuse), id = #s.armed }
	end
	function s.cancel() s.cancelled = s.cancelled + 1; return not (setup and setup.stuck) end
	return s
end

--- A manager with a standalone installation, a settable clock and a scheduler.
local function boot(setup)
	setup = setup or {}
	local timer = scheduler(setup)
	local h = Transport.boot({ timer = timer, stored = setup.stored })
	local m = h.manager
	h.timer, h.now = timer, NOW
	m._now = function() return h.now end
	m.current_version = function() return setup.current or "v1.0.0" end
	m.installed_channel = function() return "main" end
	m._resolve_installation = function() return { kind = setup.kind or "standalone" } end
	function h.fire() return h.timer.armed[#h.timer.armed].fn() end
	return h, m
end

--- Replaces the network check with one the test answers.
local function held_check(m)
	local calls = {}
	m.check_for_updates = function(channel, callback) calls[#calls + 1] = { channel = channel, done = callback } end
	return calls
end

local function record(h) return h.storage.get(h.manager.CHECK_STATE_KEY) end

--- Starts the schedule and fires until the check is due.
local function due(h, m)
	helpers.assert_eq(m.start_background_checks(), true)
	h.now = h.now + 100000
	h.fire()
end

helpers.describe("background schedule", function()
	helpers.it("(background-start) waits the boot delay and checks when due", function()
		local h, m = boot()
		local calls = held_check(m)
		helpers.assert_eq(m.start_background_checks(), true)
		helpers.assert_eq({ #h.timer.armed, h.timer.armed[1].delay, #calls }, { 1, m.BOOT_CHECK_DELAY_SEC, 0 })
		helpers.assert_true(h.said("success Background update checks scheduled."))
		h.now = h.now + m.BOOT_CHECK_DELAY_SEC
		h.fire()
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(h.timer.armed[#h.timer.armed].delay, m.TIMING.reevaluate_sec)
	end)

	helpers.it("(background-wake) restarts the boot delay after a sleep or a clock step", function()
		local h, m = boot()
		local calls = held_check(m)
		m.start_background_checks()
		h.now = h.now + 100000
		h.fire()
		helpers.assert_eq(#calls, 0, "a wake waits for the network")
		helpers.assert_true(h.said("info Wake detected (100000s since the schedule timer was armed for "))
		h.now = h.now + m.BOOT_CHECK_DELAY_SEC
		h.fire()
		helpers.assert_eq(#calls, 1)
		local back, back_m = boot()
		held_check(back_m)
		back_m.start_background_checks()
		back.now = back.now - 5000
		back.fire()
		helpers.assert_true(back.said("info The wall clock moved behind startup; restarting the update-check boot delay."))
		helpers.assert_eq(back.timer.armed[#back.timer.armed].delay, back_m.BOOT_CHECK_DELAY_SEC)
		local steady, steady_m = boot()
		held_check(steady_m)
		steady_m.start_background_checks()
		steady.now = steady.now + steady_m.BOOT_CHECK_DELAY_SEC + steady_m.TIMING.reevaluate_sec
		steady.fire()
		helpers.assert_true(not steady.said("Wake detected"), "a late timer within one period is not a wake")
	end)

	helpers.it("(background-hold) does not check while paused or busy", function()
		local h, m = boot()
		m.init({ config_path = "/nonexistent/config.toml", is_paused = function() return true end })
		m.stop_background_checks()
		local calls = held_check(m)
		due(h, m)
		h.now = h.now + m.BOOT_CHECK_DELAY_SEC
		h.fire()
		helpers.assert_eq(#calls, 0)
		helpers.assert_true(h.said("but the driver is paused; the record is left as it is."))
		local busy, busy_m = boot()
		busy_m.check_for_updates("main")
		due(busy, busy_m)
		busy.now = busy.now + busy_m.BOOT_CHECK_DELAY_SEC
		busy.fire()
		helpers.assert_eq(#busy.requests, 1)
		helpers.assert_true(busy.said("but the updater is busy (checking)."))
	end)

end)

helpers.describe("background schedule switched off", function()
	helpers.it("(background-off) arms nothing when checks are off or unavailable", function()
		local h, m = boot()
		local config = os.tmpname()
		m.init({ config_path = config })
		m.stop_background_checks()
		h.timer.armed = {}
		helpers.assert_eq(m.start_background_checks(nil, 0), true)
		os.remove(config)
		helpers.assert_eq(#h.timer.armed, 0)
		local plain, plain_m = boot({ current = "local" })
		helpers.assert_eq(plain_m.start_background_checks(), true)
		helpers.assert_eq(#plain.timer.armed, 0)
		for _, kind in ipairs({ "package", "flatpak" }) do
			local p, pm = boot({ kind = kind })
			helpers.assert_eq(pm.start_background_checks(), true)
			helpers.assert_eq(#p.timer.armed, 0, kind)
			helpers.assert_true(p.said("No automatic update check for this " .. kind .. " installation"))
		end
		local app, app_m = boot({ kind = "appimage" })
		app_m.installation_refusal = function() return "folder_not_writable" end
		helpers.assert_eq(app_m.start_background_checks(), true)
		helpers.assert_eq(#app.timer.armed, 1)
		helpers.assert_true(app.said("cannot replace itself now (folder_not_writable)"))
	end)

	helpers.it("(background-timer) reports a scheduler it cannot use", function()
		local h, m = boot()
		h.timer.HAS_ASYNC = false
		helpers.assert_eq(m.start_background_checks(), false)
		helpers.assert_true(h.said("warn Asynchronous timers are unavailable"))
		local refused, refused_m = boot({ refuse = true })
		helpers.assert_eq(refused_m.start_background_checks(), false)
		helpers.assert_true(refused.said("error The update-check schedule timer could not be armed."))
		helpers.assert_true(refused.said("error Background update checks could not start."))
		refused.fire()
		helpers.assert_eq(#refused.timer.armed, 1, "a refused schedule stays stopped")
	end)

	helpers.it("(background-restart) keeps one timer and refuses to stack on a stuck one", function()
		local h, m = boot()
		local calls = held_check(m)
		m.start_background_checks()
		local first = h.timer.armed[1]
		m.start_background_checks()
		helpers.assert_eq({ h.timer.cancelled, #h.timer.armed }, { 1, 2 })
		h.now = h.now + 100000
		first.fn()
		helpers.assert_eq(#calls, 0, "a replaced timer does nothing")
		local stuck, stuck_m = boot({ stuck = true })
		stuck_m.start_background_checks()
		helpers.assert_eq(stuck_m.stop_background_checks(), false)
		helpers.assert_eq(stuck_m.start_background_checks(), false)
		helpers.assert_true(stuck.said("error The previous update-check timer could not be released"))
		helpers.assert_eq(#stuck.timer.armed, 1)
	end)
end)

local RELEASE = { tag = "v2.0.0" }

--- A due check answered with answer: what the user was told, and its callback.
local function run(setup, answer)
	local h, m = boot(setup)
	local calls = held_check(m)
	local told, ended = {}, 0
	m.init({ config_path = "/nonexistent/config.toml",
		on_available = function(release) told[#told + 1] = release.tag; return setup.accept ~= false end,
		on_checked = function() ended = ended + 1 end })
	m.stop_background_checks()
	due(h, m)
	h.now = h.now + m.BOOT_CHECK_DELAY_SEC
	h.fire()
	local done = calls[#calls].done
	done(unpack(answer))
	return h, m, told, function() return ended end, done
end

helpers.describe("background check result", function()
	helpers.it("(background-record) records success and failure and tells once", function()
		local h, _, told, ended, done = run({}, { true, RELEASE })
		helpers.assert_eq({ told, ended() }, { { "v2.0.0" }, 1 })
		helpers.assert_eq({ record(h).failures, record(h).last_notified_tag }, { 0, "v2.0.0" })
		helpers.assert_true(h.said("info Background check recorded: success (consecutive failures: 0)."))
		done(true, RELEASE)
		helpers.assert_eq(ended(), 1, "one completion per check")
		local failed, _, silent = run({}, { true, RELEASE, "offline" })
		helpers.assert_eq({ silent, record(failed).failures }, { {}, 1 })
		helpers.assert_true(failed.said("info Background check recorded: failure (consecutive failures: 1)."))
		for _, answer in ipairs({ { false, RELEASE }, { true } }) do
			local _, _, none = run({}, answer)
			helpers.assert_eq(none, {})
		end
	end)

	helpers.it("(background-again) does not tell twice about one release", function()
		local h, _, told = run({ stored = { updater_check = nil } }, { true, RELEASE })
		local kept = record(h)
		kept.last_check_at, kept.last_success_at = 1, 1
		local again = { stored = { [h.manager.CHECK_STATE_KEY] = kept } }
		local seen, _, quiet = run(again, { true, { tag = "2.0.0" } })
		helpers.assert_eq({ told, quiet }, { { "v2.0.0" }, {} })
		helpers.assert_true(seen.said("info Background check result: 2.0.0 available, already notified."))
	end)

end)

helpers.describe("background notice", function()
	helpers.it("(background-refused) keeps telling until the notice is accepted", function()
		local h, _, told = run({ accept = false }, { true, RELEASE })
		helpers.assert_eq({ told, record(h).last_notified_tag }, { { "v2.0.0" } })
		helpers.assert_true(h.said("error Update notification was not accepted: false."))
	end)

	helpers.it("(background-handlers) survives a handler that raises or is missing", function()
		local h, m = boot()
		local calls = held_check(m)
		m.init({ config_path = "/nonexistent/config.toml", on_checked = function() error("no window") end })
		m.stop_background_checks()
		due(h, m)
		h.now = h.now + m.BOOT_CHECK_DELAY_SEC
		h.fire()
		calls[#calls].done(true, RELEASE)
		helpers.assert_true(h.said("error The end of a background check could not be shown: "))
		helpers.assert_true(h.said("error Update notification has no registered handler."))
		h.fire()
		m.start_background_checks(nil, nil, function() error("boom") end)
		h.now = h.now + 1000000
		h.fire()
		h.now = h.now + m.BOOT_CHECK_DELAY_SEC
		h.fire()
		calls[#calls].done(true, RELEASE)
		helpers.assert_true(h.said("error Update-available handler raised: "))
		helpers.assert_nil(record(h).last_notified_tag)
	end)

	helpers.it("(background-stopped) records nothing once the schedule is stopped", function()
		local h, m = boot()
		local calls = held_check(m)
		due(h, m)
		h.now = h.now + m.BOOT_CHECK_DELAY_SEC
		h.fire()
		local before = record(h).last_check_at
		m.stop_background_checks()
		calls[#calls].done(true, RELEASE)
		helpers.assert_eq(record(h).last_check_at, before)
		helpers.assert_true(not h.said("Background check recorded"))
	end)
end)
