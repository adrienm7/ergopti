--- tests/unit/metrics/engine/collector/test_collection_reopened.lua

--- ==============================================================================
--- MODULE: Collection Closed and Reopened (Linux)
--- DESCRIPTION:
--- What the user does while an application or a field is kept out of the
--- statistics must not be credited once they are recorded again: the way the
--- pointer went, the window behind a locked screen, the time in front.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local with = require("tests.support.metrics.replaced")

local APP, OTHER, MOUSE = "editor", "mail", "mouse"
local BTN_LEFT, REL_X, REL_WHEEL = 272, 0, 8

local function press(w) w.kl.record_pointer("press", BTN_LEFT, 1, MOUSE) end
local function roll(w) w.kl.record_pointer("motion", REL_X, 1, MOUSE) end
local function wheel(w) w.kl.record_pointer("motion", REL_WHEEL, 1, MOUSE) end

--- Ends the pointer's report with the cursor at x.
local function land(w, x)
	w.cursor_x = x
	w.advance(100)
	w.kl.record_pointer("frame", 0, 0, MOUSE, w.now * 1000)
end

local function move(w, x)
	roll(w)
	land(w, x)
end

--- Focuses the editor with a cursor whose position the case sets.
local function start(w)
	w.kl.bind_pointer_position(function() return w.cursor_x, 0 end, function() return w.now end)
	w.kl.on_app_focus(APP, w.advance(10))
	move(w, 10)
end

--- Excludes the editor while its pointer reports still arrive: the daemon has
--- already named the next application, whose focus is not reported yet.
local function exclude(w)
	w.kl.observe_hold_focus(OTHER)
	assert(w.kl.set_disabled_apps({ APP }))
end

local function admit(w) assert(w.kl.set_disabled_apps({})) end

--- The pixels committed for the editor.
local function travel(w)
	w.kl.flush()
	local total = 0
	for _, row in ipairs(w.raw("typing")) do
		helpers.assert_eq(row.app, APP)
		total = total + row.mouse_distance_px
	end
	return total
end

helpers.describe("the pointer's way while an application is excluded", function()
	World.it("is not credited once the application is admitted again", function(w)
		start(w)
		move(w, 40)
		exclude(w)
		move(w, 500)
		admit(w)
		move(w, 510)
		move(w, 520)
		helpers.assert_eq(travel(w), 40, "thirty before the exclusion, ten after its first position")
	end)

	World.it("drops the movement begun before it", function(w)
		start(w)
		roll(w)
		exclude(w)
		wheel(w)
		admit(w)
		land(w, 100)
		move(w, 130)
		helpers.assert_eq(travel(w), 0, "only a movement seen whole gives a first position")
	end)

	World.it("drops the movement begun during it", function(w)
		start(w)
		exclude(w)
		roll(w)
		admit(w)
		land(w, 100)
		move(w, 130)
		helpers.assert_eq(travel(w), 0)
	end)
end)

helpers.describe("the pointer's way across a withdrawal it did not cause", function()
	--- The field becomes unknown without news of it; the gesture goes on.
	local function withdraw(w) w.kl.set_secure_field(true, false) end

	World.it("starts again from its next position", function(w)
		start(w)
		press(w)
		withdraw(w)
		move(w, 100)
		move(w, 110)
		helpers.assert_eq(travel(w), 10)
	end)

	World.it("drops the movement the withdrawal cut", function(w)
		start(w)
		press(w)
		roll(w)
		withdraw(w)
		land(w, 100)
		move(w, 130)
		helpers.assert_eq(travel(w), 0)
	end)
end)

helpers.describe("the pointer alone", function()
	World.it("types with no keyboard layout", function(w)
		w.kl.on_app_focus(APP, w.advance(10))
		press(w)
		w.kl.flush()
		helpers.assert_eq(w.raw("typing")[1].mouse_clicks, 1)
		helpers.assert_eq(#w.upserts("layout"), 0)
	end)
end)

helpers.describe("the window behind a locked screen", function()
	World.it("counts no application the lock screen's title named", function(w)
		w.kl.on_app_focus(APP, w.advance(10))
		w.kl.on_screen_lock(true, w.advance(1000))
		w.kl.set_window_title("locker", "Locked", w.advance(10))
		w.kl.on_screen_lock(false, w.advance(60000))
		helpers.assert_nil(w.kl.get_app_stats().locker)
	end)

	World.it("resumes a title whose application was never reported", function(w)
		w.kl.set_window_title(APP, "notes.txt", w.advance(10))
		w.kl.on_screen_lock(true, w.advance(1000))
		w.kl.on_screen_lock(false, w.advance(60000))
		w.kl.set_window_title(APP, "other.txt", w.advance(5000))
		w.kl.flush()
		local shown = 0
		for _, args in ipairs(w.upserts("title")) do
			if args[1].title == "notes.txt" then shown = shown + args[1].ms end
		end
		helpers.assert_eq(shown, 6000, "one second before the lock, five after it")
	end)
end)

helpers.describe("an excluded application coming to the front", function()
	World.it("ends whatever was reported in front while its arrival was dated", function(w)
		local Calendar = require("metrics.engine.calendar")
		assert(w.kl.set_disabled_apps({ "bank" }))
		local capture, reported = Calendar.capture, false
		with(Calendar, "capture", function(...)
			if not reported then
				reported = true
				w.kl.set_window_title(OTHER, "Inbox", w.now)
				w.kl.on_app_focus(OTHER, w.now)
			end
			return capture(...)
		end, function() w.kl.on_app_focus("bank", w.now) end)
		helpers.assert_true(reported)
		w.advance(60000)
		helpers.assert_eq(w.kl.get_app_stats()[OTHER].focus_time_ms, 0, "the bank's minute is not the mail's")
		w.kl.set_window_title(OTHER, "Draft", w.now)
		w.kl.flush()
		helpers.assert_eq(w.upserts("title"), {}, "nor its window's")
	end)
end)
