--- tests/unit/metrics/engine/keystats/test_keystats_front_credit.lua

--- ==============================================================================
--- MODULE: Keystats Front Application Credit (Linux)
--- DESCRIPTION:
--- The time an application and a window title are credited with must be the time
--- they were in front, whatever is written, locked, paused or excluded around
--- them.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local DAY, APP, OTHER = "2026-03-10", "editor", "browser"

--- What one application is credited with once everything is written.
local function app_time(w, app)
	w.kl.flush()
	return w.app_day(app).app_time_ms or 0
end

--- The committed figures of one title, added up as SQLite adds them.
local function title_row(w, app, title)
	local sum = { c = 0, ms = 0 }
	for _, args in ipairs(w.upserts("title")) do
		local row = args[1]
		if row.app == app and row.title == title then sum = { c = sum.c + row.c, ms = sum.ms + row.ms } end
	end
	return sum
end

local function manifest(w)
	return w.kl.get_dashboard_payload({ include_prefetch = false }).metrics_manifest
end

helpers.describe("keystats credits a locked application once", function()
	for label, ending in pairs({
		["a pause"] = function(w) w.kl.set_script_paused(true) end,
		["a field read as secure"] = function(w) w.kl.set_secure_field(true, true) end,
		["the application's exclusion"] = function(w) w.kl.set_disabled_apps({ APP }) end,
	}) do
		World.it("when a write and then " .. label .. " meet the locked screen", function(w)
			w.kl.on_app_focus(APP, w.advance(0))
			w.kl.on_screen_lock(true, w.advance(10000))
			w.advance(5000)
			w.kl.flush()
			ending(w)
			helpers.assert_eq(app_time(w, APP), 10000)
		end)
	end
end)

helpers.describe("keystats credits the application in front with its own time", function()
	World.it("credits nothing for an application left in the instant it was written", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.kl.on_keydown("a", w.now, APP)
		helpers.assert_eq(w.kl.flush(), true)
		w.kl.set_script_paused(true)
		helpers.assert_eq(app_time(w, APP), 0)
	end)

	World.it("shows no row for an application excluded before anything was saved", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.kl.set_script_paused(true)
		helpers.assert_eq(manifest(w)[DAY], nil)
	end)

	World.it("keeps what a write took when a pause arrives inside that write", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.advance(4000)
		w.kl.flush()
		w.advance(6000)
		w.on_start = function()
			w.on_start = nil
			w.kl.set_script_paused(true)
		end
		w.kl.flush()
		w.kl.set_script_paused(false)
		w.advance(60000)
		w.kl.on_app_focus(APP, w.now)
		w.advance(5000)
		helpers.assert_eq(app_time(w, APP), 15000)
	end)

	World.it("keeps the single millisecond a write took before a pause", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.advance(1)
		w.kl.flush()
		w.kl.set_script_paused(true)
		w.kl.set_script_paused(false)
		w.kl.on_app_focus(APP, w.now)
		w.advance(10)
		helpers.assert_eq(app_time(w, APP), 11)
	end)

	World.it("records nothing under a clock that does not say when", function(w)
		local Calendar = require("metrics.engine.calendar")
		local capture = Calendar.capture
		for _, field in ipairs({ "wall_ms", "mono_ms", "date" }) do
			Calendar.capture = function()
				local clock = capture()
				clock[field] = nil
				return clock
			end
			local ok, failure = pcall(w.kl.on_app_focus, APP, w.now)
			Calendar.capture = capture
			helpers.assert_eq(ok, false, field)
			helpers.assert_true(failure:find("Invalid metrics calendar observation", 1, true) ~= nil, failure)
		end
		w.kl.flush()
		helpers.assert_eq(#w.upserts("app_day"), 0)
	end)

	World.it("cuts the day where the clock was seen to move back", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.advance(1000)
		w.set_wall(World.NOON - 24 * 3600)
		helpers.assert_true(w.kl.hold_accounting_token() ~= nil)
		w.advance(5000)
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP, DAY).app_time_ms, 1000)
		helpers.assert_eq(w.app_day(APP, "2026-03-09").app_time_ms, 5000)
	end)
end)

helpers.describe("keystats credits a window title with its own time", function()
	World.it("writes no time for a title left in the instant it appeared", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.kl.set_window_title(APP, "a.lua", w.now)
		w.kl.set_window_title(APP, "b.lua", w.now)
		w.kl.on_app_focus(OTHER, w.now)
		w.kl.flush()
		helpers.assert_eq(#w.upserts("title"), 0)
	end)

	World.it("adds the time and the keys of each title, across a write", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.kl.set_window_title(APP, "a.lua", w.now)
		w.type(APP, "ab")
		w.advance(800)
		w.kl.set_window_title(APP, "b.lua", w.now)
		w.kl.flush()
		w.advance(500)
		w.kl.on_app_focus(OTHER, w.now)
		w.kl.flush()
		helpers.assert_eq(title_row(w, APP, "a.lua"), { c = 2, ms = 1000 })
		helpers.assert_eq(title_row(w, APP, "b.lua"), { c = 0, ms = 500 })
	end)

	World.it("writes no window change for a title that appeared at midnight", function(w)
		w.set_wall(os.time({ year = 2026, month = 3, day = 10, hour = 23, min = 59, sec = 50 }))
		w.kl.on_app_focus(APP, w.advance(0))
		w.kl.set_window_title(APP, "a.lua", w.now)
		w.advance(10000)
		w.kl.flush()
		helpers.assert_eq(#w.raw("windows"), 1)
		helpers.assert_eq(w.raw("windows")[1].duration_ms, 10000)
		w.advance(24 * 3600 * 1000)
		w.kl.flush()
		helpers.assert_eq(#w.raw("windows"), 2)
		helpers.assert_eq(title_row(w, APP, "a.lua").ms, 10000 + 24 * 3600 * 1000)
	end)
end)
