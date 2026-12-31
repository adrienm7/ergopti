--- tests/unit/metrics/engine/privacy/test_keystats_exclusion_edges.lua

--- ==============================================================================
--- MODULE: Keystats Exclusion Edges (Linux)
--- DESCRIPTION:
--- Events that straddle an exclusion or a day change: a release after the
--- press, a word begun before a refused window, a touch begun before an
--- application was known, a pointer used while nothing may be recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Json = require("core.text.engine.json")

local APP, OTHER, PAD, MOUSE = "editor", "mail", "pad", "mouse"
local DAY = "2026-03-10"
local CONTEXT = { app_id = APP, native_identity = 7, title = "notes" }

local function unknown() return false end

local function touchpad(w)
	w.kl.bind_touchpads(function() return { path = "/dev/pad", name = "pad", units_x = 30, units_y = 30 } end,
		function() return { known = true, enabled = true, map = "lrm", source = "test" } end,
		function() return w.now end)
end

local function focus(w, app) w.kl.on_app_focus(app, w.advance(10)) end
local function land(w) w.kl.record_pointer("contact", 330, 1, PAD) end
local function clickpad(w) w.kl.record_pointer("press", 272, 1, PAD) end

--- The application and mouse figures of every row holding some.
local function mouse_rows(w)
	w.kl.flush()
	local found = {}
	for _, row in ipairs(w.raw("typing")) do
		if row.mouse_clicks + row.mouse_scrolls + row.mouse_distance_px > 0 then
			found[#found + 1] = { row.app, row.mouse_clicks, row.mouse_scrolls, row.mouse_distance_px }
		end
	end
	return found
end

helpers.describe("keystats straddles an exclusion", function()
	World.it("records no release of a media key once recording stopped", function(w)
		w.kl.record_media_press(APP, 164, "9")
		w.kl.set_script_paused(true)
		helpers.assert_eq(w.kl.record_media_release(164, "9", 100), false)
		w.kl.set_script_paused(false)
		w.kl.flush()
		helpers.assert_eq(#w.raw("media"), 1)
	end)

	World.it("ends no burst at a modifier release it may not see", function(w)
		w.kl.on_keydown("a", w.advance(100), APP)
		w.kl.record_physical_key(APP, 29, w.advance(10), false, "ctrl")
		w.kl.set_secure_field(true, true)
		w.advance(10)
		w.kl.record_physical_release(29)
		helpers.assert_nil(w.kl.get_live_stats(w.now).last_break_time)
	end)

	World.it("drops the word begun before a window kept out of the statistics", function(w)
		for _ = 1, 5 do
			w.kl.record_roi_text("secret", CONTEXT, unknown)
			w.kl.record_roi_text("x", { app_id = "keepassxc", native_identity = 9, title = "vault" }, unknown)
			w.kl.record_roi_text(" ", CONTEXT, unknown)
		end
		w.kl.flush()
		helpers.assert_eq(#w.raw("roi"), 0)
	end)

	World.it("drops the word begun before a window nothing identifies", function(w)
		for _ = 1, 5 do
			w.kl.record_roi_text("secret", CONTEXT, unknown)
			w.kl.record_roi_text("x", { app_id = APP, native_identity = 0, title = "notes" }, unknown)
			w.kl.record_roi_text(" ", CONTEXT, unknown)
		end
		w.kl.flush()
		helpers.assert_eq(#w.raw("roi"), 0)
	end)

	World.it("names no last application once the one in front has no name", function(w)
		w.kl.observe_hold_focus(APP)
		helpers.assert_eq(w.kl.last_app(), APP)
		w.kl.observe_hold_focus("")
		helpers.assert_nil(w.kl.last_app())
	end)

	World.it("counts no click of an application named with nothing", function(w)
		w.kl.record_clipboard_chord("", "copy", w.advance(10))
		w.kl.record_clipboard_chord("", "paste", w.advance(10))
		w.kl.flush()
		helpers.assert_eq(#w.raw("clipboard"), 0)
	end)

	World.it("keeps no key of a locked screen under the window locked away", function(w)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.on_app_focus(APP, w.now)
		w.kl.on_screen_lock(true, w.advance(100))
		w.type(APP, "pw")
		w.kl.flush()
		for _, args in ipairs(w.upserts("title")) do helpers.assert_eq(args[1].c, 0) end
	end)
end)

helpers.describe("keystats dates what it counted before midnight", function()
	local LATE = os.time({ year = 2026, month = 3, day = 10, hour = 23, min = 59, sec = 50 })

	for label, type_once in pairs({
		["a word ended by a space"] = function(w) w.kl.record_roi_text("word ", CONTEXT, unknown) end,
		["a word ended by Enter"] = function(w)
			w.kl.record_roi_text("word", CONTEXT, unknown)
			w.kl.record_roi_key("enter", {}, CONTEXT, unknown)
		end,
	}) do
		World.it("dates " .. label .. " by the day it was typed", function(w)
			w.set_wall(LATE)
			for _ = 1, 5 do type_once(w) end
			w.advance(30000)
			w.kl.flush()
			helpers.assert_eq(w.raw("roi")[1].date, DAY)
		end)
	end

	World.it("dates the tenth expansion's summary by the day it fired", function(w)
		w.set_wall(LATE)
		for _ = 1, 10 do w.kl.record_hotstring(APP, "a", "bb", w.advance(10), "autocorrect", 0) end
		w.advance(30000)
		w.kl.flush()
		helpers.assert_eq({ w.raw("roi")[1].kind, w.raw("roi")[1].date }, { "roi_snapshot", DAY })
	end)

	World.it("credits the single millisecond before midnight to its day", function(w)
		w.set_wall(os.time({ year = 2026, month = 3, day = 11, hour = 0 }) - 1)
		w.advance(999)
		w.kl.set_window_title(APP, "a.lua", w.now)
		w.kl.on_app_focus(APP, w.now)
		w.advance(5001)
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP, DAY).app_time_ms, 1)
		local ms = {}
		for _, args in ipairs(w.upserts("title")) do ms[args[1].date] = args[1].ms end
		helpers.assert_eq(ms[DAY], 1)
	end)
end)

helpers.describe("keystats generated text without an instant", function()
	World.it("counts an expansion that carries none", function(w)
		w.kl.record_hotstring(APP, "a", "bb", nil, "autocorrect", 0, false, "")
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).hs_chars, 2)
		helpers.assert_eq(w.kl.get_live_stats(w.now).wpm, 0)
	end)

	World.it("marks an unreadable expansion and a replayed delimiter as the hotstring's", function(w)
		w.kl.record_hotstring(APP, "k", "a\255", w.advance(10), "personal", 0, false, " ")
		w.kl.flush()
		for _, event in ipairs(Json.decode(w.raw("typing")[1].events_json)) do
			helpers.assert_eq({ event[2], event[3] }, { 0, { s = 1, st = "hotstring" } })
		end
	end)
end)

helpers.describe("keystats pointer use around what may not be recorded", function()
	World.it("counts the press where the touch began after the focus moved to an unread field", function(w)
		touchpad(w)
		focus(w, APP)
		land(w)
		w.kl.withdraw_for_pointer(function() w.kl.set_secure_field(true) end)
		focus(w, OTHER)
		clickpad(w)
		helpers.assert_eq(mouse_rows(w), { { APP, 1, 0, 0 } })
	end)

	World.it("counts a touch begun before any application under the one then in front", function(w)
		touchpad(w)
		land(w)
		focus(w, APP)
		clickpad(w)
		helpers.assert_eq(mouse_rows(w), { { APP, 1, 0, 0 } })
	end)

	World.it("sees a finger lifted while nothing was recorded", function(w)
		local function finger(value)
			w.kl.record_pointer("contact", 325, value, PAD)
			w.kl.record_pointer("contact", 330, value, PAD)
		end
		touchpad(w)
		focus(w, APP)
		finger(1)
		w.kl.record_pointer("frame", 0, 0, PAD, 1000000)
		w.kl.set_script_paused(true)
		finger(0)
		w.kl.record_pointer("frame", 0, 0, PAD, 2000000)
		w.kl.set_script_paused(false)
		focus(w, OTHER)
		clickpad(w)
		helpers.assert_eq(mouse_rows(w), { { OTHER, 1, 0, 0 } })
	end)

	World.it("forgets a touchpad unplugged while nothing was recorded", function(w)
		touchpad(w)
		focus(w, APP)
		land(w)
		w.kl.set_script_paused(true)
		w.kl.record_pointer("reset", 0, 0, PAD)
		w.kl.set_script_paused(false)
		focus(w, OTHER)
		clickpad(w)
		helpers.assert_eq(mouse_rows(w), { { OTHER, 1, 0, 0 } })
	end)

	World.it("ignores a press after events lost while nothing was recorded, until the next frame", function(w)
		focus(w, APP)
		w.kl.set_script_paused(true)
		w.kl.record_pointer("dropped", 0, 0, MOUSE)
		w.kl.set_script_paused(false)
		focus(w, APP)
		w.kl.record_pointer("press", 272, 1, MOUSE)
		w.kl.record_pointer("frame", 0, 0, MOUSE, 1000)
		w.kl.record_pointer("press", 272, 1, MOUSE)
		helpers.assert_eq(mouse_rows(w), { { APP, 1, 0, 0 } })
	end)

end)

helpers.describe("keystats pointer travel and gestures it keeps", function()
	World.it("keeps the gesture through a report of its own application", function(w)
		focus(w, APP)
		w.kl.record_pointer("press", 272, 1, MOUSE)
		w.kl.withdraw_for_pointer(function() w.kl.set_secure_field(true) end)
		focus(w, APP)
		w.kl.record_pointer("motion", 8, 1, MOUSE)
		helpers.assert_eq(mouse_rows(w), { { APP, 1, 1, 0 } })
	end)

	World.it("counts a single pixel of travel", function(w)
		local x = 0
		w.kl.bind_pointer_position(function() return x, 0 end, function() return w.now end)
		focus(w, APP)
		for _, at in ipairs({ 0, 1 }) do
			x = at
			w.advance(100)
			w.kl.record_pointer("motion", 0, 1, MOUSE)
			w.kl.record_pointer("frame", 0, 0, MOUSE, w.now * 1000)
		end
		helpers.assert_eq(mouse_rows(w), { { APP, 0, 0, 1 } })
	end)

	World.it("leaves a movement begun in one application out of the next one's frame", function(w)
		local x = 0
		w.kl.bind_pointer_position(function() return x, 0 end, function() return w.now end)
		focus(w, APP)
		w.kl.record_pointer("motion", 0, 1, MOUSE)
		focus(w, OTHER)
		x = 50
		w.advance(100)
		w.kl.record_pointer("frame", 0, 0, MOUSE, w.now * 1000)
		helpers.assert_eq(mouse_rows(w), {})
	end)

	World.it("keeps a typing session alive with the pointer", function(w)
		focus(w, APP)
		w.type(APP, "a")
		w.advance(200000)
		w.kl.record_pointer("press", 272, 1, MOUSE)
		w.advance(200000)
		w.kl.flush()
		for _, row in ipairs(w.raw("sessions")) do
			helpers.assert_true(row.kind ~= "session_end", "the click two hundred seconds ago kept it open")
		end
	end)

	World.it("extends no session with a press it does not count", function(w)
		touchpad(w)
		focus(w, APP)
		w.type(APP, "a")
		w.advance(10)
		land(w)
		w.kl.flush()
		local written = #w.raw("sessions")
		w.kl.set_secure_field(true, true)
		w.advance(400000)
		clickpad(w)
		w.kl.flush()
		helpers.assert_eq(#w.raw("sessions"), written)
		helpers.assert_eq(mouse_rows(w), {})
	end)
end)
