--- tests/unit/shortcuts/manager/test_caps_word_endings.lua

--- ==============================================================================
--- MODULE: What Ends CapsWord (Linux shortcuts)
--- DESCRIPTION:
--- A checked delimiter, key, tap action, pointer or touch ends the session; a
--- repeat, an unchecked kind or anything while CapsWord is off does not.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")

--- Runs body with CapsWord on under the given settings.
local function with_session(settings, body)
	Fixture.with(nil, function(world, manager)
		world.policy = Fixture.compile(world.auto_off, settings)
		helpers.assert_eq(manager.toggle_caps_word(), true)
		body(world, manager)
	end)
end

local function ended(world, manager, why)
	helpers.assert_eq(manager.is_caps_word_active(), false)
	helpers.assert_eq(world.hook.releases, 1)
	helpers.assert_true(world.logged("info", "CapsWord: OFF (" .. why .. ")."), why)
end

helpers.describe("shortcuts manager: CapsWord off", function()
	helpers.it("observes nothing", function()
		Fixture.with(nil, function(world, manager)
			helpers.assert_eq(manager.caps_word_observe_text(" "), false)
			helpers.assert_eq(manager.caps_word_observe_control("left"), false)
			helpers.assert_eq(manager.caps_word_observe_action("backspace"), false)
			helpers.assert_eq(manager.caps_word_observe_pointer("left_click"), false)
			helpers.assert_eq(manager.caps_word_observe_touch("frame"), false)
			helpers.assert_eq(manager.caps_word_observe_pointer_event("motion"), false)
			helpers.assert_eq(world.hook.releases, 0)
		end)
	end)
end)

helpers.describe("shortcuts manager: CapsWord typed text and keys", function()
	helpers.it("a checked delimiter ends it, a letter does not", function()
		with_session(nil, function(world, manager)
			helpers.assert_eq(manager.caps_word_observe_text("a"), false)
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(manager.caps_word_observe_text(" "), true)
			ended(world, manager, "delimiter typed")
		end)
	end)

	helpers.it("a checked key ends it", function()
		with_session(nil, function(world, manager)
			helpers.assert_eq(manager.caps_word_observe_control("left"), true)
			ended(world, manager, "key left")
		end)
	end)

	helpers.it("a held key decides once", function()
		with_session(nil, function(_, manager)
			helpers.assert_eq(manager.caps_word_observe_control("left", { repeated = true }), false)
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(manager.caps_word_observe_control("left", { repeated = false }), true)
		end)
	end)

	helpers.it("a chord ends it only with a shortcut modifier", function()
		with_session(nil, function(world, manager)
			helpers.assert_eq(manager.caps_word_observe_control("shortcut", { mods = { shift = true } }), false)
			helpers.assert_eq(manager.caps_word_observe_control("shortcut"), false)
			helpers.assert_eq(manager.caps_word_observe_control("shortcut", { mods = { ctrl = true } }), true)
			ended(world, manager, "key shortcut")
		end)
	end)

	helpers.it("the modifiers of a key make it a shortcut", function()
		with_session({ keys = { shortcut = false } }, function(_, manager)
			helpers.assert_eq(manager.caps_word_observe_control("left", { mods = { ctrl = true } }), false)
			helpers.assert_eq(manager.caps_word_observe_control("left", { mods = {} }), true)
		end)
	end)

	for _, key in ipairs({ "pageup", "pagedown" }) do
		helpers.it(key .. " follows the navigation box", function()
			with_session({ keys = { other_key = false } }, function(world, manager)
				helpers.assert_eq(manager.caps_word_observe_control(key), true)
				ended(world, manager, "key " .. key)
			end)
			with_session({ keys = { navigation = false } }, function(_, manager)
				helpers.assert_eq(manager.caps_word_observe_control(key), false)
			end)
		end)
	end

	helpers.it("a tap action ends it by its box", function()
		with_session(nil, function(world, manager)
			helpers.assert_eq(manager.caps_word_observe_action("send_text"), false)
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(manager.caps_word_observe_action("backspace"), true)
			ended(world, manager, "action backspace")
		end)
	end)
end)

helpers.describe("shortcuts manager: CapsWord pointer and touch", function()
	local InputEvent = require("platform.input.event")

	helpers.it("a pointer of a checked kind ends it", function()
		with_session({ pointer = { right_click = false } }, function(world, manager)
			helpers.assert_eq(manager.caps_word_observe_pointer(nil), false)
			helpers.assert_eq(manager.caps_word_observe_pointer("right_click"), false)
			helpers.assert_eq(manager.caps_word_observe_pointer("left_click"), true)
			ended(world, manager, "pointer left_click")
		end)
	end)

	helpers.it("a button press ends it", function()
		with_session(nil, function(world, manager)
			helpers.assert_eq(manager.caps_word_observe_pointer_event("press", require("platform.input.evdev_codes").BTN_LEFT), true)
			ended(world, manager, "pointer left_click")
		end)
	end)

	helpers.it("a landing reported as a press waits for its report", function()
		with_session(nil, function(_, manager)
			helpers.assert_eq(manager.caps_word_observe_pointer_event("press", InputEvent.BTN_TOUCH), false)
			helpers.assert_eq(manager.is_caps_word_active(), true)
		end)
	end)

	helpers.it("motion ends it", function()
		for _, kind in ipairs({ "motion", "absolute_motion" }) do
			with_session(nil, function(world, manager)
				helpers.assert_eq(manager.caps_word_observe_pointer_event(kind), true)
				ended(world, manager, "pointer pointer_motion")
			end)
		end
	end)

	local function land(manager, source)
		manager.caps_word_observe_touch("contact", InputEvent.ABS_MT_TRACKING_ID, 4, source)
		return manager.caps_word_observe_touch("frame", nil, nil, source)
	end

	helpers.it("a finger that lands ends it, at the end of its report", function()
		with_session(nil, function(world, manager)
			helpers.assert_eq(manager.caps_word_observe_touch("contact", InputEvent.ABS_MT_TRACKING_ID, 4, "pad"), false)
			helpers.assert_eq(manager.caps_word_observe_touch("frame", nil, nil, "other"), false)
			helpers.assert_eq(manager.caps_word_observe_touch("frame", nil, nil, "pad"), true)
			ended(world, manager, "pointer gesture")
		end)
	end)

	helpers.it("a finger does not end it when gestures are unchecked", function()
		with_session({ pointer = { gesture = false } }, function(_, manager)
			helpers.assert_eq(land(manager, "pad"), false)
			helpers.assert_eq(manager.is_caps_word_active(), true)
		end)
	end)

	helpers.it("a report begun before the session does not count", function()
		Fixture.with(nil, function(_, manager)
			local Contacts = require("shortcuts.engine.caps_word_contacts")
			Contacts.landed("contact", InputEvent.ABS_MT_TRACKING_ID, 4, "pad")
			manager.toggle_caps_word()
			helpers.assert_eq(manager.caps_word_observe_touch("frame", nil, nil, "pad"), false)
			helpers.assert_eq(manager.is_caps_word_active(), true)
		end)
	end)
end)
