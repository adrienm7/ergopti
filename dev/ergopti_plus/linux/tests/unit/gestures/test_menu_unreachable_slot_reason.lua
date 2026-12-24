--- tests/unit/gestures/test_menu_unreachable_slot_reason.lua

--- ==============================================================================
--- MODULE: An Unreachable Gesture Slot Row Stays Short
--- DESCRIPTION:
--- A slot this touchpad cannot express (five fingers on a pad that counts
--- three) was greyed with the whole platform reason in its label, about 170
--- characters, for each of the twenty such rows: the Gestures menu grew as
--- wide as a paragraph (gesture-row-short-reason). The provider now hands the
--- reason as a key, so the shared renderer ends the label with the reason's
--- head only and keeps the whole reason as the row's tooltip, which the Linux
--- tray draws in inert rows below it.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A gesture manager with one reachable and one unreachable slot.
--- @return table
local function fake_gestures()
	return {
		DEFAULT_GESTURES = { tap_3 = "none", swipe_5_up = "none" },
		DEFAULT_MODES = {},
		is_enabled = function() return true end,
		is_reading = function() return false end,
		touchpad = function() return { max_fingers = 3 } end,
		slot_label = function(slot) return "slot " .. slot end,
		get_action = function() return "none" end,
		get_action_label = function() return "none" end,
	}
end

--- Every rendered row, depth first.
--- @param rows table
--- @param out table
--- @return table
local function flatten(rows, out)
	for _, row in ipairs(rows or {}) do
		out[#out + 1] = row
		if type(row.menu) == "table" then flatten(row.menu, out) end
	end
	return out
end

helpers.describe("gesture slot the touchpad cannot express (gesture-row-short-reason)", function()
	helpers.it("ends the greyed row with the reason's head and keeps the whole reason as its tooltip", function()
		local i18n = require("core.i18n.engine.i18n")
		local reason = i18n.get("platform_reason.touchpad_cannot_count_that_many")
		local head = reason:match("^([^:：]+)[:：]")
		helpers.assert_type(head, "string", "the reason opens with a head before its colon")
		head = head:gsub("%s+$", "")
		local built = require("gestures.ui.menu.gestures").build({ gestures = fake_gestures(), state_getters = {} })
		helpers.assert_type(built, "table", "the Gestures menu builds")
		helpers.assert_type(built.submenu, "table", "the Gestures group carries its rows")
		local greyed = nil
		for _, row in ipairs(flatten(built.submenu, {})) do
			if type(row.title) == "string" and row.title:find("slot swipe_5_up", 1, true) == 1 then greyed = row end
		end
		helpers.assert_type(greyed, "table", "the unreachable slot is drawn, not hidden")
		helpers.assert_eq(greyed.title, "slot swipe_5_up — " .. head)
		helpers.assert_true(greyed.disabled == true, "the row is greyed")
		helpers.assert_eq(greyed.tooltip, reason, "the whole reason stays reachable")
	end)
end)

-- Field report 2026-12-19: every two-finger row was editable while the desktop
-- scrolled or right-clicked on the same touches.
helpers.describe("a two-finger gesture row the desktop owns (two-finger-held)", function()
	helpers.it("is greyed with its reason and still shows the stored binding", function()
		local i18n = require("core.i18n.engine.i18n")
		local reason = i18n.get("platform_reason.linux_desktop_owns_two_finger_gestures")
		local head = reason:match("^([^:：]+)[:：]")
		helpers.assert_type(head, "string", "the reason opens with a head before its colon")
		head = head:gsub("%s+$", "")
		local gestures = fake_gestures()
		gestures.DEFAULT_GESTURES = { tap_2 = "none", swipe_2_up = "none", tap_3 = "none" }
		gestures.touchpad = function() return { max_fingers = 5 } end
		gestures.get_action = function(slot) return slot == "swipe_2_up" and "tab_next" or "none" end
		gestures.get_action_label = function(action) return "action " .. action end
		local built = require("gestures.ui.menu.gestures").build({ gestures = gestures, state_getters = {} })
		helpers.assert_type(built, "table", "the Gestures menu builds")
		local rows = {}
		for _, row in ipairs(flatten(built.submenu, {})) do
			if type(row.title) == "string" then rows[row.title] = row end
		end
		for _, title in ipairs({ "slot swipe_2_up → action tab_next — " .. head, "slot tap_2 → action none — " .. head }) do
			helpers.assert_type(rows[title], "table", title)
			helpers.assert_true(rows[title].disabled == true, "greyed: " .. title)
			helpers.assert_eq(rows[title].tooltip, reason, "the whole reason stays reachable")
		end
		helpers.assert_type(rows["slot tap_3 → action none"], "table", "a three-finger row stays editable")
		helpers.assert_true(rows["slot tap_3 → action none"].disabled ~= true)
	end)
end)
