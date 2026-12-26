--- tests/unit/metrics/engine/privacy/test_keystats_pointer_gate.lua

--- ==============================================================================
--- MODULE: Keystats Pointer Gate (Linux)
--- DESCRIPTION:
--- Where a click, a wheel turn, a touchpad press or a cursor movement is
--- counted, and when it is not: a click withdraws the focused field's verdict,
--- so the activity of the same gesture stays with its application, while any
--- other news of the field, the application or the pause ends it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local APP, OTHER, MOUSE, PAD = "editor", "mail", "mouse", "pad"
local BTN_LEFT, BTN_TOUCH, BTN_TOOL_FINGER, REL_X, REL_WHEEL = 272, 330, 325, 0, 8

local function press(w) w.kl.record_pointer("press", BTN_LEFT, 1, MOUSE) end
local function wheel(w) w.kl.record_pointer("motion", REL_WHEEL, 1, MOUSE) end
local function land(w) w.kl.record_pointer("contact", BTN_TOUCH, 1, PAD) end
local function clickpad(w) w.kl.record_pointer("press", BTN_LEFT, 1, PAD) end

local function lift(w)
	w.kl.record_pointer("contact", BTN_TOUCH, 0, PAD)
	w.kl.record_pointer("frame", 0, 0, PAD, 1000000)
end

--- The withdrawal a click causes: the field is unknown until it is read again.
local function withdraw(w) w.kl.withdraw_for_pointer(function() w.kl.set_secure_field(true) end) end

local function admit(w) w.kl.set_secure_field(false, true) end

--- Clicks and wheel turns committed per application, as "clicks/scrolls".
local function counted(w)
	w.kl.flush()
	local found = {}
	for _, row in ipairs(w.raw("typing")) do
		local seen = found[row.app] or { 0, 0 }
		found[row.app] = { seen[1] + row.mouse_clicks, seen[2] + row.mouse_scrolls }
	end
	for app, seen in pairs(found) do found[app] = seen[1] .. "/" .. seen[2] end
	return found
end

local function focus(w, app) w.kl.on_app_focus(app, w.advance(10)) end

--- Declares the source « pad » a touchpad whose tap setting is this answer.
local function touchpad(w, answer)
	w.kl.bind_touchpads(function() return { path = "/dev/pad", name = "pad", units_x = 30, units_y = 30 } end,
		function() return answer or { known = true, enabled = true, map = "lrm", source = "test" } end,
		function() return w.now end)
end

helpers.describe("keystats counts pointer activity where the user made it", function()
	World.it("counts nothing before an application is known", function(w)
		press(w)
		wheel(w)
		land(w)
		clickpad(w)
		helpers.assert_eq(counted(w), {})
		helpers.assert_eq(#w.committed, 0)
	end)

	World.it("counts a click and a wheel turn under the focused application, with no session of its own",
		function(w)
			focus(w, APP)
			press(w)
			wheel(w)
			helpers.assert_eq(counted(w), { [APP] = "1/1" })
			helpers.assert_eq(w.raw("typing")[1].text, "")
			helpers.assert_eq(#w.raw("sessions"), 0, "the pointer alone starts no typing session")
		end)

	World.it("keeps the double click and the wheel of a gesture through its own withdrawal", function(w)
		focus(w, APP)
		press(w)
		withdraw(w)
		press(w)
		wheel(w)
		helpers.assert_eq(counted(w), { [APP] = "2/1" })
	end)

	for label, ending in pairs({
		["the field read as secure"] = function(w) w.kl.set_secure_field(true, true) end,
		["a withdrawal the pointer did not cause"] = function(w) w.kl.set_secure_field(true) end,
		["another application"] = function(w) focus(w, OTHER) end,
		["a pause"] = function(w) w.kl.set_script_paused(true) end,
		["its exclusion"] = function(w) w.kl.set_disabled_apps({ APP }) end,
		["a private window"] = function(w) w.kl.set_private_window(true) end,
	}) do
		World.it("ends the gesture at " .. label, function(w)
			focus(w, APP)
			press(w)
			withdraw(w)
			ending(w)
			wheel(w)
			press(w)
			w.kl.set_script_paused(false)
			w.kl.set_disabled_apps({})
			helpers.assert_eq(counted(w)[APP], "1/0")
			helpers.assert_eq(counted(w)[OTHER], nil)
		end)
	end

	World.it("does not revive a gesture once it has ended", function(w)
		focus(w, APP)
		press(w)
		withdraw(w)
		w.kl.set_script_paused(true)
		wheel(w)
		w.kl.set_script_paused(false)
		wheel(w)
		helpers.assert_eq(counted(w), { [APP] = "1/0" })
	end)

	World.it("starts no gesture from a movement alone", function(w)
		focus(w, APP)
		wheel(w)
		withdraw(w)
		wheel(w)
		helpers.assert_eq(counted(w), { [APP] = "0/1" })
	end)

	World.it("refuses a withdrawal that is not one, or one inside another", function(w)
		helpers.assert_throws(function() w.kl.withdraw_for_pointer("no") end)
		helpers.assert_throws(function()
			w.kl.withdraw_for_pointer(function() w.kl.withdraw_for_pointer(function() end) end)
		end)
		local ran = 0
		w.kl.withdraw_for_pointer(function() ran = ran + 1 end)
		helpers.assert_eq(ran, 1, "a refusal leaves no nesting behind")
	end)
end)

helpers.describe("keystats counts a touchpad press where its touch began", function()
	World.it("counts the press of a touch begun in an admitted field", function(w)
		touchpad(w)
		focus(w, APP)
		land(w)
		withdraw(w)
		clickpad(w)
		helpers.assert_eq(counted(w), { [APP] = "1/0" })
	end)

	World.it("counts that press in the touch's application, the focus having moved", function(w)
		touchpad(w)
		focus(w, APP)
		land(w)
		focus(w, OTHER)
		clickpad(w)
		helpers.assert_eq(counted(w), { [APP] = "1/0" })
	end)

	for label, ending in pairs({
		["the field was read as secure since"] = function(w) w.kl.set_secure_field(true, true) end,
		["recording is paused since"] = function(w) w.kl.set_script_paused(true) end,
		["the application is excluded since"] = function(w) w.kl.set_disabled_apps({ APP }) end,
		["the withdrawal failed"] = function(w)
			helpers.assert_throws(function()
				w.kl.withdraw_for_pointer(function()
					w.kl.set_secure_field(true)
					error("half done")
				end)
			end)
		end,
	}) do
		World.it("drops the press of a touch when " .. label, function(w)
			touchpad(w)
			focus(w, APP)
			land(w)
			ending(w)
			clickpad(w)
			w.kl.set_script_paused(false)
			w.kl.set_disabled_apps({})
			helpers.assert_eq(counted(w), {})
		end)
	end

	World.it("counts the press in the field read since the touch began", function(w)
		touchpad(w)
		focus(w, APP)
		land(w)
		w.kl.set_secure_field(true, true)
		admit(w)
		focus(w, OTHER)
		clickpad(w)
		helpers.assert_eq(counted(w), { [OTHER] = "1/0" })
	end)

	World.it("counts the press of a touch begun while nothing was recorded, once it is", function(w)
		touchpad(w)
		focus(w, APP)
		w.kl.set_secure_field(true, true)
		land(w)
		admit(w)
		focus(w, APP)
		clickpad(w)
		helpers.assert_eq(counted(w), { [APP] = "1/0" })
	end)

	World.it("forgets a touch lifted while nothing was recorded", function(w)
		touchpad(w)
		focus(w, APP)
		land(w)
		w.kl.set_script_paused(true)
		lift(w)
		w.kl.set_script_paused(false)
		focus(w, OTHER)
		clickpad(w)
		helpers.assert_eq(counted(w), { [OTHER] = "1/0" })
	end)
end)

--- Binds a cursor the case moves; returns it with a function that reports one movement.
local function cursor(w)
	local at = { x = 0, y = 0, reads = 0 }
	w.kl.bind_pointer_position(function() at.reads = at.reads + 1; return at.x, at.y end, function() return w.now end)
	return at, function(x)
		at.x = x
		w.advance(100)
		w.kl.record_pointer("motion", REL_X, 1, MOUSE)
		w.kl.record_pointer("frame", 0, 0, MOUSE, w.now * 1000)
	end
end

local function travel(w, app)
	local total = 0
	for _, row in ipairs(w.raw("typing")) do
		if row.app == app then total = total + row.mouse_distance_px end
	end
	return total
end

helpers.describe("keystats measures the cursor travel it may see", function()
	World.it("credits each application with its own path only", function(w)
		local at, move = cursor(w)
		focus(w, APP)
		move(10)
		move(40)
		at.x = 100
		focus(w, OTHER)
		move(105)
		w.kl.flush()
		helpers.assert_eq(travel(w, APP), 40)
		helpers.assert_eq(travel(w, OTHER), 5)
	end)

	World.it("keeps the path when the same application is reported again", function(w)
		local at, move = cursor(w)
		focus(w, APP)
		move(10)
		at.x = 60
		focus(w, APP)
		move(70)
		w.kl.flush()
		helpers.assert_eq(travel(w, APP), 70)
	end)

	World.it("never credits the travel made while nothing was recorded", function(w)
		local at, move = cursor(w)
		focus(w, APP)
		move(10)
		w.kl.set_script_paused(true)
		move(500)
		w.kl.set_script_paused(false)
		focus(w, APP)
		move(510)
		move(520)
		w.kl.flush()
		helpers.assert_eq(travel(w, APP), 30, "ten before the pause, twenty after it")
	end)

	World.it("says whether the distance and the taps are measured", function(w)
		w.kl.bind_pointer_position(nil, nil, "platform_reason.none")
		helpers.assert_eq(w.kl.pointer_distance_availability(), { measured = false, reason = "platform_reason.none" })
		cursor(w)
		helpers.assert_eq(w.kl.pointer_distance_availability(), { measured = true, unit = "px" })
		helpers.assert_eq(w.kl.tap_click_availability(), { measured = true })
	end)

	World.it("re-reads the tap setting of a touchpad in use, and says when it is unknown", function(w)
		local reads = 0
		w.kl.bind_touchpads(function() return { path = "/dev/pad", name = "pad", units_x = 30, units_y = 30 } end,
			function()
				reads = reads + 1
				return { known = false, reason = "platform_reason.tap", detail = "none" }
			end, function() return w.now end)
		focus(w, APP)
		w.kl.record_pointer("contact", BTN_TOOL_FINGER, 1, PAD)
		land(w)
		w.kl.refresh_tap_settings()
		helpers.assert_eq(reads, 1)
		helpers.assert_eq(w.kl.tap_click_availability(), { measured = false, reason = "platform_reason.tap" })
	end)
end)
