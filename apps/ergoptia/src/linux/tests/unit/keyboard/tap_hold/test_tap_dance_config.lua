--- tests/unit/keyboard/tap_hold/test_tap_dance_config.lua

--- ==============================================================================
--- MODULE: Tap-Dance Configuration (Linux)
--- DESCRIPTION:
--- The tap-dance slots of the user's tap_hold.toml: written, read back, refused
--- past the shared maximum, and laid over the shipped defaults.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fields = require("tap_hold.engine.tap_dance_fields")
local DanceConfig = require("tap_hold.engine.dance_config")
local Session = require("tests.support.keyboard.tap_dance_session")
local with_session, HEAD = Session.with_session, Session.HEAD
local MAX = require("tap_hold.engine.loader").tap_dance_fields().max_count

local DOWN, UP = 1, 0
local CAPS, LCTRL, LSHIFT, ENTER, ESC = 58, 29, 42, 28, 1

helpers.describe("tap dance: the shared file on Linux", function()
	helpers.it("(tap-dance-config) writes a slot, reads it back canonical, and removes it", function()
		with_session(HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\nhold_modifier = "ctrl"\n', function(drive, s)
			local Writer = Session.writer(s)
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "tap_action_2", "caps_word"))
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "hold_after_taps_1", "Shift + CTRL"))
			local handle = assert(io.open(s.tap_path, "r"))
			local text = handle:read("*a")
			handle:close()
			helpers.assert_contains(text, 'tap_action_2 = "caps_word"')
			helpers.assert_contains(text, 'hold_after_taps_1 = "ctrl+shift"')
			local engine = s.manager.configuration_snapshot().engine
			helpers.assert_true(engine.dances ~= nil and engine.dances[CAPS] ~= nil, "the reload builds the dance")
			helpers.assert_eq(Writer.set_dance_slot("caps_lock", "tap_action_0", "copy"), false)
			helpers.assert_eq(Writer.set_dance_slot("caps_lock", "tap_action_2", "no_such_action"), false)
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "tap_action_2", ""))
			helpers.assert_true(Writer.set_dance_slot("caps_lock", "hold_after_taps_1", ""))
			engine = s.manager.configuration_snapshot().engine
			helpers.assert_nil(engine.dances, "without a slot the key is an ordinary tap-hold again")
		end)
	end)

	helpers.it("(tap-dance-query) tells a key that dances apart, its single tap staying native", function()
		with_session(HEAD .. '[tap_hold.keys.left_shift]\ntap_action = ""\ntap_action_2 = "copy"\n'
			.. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\nhold_modifier = "ctrl"\n', function(_, s)
			helpers.assert_true((s.manager.get_tap_action("left_shift") or "") == "", "its tap says nothing of the dance")
			helpers.assert_eq(s.manager.has_tap_dance("left_shift"), true)
			helpers.assert_eq(s.manager.has_tap_dance("caps_lock"), false, "a tap and a hold are no dance")
			helpers.assert_eq(s.manager.has_tap_dance("no_such_key"), false)
			helpers.assert_eq(s.manager.has_tap_dance(nil), false)
		end)
	end)

	helpers.it("(claims-tap) a tap or a dance slot claims the taps, a hold alone does not", function()
		with_session(HEAD .. '[tap_hold.keys.left_shift]\ntap_action = "copy"\nhold_modifier = "shift"\n'
			.. '[tap_hold.keys.right_shift]\nhold_modifier = "shift"\ntap_action_2 = "cut"\n'
			.. '[tap_hold.keys.left_ctrl]\nhold_modifier = "ctrl"\n', function(_, s)
			helpers.assert_eq(s.manager.claims_tap("left_shift"), true, "a tap action")
			helpers.assert_eq(s.manager.claims_tap("right_shift"), true, "a dance with no single tap")
			helpers.assert_eq(s.manager.claims_tap("left_ctrl"), false, "a hold alone")
			helpers.assert_eq(s.manager.claims_tap("left_alt"), false, "a key left alone")
		end)
	end)

	helpers.it("(tap-dance-config) ignores a slot that is not a string and keeps the key", function()
		local text = HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\ntap_action_2 = 3\n'
		with_session(text, function(drive, s)
			local loaded = s.manager.configuration_snapshot()
			helpers.assert_nil(loaded.engine.dances)
			local rows = drive({ { CAPS, DOWN, 0 }, { CAPS, UP, 50 } })
			helpers.assert_eq(rows, ENTER .. ":1 " .. ENTER .. ":0")
		end)
	end)

	helpers.it("(tap-dance-max) runs the maximum, refuses one past it with a notice and keeps the key", function()
		local real_notify, told = DanceConfig.notify_limit, {}
		DanceConfig.notify_limit = function(key_id, field, max_count) told[#told + 1] = key_id .. " " .. field .. " " .. max_count end
		local ok, err = pcall(with_session, HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "enter"\n'
			.. "tap_action_" .. MAX .. ' = "escape"\ntap_action_' .. (MAX + 1) .. ' = "copy"\nhold_after_taps_' .. MAX .. ' = "ctrl"\n',
			function(drive, s)
				local dance = s.manager.configuration_snapshot().engine.dances[CAPS]
				helpers.assert_eq(dance.shape.last, MAX, "the count past the maximum configures nothing")
				local rows
				for press = 1, MAX do rows = drive({ { CAPS, DOWN, press * 100 }, { CAPS, UP, press * 100 + 50 } }) end
				helpers.assert_eq(rows, ESC .. ":1 " .. ESC .. ":0", "the last count fires")
			end)
		DanceConfig.notify_limit = real_notify
		if not ok then error(err, 0) end
		table.sort(told)
		helpers.assert_eq(told, { "caps_lock hold_after_taps_" .. MAX .. " " .. MAX,
			"caps_lock tap_action_" .. (MAX + 1) .. " " .. MAX })
	end)
end)

local Loader = require("tap_hold.engine.loader")
local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")

--- Loads `keys` as the user's file over the shipped defaults (inherited or
--- not) and returns the keys in force and the risky keys the user was told of.
local function load(keys, inherit)
	local Logger = require("core.logger.engine.shim")
	local real_notify, real_warn = DanceConfig.notify_risky, Logger.warn
	local told, warned = {}, {}
	DanceConfig.notify_risky = function(key_id) told[#told + 1] = key_id end
	Logger.warn = function(_, format, ...) warned[#warned + 1] = string.format(format, ...) end
	local ok, loaded = pcall(Loader.load_document, DEFAULTS, { _meta = { schema_version = 1 },
		tap_hold = { inherit_defaults = inherit, keys = keys } }, nil, "tap_hold.toml")
	DanceConfig.notify_risky, Logger.warn = real_notify, real_warn
	if not ok then error(loaded, 0) end
	return loaded.keys, told, warned
end

helpers.describe("tap dance: the shipped defaults and the user's file (tap-dance-defaults)", function()
	helpers.it("Left Shift copies then cuts, Left Ctrl pastes then pastes plain, and both stay modifiers", function()
		local keys, told = load({}, true)
		local shift, ctrl = keys.left_shift, keys.left_ctrl
		helpers.assert_eq({ shift.tap_action, shift.tap_action_2, shift.hold_modifier, shift.hold_after_taps_1 },
			{ "copy", "cut", "shift", "shift" })
		helpers.assert_eq({ ctrl.tap_action, ctrl.tap_action_2, ctrl.hold_modifier, ctrl.hold_after_taps_1 },
			{ "paste", "paste_plain", "ctrl", "ctrl" })
		helpers.assert_eq(told, {}, "the shipped defaults raise no warning")
	end)

	helpers.it("cuts on two Shift taps and pastes plain on two left Ctrl taps", function()
		with_session("[_meta]\nschema_version = 1\n[tap_hold]\ninherit_defaults = true\n", function(drive)
			local function twice(code, at)
				local _, actions = drive({ { code, DOWN, at }, { code, UP, at + 60 }, { code, DOWN, at + 180 }, { code, UP, at + 240 } })
				return actions
			end
			helpers.assert_eq(twice(LSHIFT, 0), "copy cut", "a copy the cut replaces")
			helpers.assert_eq(twice(LCTRL, 2000), "paste_plain", "and no paste before the plain one")
		end)
	end)

	helpers.it("ships no tap dance on a key often pressed several times in a row", function()
		local fields = Loader.tap_dance_fields()
		for key_id, entry in pairs(Loader.preset_keys(DEFAULTS)) do
			helpers.assert_true(not (fields.risky[key_id] and Fields.has_slot(fields, entry)), key_id)
		end
		for _, key_id in ipairs({ "backspace", "delete", "enter", "space", "tab", "arrow_left", "page_down" }) do
			helpers.assert_true(fields.risky[key_id] == true, key_id .. " is listed")
		end
	end)
end)

helpers.describe("tap dance: the user's file over the defaults (tap-dance-defaults)", function()
	helpers.it("warns of a risky key in the log at each load and tells it once", function()
		local entry = { tap_action_2 = "copy" }
		local _, told, warned = load({ delete = entry })
		helpers.assert_eq(told, { "delete" })
		helpers.assert_true(table.concat(warned, "\n"):find("'delete' can run by accident", 1, true) ~= nil, "the log names the key")
		_, told, warned = load({ delete = entry })
		helpers.assert_eq(told, {}, "one notice per run")
		helpers.assert_true(table.concat(warned, "\n"):find("'delete' can run by accident", 1, true) ~= nil)
		_, told = load({ caps_lock = { tap_action = "enter", tap_action_2 = "copy" }, enter = { tap_action = "copy" },
			tab = { tap_action_2 = "copy", enabled = false } })
		helpers.assert_eq(told, {}, "nor for another key, a single tap or a key switched off")
	end)

	helpers.it("keeps the shipped dance only on a key that still does what is shipped", function()
		helpers.assert_nil(load({ left_shift = { tap_action = "enter" } }, true).left_shift.tap_action_2)
		helpers.assert_nil(load({ left_shift = { hold_modifier = "" } }, true).left_shift.tap_action_2)
		helpers.assert_eq(load({ left_shift = { tap_action = "copy" } }, true).left_shift.tap_action_2, "cut")
		helpers.assert_eq(load({ left_shift = { tap_action = "enter", tap_action_2 = "copy" } }, true).left_shift.tap_action_2, "copy")
		helpers.assert_nil(load({ left_shift = { tap_action_2 = "" } }, true).left_shift.tap_action_2, "an empty slot switches it off")
	end)

	helpers.it("a slot switched off in the menu stays off over the inherited defaults", function()
		with_session("[_meta]\nschema_version = 1\n[tap_hold]\ninherit_defaults = true\n", function(_, s)
			local Writer = Session.writer(s)
			helpers.assert_true(s.manager.configuration_snapshot().engine.dances[LSHIFT] ~= nil, "shipped")
			helpers.assert_true(Writer.set_dance_slot("left_shift", "tap_action_2", ""))
			helpers.assert_true(Writer.set_dance_slot("left_shift", "hold_after_taps_1", ""))
			helpers.assert_nil(s.manager.configuration_snapshot().engine.dances[LSHIFT], "off, with its wait")
		end)
	end)
end)

helpers.describe("tap dance: the notices of the user's file", function()
	helpers.it("the notices reach the notifier with their text filled (tap-dance-notice-text)", function()
		local i18n = require("core.i18n.engine.i18n")
		local function translate(key) return i18n.get(key) end
		require("tests.lua.keyboard.tap_dance_notice_contract").run(helpers,
			function(key_id, field, max_count) DanceConfig.notify_limit(key_id, field, max_count, translate) end,
			function(key_id) DanceConfig.notify_risky(key_id, translate) end, i18n)
	end)
end)
