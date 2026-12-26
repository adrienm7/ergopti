--- tests/unit/menu/ui/builder/test_menu_watchers_requests_mut.lua

--- ==============================================================================
--- MODULE: Menu Watcher Requests and Timers
--- DESCRIPTION:
--- The second half of the watcher suite: refused reload requests, timers, native
--- ownership and appearance changes.
--- ==============================================================================

local helpers = require("tests.helpers")

local Recorder = require("tests.support.menu.builder_recorder_mut")

local Shared = require("tests.support.menu.menu_watchers_world_mut")
local COORDINATOR = Shared.COORDINATOR
local LOG = Shared.LOG
local with_watchers = Shared.with_watchers
local FIRST_CHANGE = Shared.FIRST_CHANGE
local settled_change = Shared.settled_change
local REFUSED = Shared.REFUSED
local RETAINED = Shared.RETAINED

local OWNER_REFUSED = "warn " .. LOG
	.. "Deferred menu reload owner refused the source-file burst (%s); it stays pending and is retried."

helpers.describe("menu watcher: a reload request that does not run", function()
	helpers.it("calls a refusal expected only on an exact answer of the coordinator", function()
		for _, coordinator in ipairs({ true, { terminal_in_progress = function() return 1 end },
			{ terminal_in_progress = function() error("no state", 0) end }, {} }) do
			with_watchers(function(_, f)
				settled_change(f)
				package.loaded[COORDINATOR] = coordinator
				f.accept = false
				f.poll()
				helpers.assert_eq(f.take()[3], REFUSED:format("result false"))
			end)
		end
	end)

	helpers.it("takes a coordinator that cannot be loaded for no reload in progress", function()
		with_watchers(function(_, f)
			settled_change(f)
			local preload = package.preload[COORDINATOR]
			package.loaded[COORDINATOR] = nil
			package.preload[COORDINATOR] = function() error("broken module", 0) end
			f.accept = false
			f.poll()
			package.preload[COORDINATOR] = preload
			helpers.assert_eq(f.take()[3], REFUSED:format("result false"))
		end)
	end)

	helpers.it("retries when the deferral owner refuses before calling back", function()
		for defer, why in pairs({ refused = "result false", raises = "no owner" }) do
			with_watchers(function(_, f)
				settled_change(f)
				f.defer = defer
				f.poll()
				helpers.assert_eq(f.take(), { "defer", (OWNER_REFUSED:format(why):gsub("%(no owner%).*", "(no owner")) })
				helpers.assert_eq(#f.timers, 2)
				f.poll()
				helpers.assert_eq(f.take(), { "defer" }, "warned once")
				helpers.assert_eq(#f.timers, 3)
			end)
		end
	end)

	helpers.it("shares one warning between the two refusals", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.defer = "refused"
			f.poll()
			f.defer, f.accept = nil, false
			f.take()
			f.poll()
			helpers.assert_eq(f.take(), { "defer", "reload", RETAINED })
		end)
	end)

	helpers.it("arms no retry of its own once the owner holds the callback", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.defer = "held"
			f.poll()
			helpers.assert_eq(f.take(), { "defer" })
			helpers.assert_eq(#f.timers, 1)
			helpers.assert_eq(f.deferred(), true)
			helpers.assert_eq(f.take(), { "reload" })
		end)
	end)
end)

helpers.describe("menu watcher: a reload request that does not run", function()
	helpers.it("drops a held callback that a newer change or a stop replaced", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.defer = "held"
			f.poll()
			f.changed({ "/base/b.lua" })
			f.take()
			f.deferred()
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(#f.timers, 2)
			f.owner:stop()
			f.take()
			f.deferred()
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("checks the field run and Git again when the held callback runs", function()
		for _, case in ipairs({
			{ field = "runs", line = "Reload aborted at fire time: a developer field run started; re-arming." },
			{ field = "busy", line = "Reload aborted at fire time: a Git operation started during the UI hold; re-arming." },
		}) do
			with_watchers(function(_, f)
				settled_change(f)
				f.defer = "held"
				f.poll()
				f.take()
				f[case.field] = true
				helpers.assert_eq(f.deferred(), nil)
				helpers.assert_eq(f.take(), { "info " .. LOG .. case.line })
				helpers.assert_eq(#f.timers, 2)
			end)
			with_watchers(function(_, f)
				settled_change(f)
				-- Quiet at the poll, started when the owner calls back at once.
				f[case.field] = { false, true }
				f.poll()
				helpers.assert_eq(f.take(), { "defer", "info " .. LOG .. case.line })
				helpers.assert_eq(#f.timers, 2, "the callback armed the only retry")
			end)
		end
	end)
end)





-- ============================
-- ============================
-- ======= 4/ Lifecycle =======
-- ============================
-- ============================

helpers.describe("menu watcher: timers and native ownership", function()
	helpers.it("reports a settle timer it could not arm and arms the next change", function()
		for _, case in ipairs({
			{ raises = true, why = "no run loop" }, { answer = false, why = "timer unavailable" },
			{ answer = "text", why = "timer unavailable" }, { answer = {}, why = "timer unavailable" },
		}) do
			with_watchers(function(_, f)
				f.start()
				f.take()
				f.timer_raises, f.timer_answer = case.raises, case.answer
				f.changed({ "/base/a.lua" })
				helpers.assert_eq(f.take(), { FIRST_CHANGE,
					"error " .. LOG .. "Could not arm menu debounce timer: " .. case.why })
				f.timer_raises, f.timer_answer = nil, nil
				f.changed({ "/base/a.lua" })
				helpers.assert_eq(f.take(), { FIRST_CHANGE }, "nothing to stop")
				helpers.assert_eq(#f.timers, 1)
			end)
		end
	end)

	helpers.it("does not stop a superseded timer again when its successor could not be armed", function()
		with_watchers(function(_, f)
			f.start()
			f.changed({ "/base/a.lua" })
			f.timer_answer = false
			f.changed({ "/base/a.lua" })
			f.take()
			f.changed({ "/base/a.lua" })
			helpers.assert_eq(f.take(), { FIRST_CHANGE, "error " .. LOG .. "Could not arm menu debounce timer: timer unavailable" })
		end)
	end)

	helpers.it("owns a native timer that is a userdata", function()
		with_watchers(function(_, f)
			f.start()
			f.take()
			f.timer_answer = Recorder.userdata({ stop = function() f.note("stop native timer") end })
			f.changed({ "/base/a.lua" })
			f.changed({ "/base/a.lua" })
			helpers.assert_eq(f.take(), { FIRST_CHANGE, FIRST_CHANGE, "stop native timer" })
		end)
	end)

	helpers.it("stops the timer and the watcher once and admits nothing after", function()
		with_watchers(function(_, f)
			f.start()
			f.changed({ "/base/a.lua" })
			f.take()
			helpers.assert_eq(f.owner:stop(), true)
			helpers.assert_eq(f.take(), { "stop timer 1", "stop pathwatcher" })
			helpers.assert_eq(f.owner:stop(), true)
			helpers.assert_eq(f.take(), {})
			f.clock = 1002
			f.timers[1].fire()
			f.changed({ "/base/a.lua" })
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(#f.timers, 1)
		end)
	end)
end)

helpers.describe("menu watcher: timers and native ownership", function()
	helpers.it("retains each capability that refuses its stop for the next one", function()
		for refusal, why in pairs({ refused = "false", raises = "stuck" }) do
			with_watchers(function(_, f)
				f.start()
				f.timer_stop, f.native.stop = refusal, refusal
				f.changed({ "/base/a.lua" })
				f.take()
				f.changed({ "/base/a.lua" })
				f.changed({ "/base/a.lua" })
				local superseded = "error " .. LOG
					.. "Superseded menu debounce timer stop failed; exact capability retained for retry: " .. why
				local current = "error " .. LOG .. "Menu debounce timer stop failed; exact capability retained for retry: " .. why
				local native = "error " .. LOG .. "Menu config pathwatcher stop failed; exact capability retained for retry: "
					.. (refusal == "raises" and "busy" or "false")
				helpers.assert_eq(f.take(), { FIRST_CHANGE, "stop timer 1", superseded, FIRST_CHANGE, "stop timer 2", superseded })
				helpers.assert_eq(f.owner:stop(), false)
				helpers.assert_eq(f.take(), { "stop timer 3", current, "stop timer 2", superseded, "stop timer 1", superseded,
					"stop pathwatcher", native })
				f.timer_stop = nil
				helpers.assert_eq(f.owner:stop(), false, "the watcher still refuses")
				helpers.assert_eq(f.take(), { "stop timer 3", "stop timer 2", "stop timer 1", "stop pathwatcher", native })
				f.native.stop = "ok"
				helpers.assert_eq(f.owner:stop(), true)
				helpers.assert_eq(f.take(), { "stop pathwatcher" })
			end)
		end
	end)

	helpers.it("answers false while only one timer refuses its stop", function()
		with_watchers(function(_, f)
			f.start()
			f.changed({ "/base/a.lua" })
			f.timer_stop = "refused"
			helpers.assert_eq(f.owner:stop(), false)
			f.timer_stop = nil
			helpers.assert_eq(f.owner:stop(), true)
		end)
		with_watchers(function(_, f)
			f.start()
			f.changed({ "/base/a.lua" })
			f.timer_stop = "refused"
			f.changed({ "/base/a.lua" })
			f.timers[2].stop = function() end
			helpers.assert_eq(f.owner:stop(), false, "a superseded timer still refuses")
		end)
	end)

	helpers.it("ends a Git hold when it stops", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.busy = true
			f.poll()
			f.take()
			f.owner:stop()
			helpers.assert_eq(f.take(), { "warn " .. LOG .. "Menu watcher stopped while a Git operation held its reload.",
				"stop timer 2", "stop pathwatcher" })
			f.owner:stop()
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("refuses a watcher that cannot be created or is no watcher", function()
		local function start() end
		for _, case in ipairs({
			{ raises = true, why = "no API" }, { candidate = false }, { candidate = "text" }, { candidate = { start = start } },
			{ candidate = { stop = start } },
			{ candidate = setmetatable({}, { __index = function() error("released", 0) end }) },
		}) do
			with_watchers(function(watchers, f)
				f.construct_raises, f.candidate = case.raises, case.candidate
				local why = case.why or "malformed watcher."
				helpers.assert_eq(f.start(), nil)
				helpers.assert_eq(f.take(), { "error " .. LOG .. "Failed to create config pathwatcher for '/base/': " .. why })
				helpers.assert_eq(watchers.start_theme_watcher(function() end), nil)
				helpers.assert_eq(f.take(), { "error " .. LOG .. "Failed to create theme watcher: " .. why })
			end)
		end
	end)
end)

helpers.describe("menu watcher: timers and native ownership", function()
	helpers.it("takes a native watcher that is a userdata", function()
		with_watchers(function(watchers, f)
			f.candidate = Recorder.userdata({ start = function(self) return self end, stop = function() end })
			helpers.assert_eq(type(f.start()), "table")
			helpers.assert_eq(type(watchers.start_theme_watcher(function() end)), "table")
		end)
	end)

	helpers.it("rolls back a start that did not commit", function()
		for answer, why in pairs({ raises = "no permission", [false] = "nil.", other = "other." }) do
			with_watchers(function(watchers, f)
				f.native.start = answer
				helpers.assert_eq(f.start(), nil)
				helpers.assert_eq(f.take(), { "start pathwatcher",
					"error " .. LOG .. "Menu config pathwatcher activation did not commit exact ownership: " .. why,
					"stop pathwatcher" })
				f.changed({ "/base/a.lua" })
				helpers.assert_eq(f.take(), {})
				helpers.assert_eq(watchers.start_theme_watcher(function() f.note("update") end), nil)
				helpers.assert_eq(f.take(), { "start theme",
					"error " .. LOG .. "Menu theme watcher activation did not commit exact ownership: " .. why,
					"stop theme" })
				f.notified("AppleInterfaceThemeChangedNotification")
				helpers.assert_eq(f.take(), {})
			end)
		end
	end)

	helpers.it("answers the owner of a rollback that must be retried", function()
		with_watchers(function(watchers, f)
			f.native.start, f.native.stop = false, "refused"
			local owner = f.start()
			helpers.assert_eq(type(owner), "table")
			local lines = f.take()
			helpers.assert_eq({ lines[5], #lines }, { "error " .. LOG .. "Config pathwatcher startup rollback remains retryable.", 5 })
			f.changed({ "/base/a.lua" })
			helpers.assert_eq(f.take(), {}, "a watcher in rollback admits nothing")
			f.native.stop = "ok"
			helpers.assert_eq(owner:stop(), true)
			f.native.stop = "refused"
			f.take()
			owner = watchers.start_theme_watcher(function() f.note("update") end)
			lines = f.take()
			helpers.assert_eq({ lines[5], #lines }, { "error " .. LOG .. "Theme watcher startup rollback remains retryable.", 5 })
			f.notified("AppleInterfaceThemeChangedNotification")
			helpers.assert_eq(f.take(), {})
			f.native.stop = "ok"
			helpers.assert_eq(owner:stop(), true)
		end)
	end)

	helpers.it("admits no event the native start itself delivers", function()
		with_watchers(function(watchers, f)
			local function eager(event)
				return { start = function(self) event(); return self end, stop = function() end }
			end
			f.candidate = eager(function() f.changed({ "/base/a.lua" }) end)
			f.start()
			helpers.assert_eq(f.timers, {})
			f.take()
			f.candidate = eager(function() f.notified("AppleInterfaceThemeChangedNotification") end)
			watchers.start_theme_watcher(function() f.note("update") end)
			helpers.assert_eq(f.take(), { "debug " .. LOG .. "Theme change watcher started." })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 5/ Theme Watcher =======
-- ================================
-- ================================

helpers.describe("theme watcher: appearance changes", function()
	helpers.it("updates on the appearance notification alone, until it stops", function()
		with_watchers(function(watchers, f)
			local owner = watchers.start_theme_watcher(function() f.note("update") end)
			helpers.assert_eq(f.notification, "AppleInterfaceThemeChangedNotification")
			helpers.assert_eq(f.take(), { "start theme", "debug " .. LOG .. "Theme change watcher started." })
			f.notified("AppleInterfaceThemeChangedNotification")
			helpers.assert_eq(f.take(), { "update" })
			f.notified("AnotherNotification")
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(owner:stop(), true)
			helpers.assert_eq(f.take(), { "stop theme" })
			f.notified("AppleInterfaceThemeChangedNotification")
			helpers.assert_eq(owner:stop(), true)
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("retains a watcher that refuses its stop", function()
		for refusal, why in pairs({ refused = "false.", raises = "busy" }) do
			with_watchers(function(watchers, f)
				local owner = watchers.start_theme_watcher(function() f.note("update") end)
				f.take()
				f.native.stop = refusal
				helpers.assert_eq(owner:stop(), false)
				helpers.assert_eq(f.take(), { "stop theme",
					"error " .. LOG .. "Menu theme watcher stop failed; exact capability retained for retry: " .. why })
				f.notified("AppleInterfaceThemeChangedNotification")
				helpers.assert_eq(f.take(), {}, "a stopping watcher updates nothing")
				f.native.stop = "ok"
				helpers.assert_eq(owner:stop(), true)
				helpers.assert_eq(f.take(), { "stop theme" })
			end)
		end
	end)
end)
