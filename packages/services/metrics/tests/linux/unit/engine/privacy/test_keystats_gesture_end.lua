--- tests/unit/metrics/engine/privacy/test_keystats_gesture_end.lua

--- ==============================================================================
--- MODULE: Keystats Gesture End (Linux)
--- DESCRIPTION:
--- A click hides its field until it is read again, and what the same gesture
--- does meanwhile stays with its application. Any other news of the field ends
--- that for good: two pieces of news must not cancel each other.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local APP, MOUSE, PAD = "editor", "mouse", "pad"
local BTN_LEFT, BTN_TOUCH, BTN_TOOL_FINGER, REL_WHEEL = 272, 330, 325, 8

local function wheel(w) w.kl.record_pointer("motion", REL_WHEEL, 1, MOUSE) end

--- Starts a gesture in the application, then hides its field as a click does.
local function hidden_gesture(w)
	w.kl.on_app_focus(APP, w.advance(10))
	w.kl.record_pointer("press", BTN_LEFT, 1, MOUSE)
	w.kl.withdraw_for_pointer(function() w.kl.set_secure_field(true) end)
end

--- Wheel turns the committed rows hold.
local function turns(w)
	w.kl.flush()
	local total = 0
	for _, row in ipairs(w.raw("typing")) do total = total + row.mouse_scrolls end
	return total
end

local NEWS = {
	["the window's privacy"] = function(w) w.kl.set_private_window(false) end,
	["the field read again"] = function(w) w.kl.set_secure_field(true, true) end,
	["the private-browsing filter"] = function(w) w.kl.set_private_filter_enabled(true) end,
	["the secure-field filter"] = function(w) w.kl.set_secure_filter_enabled(true) end,
	["a withdrawal that failed"] = function(w)
		pcall(w.kl.withdraw_for_pointer, function() error("half done") end)
	end,
}

helpers.describe("keystats ends a gesture at any news of its field", function()
	World.it("and keeps it without news", function(w)
		hidden_gesture(w)
		wheel(w)
		helpers.assert_eq(turns(w), 1)
	end)

	for first, one in pairs(NEWS) do
		for second, other in pairs(NEWS) do
			World.it("also when " .. first .. " is followed by " .. second, function(w)
				hidden_gesture(w)
				one(w)
				other(w)
				wheel(w)
				helpers.assert_eq(turns(w), 0)
			end)
		end
	end

	World.it("raises the withdrawal's own failure unchanged", function(w)
		local ok, failure = pcall(w.kl.withdraw_for_pointer, function() error("half done", 0) end)
		helpers.assert_eq({ ok, failure }, { false, "half done" })
	end)

	World.it("keeps the gesture when it refuses something that is no withdrawal", function(w)
		hidden_gesture(w)
		helpers.assert_eq(pcall(w.kl.withdraw_for_pointer, nil), false)
		wheel(w)
		helpers.assert_eq(turns(w), 1, "a refused call is no news of the field")
	end)
end)

helpers.describe("keystats counts a tap where it ends once its touch began unseen", function()
	World.it("in the application admitted while the finger was down", function(w)
		local pad = { path = "/dev/pad", name = "pad", units_x = 30, units_y = 30 }
		local taps = { known = true, enabled = true, map = "lrm", source = "test" }
		w.kl.bind_touchpads(function() return pad end, function() return taps end, function() return w.now end)
		w.kl.on_app_focus(APP, w.advance(10))
		w.kl.set_secure_field(true, true)
		local function frame(at_ms) w.kl.record_pointer("frame", 0, 0, PAD, at_ms * 1000) end
		w.kl.record_pointer("contact", BTN_TOUCH, 1, PAD)
		w.kl.record_pointer("contact", BTN_TOOL_FINGER, 1, PAD)
		frame(1000)
		w.kl.set_secure_field(false, true)
		w.kl.on_app_focus(APP, w.advance(10))
		w.kl.record_pointer("contact", BTN_TOUCH, 0, PAD)
		w.kl.record_pointer("contact", BTN_TOOL_FINGER, 0, PAD)
		frame(1040)
		w.kl.flush()
		local rows = w.raw("typing")
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq({ rows[1].app, rows[1].mouse_clicks }, { APP, 1 })
	end)
end)
