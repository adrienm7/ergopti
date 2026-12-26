--- _shared/tests/lua/keyboard/tap_hold_small_rules_contract.lua

--- ==============================================================================
--- MODULE: Tap-Hold Small Rules Contract
--- DESCRIPTION:
--- The shared rules of a few lines each: the lone tap window, the one-shot
--- timeout and Shift, the labels of a key combination and the two notices.
--- ==============================================================================

local LoneTap = require("tap_hold.engine.lone_tap")
local Timeout = require("tap_hold.engine.one_shot_timeout")
local Labels = require("tap_hold.engine.combination_labels")
local Shift = require("tap_hold.engine.one_shot_shift_core")
local DanceNotice = require("tap_hold.engine.tap_dance_notice")
local HoldNotice = require("tap_hold.engine.unknown_hold_notice")

local M = {}

--- Runs a call that must raise, and answers its message without the place, and
--- whether that place is in this file.
local function refusal(helpers, call)
	local ok, err = pcall(function()
		local result = call()
		return result
	end)
	helpers.assert_eq(ok, false)
	local text = tostring(err)
	return text:match(":%d+: (.*)$") or text, text:find("tap_hold_small_rules_contract", 1, true) ~= nil
end

local function timing_cases(helpers)
	helpers.it("gives a lone modifier the wider window, and only it", function()
		helpers.assert_eq(LoneTap.tap_max_ms(200, true, 300), 300)
		helpers.assert_eq(LoneTap.tap_max_ms(200, false, 300), 200)
		helpers.assert_eq(LoneTap.tap_max_ms(200, true, 0), 200)
		helpers.assert_eq(LoneTap.validate(0), 0)
		helpers.assert_eq(LoneTap.validate(350), 350)
		helpers.assert_throws(function() LoneTap.validate(-1) end)
	end)

	helpers.it("offers the declared windows in order, each one checked", function()
		helpers.assert_eq(LoneTap.choices({ preset_values = { 0, 250 } }), { 0, 250 }, "two windows are enough")
		local feature = { preset_values = { 0, 250, 400 } }
		local choices = LoneTap.choices(feature)
		helpers.assert_eq(choices, { 0, 250, 400 })
		helpers.assert_true(choices ~= feature.preset_values, "a copy")
		for _, bad in ipairs({ {}, { preset_values = 3 }, { preset_values = { 0 } } }) do
			local text = refusal(helpers, function() return LoneTap.choices(bad) end)
			helpers.assert_eq(text, "tap_holds.lone_modifier_tap_max_ms declares no preset_values in the manifest")
		end
		helpers.assert_eq(select(1, refusal(helpers, function() return LoneTap.choices(nil) end)),
			"tap_holds.lone_modifier_tap_max_ms declares no preset_values in the manifest")
		helpers.assert_throws(function() LoneTap.choices({ preset_values = { 0, -3 } }) end)
	end)

	helpers.it("admits a one-shot timeout of 0, no limit, or whole milliseconds", function()
		helpers.assert_eq(Timeout.NO_LIMIT_MS, 0)
		helpers.assert_eq(Timeout.validate(0), 0)
		helpers.assert_eq(Timeout.validate(1), 1)
		helpers.assert_eq(Timeout.is_valid(2147483647), true)
		helpers.assert_eq(Timeout.is_valid(-1), false)
		helpers.assert_eq(Timeout.is_valid(1.5), false)
		helpers.assert_eq(Timeout.is_unlimited(0), true)
		helpers.assert_eq(Timeout.is_unlimited(1), false)
		local text, here = refusal(helpers, function() return Timeout.validate(-1) end)
		helpers.assert_eq(text,
			"tap_holds.sticky_timeout_ms must be 0 (no time limit) or a positive whole number of milliseconds, got -1")
		helpers.assert_true(here, "the refusal names the caller")
	end)

	helpers.it("gives an arm its deadline", function()
		helpers.assert_eq(Timeout.deadline(10, 0), math.huge)
		helpers.assert_eq(Timeout.deadline(10, 5), 15)
		helpers.assert_eq(Timeout.deadline(0, 1), 1)
		for _, case in ipairs({ { "1", 5 }, { 1, "5" }, { 1, -1 }, { 1, math.huge } }) do
			local text = refusal(helpers, function() return Timeout.deadline(case[1], case[2]) end)
			helpers.assert_eq(text, "a one-shot deadline needs a clock and an admitted timeout")
		end
	end)
end

local function shift_cases(helpers)
	helpers.it("spends an armed Shift on editing keys without shifting them", function()
		for _, control in ipairs({ "backspace", "enter", "delete", "tab", "escape" }) do
			helpers.assert_eq(Shift.spends_unshifted(control), true, control)
		end
		helpers.assert_eq(Shift.spends_unshifted("space"), false)
		helpers.assert_eq(Shift.spends_unshifted(nil), false)
	end)

	helpers.it("shifts the key when the layout can, else types the result", function()
		local function special(text) return text == "★" and "special" or nil end
		local asked
		local function can(title) asked = title; return title == "A" end
		helpers.assert_eq({ Shift.resolve("★", special, can) }, { "text", "special" })
		helpers.assert_eq({ Shift.resolve("a", special, can) }, { "shift", "A" })
		helpers.assert_eq(asked, "A")
		helpers.assert_eq({ Shift.resolve("é", special, can) }, { "text", "É" })
		asked = nil
		helpers.assert_eq({ Shift.resolve("1", special, can) }, {})
		helpers.assert_eq(asked, nil)
	end)
end

local CATALOGUE = {
	{ id = "a", label_key = "key.a", hand = "left" },
	{ id = "b", label_key = "key.b", hand = "right" },
}

local function label_cases(helpers)
	local function translate(key) return ({ ["key.a"] = "Alpha", ["key.b"] = "Beta" })[key] end

	helpers.it("names an ordered pair from the catalogue, grouped by its first key", function()
		helpers.assert_eq(Labels.resolve(CATALOGUE, "b", "a", translate),
			{ group_id = "b", group_label = "Beta", label = "Beta + Alpha", hand = "right" })
	end)

	helpers.it("refuses a key or a name it does not have", function()
		for _, pair in ipairs({ { "a", "z" }, { "z", "a" } }) do
			local text, here = refusal(helpers, function() return Labels.resolve(CATALOGUE, pair[1], pair[2], translate) end)
			helpers.assert_eq({ text, here }, { "combination labels require two catalogued physical keys", true })
		end
		for _, bad in ipairs({ { "", "B" }, { "A", "" }, { 1, "B" }, { "A", 1 } }) do
			local text, here = refusal(helpers, function()
				return Labels.resolve(CATALOGUE, "a", "b", function(key) return key == "key.a" and bad[1] or bad[2] end)
			end)
			helpers.assert_eq({ text, here }, { "combination labels require two non-empty translated key names", true })
		end
	end)

	helpers.it("sums up the assigned slots in menu order", function()
		helpers.assert_eq(Labels.summary({ chord = "C", tap = "T", hold = "H" }, "Empty"), "T / H / C")
		helpers.assert_eq(Labels.summary({ hold = "H" }, "Empty"), "H")
		helpers.assert_eq(Labels.summary({}, "Empty"), "Empty")
		local cases = {
			{ nil, "Empty", "a pair summary needs its slot labels" },
			{ {}, "", "a pair summary needs a non-empty empty word" },
			{ {}, 3, "a pair summary needs a non-empty empty word" },
			{ { tap = "" }, "Empty", "the tap label of a pair summary must be a non-empty string" },
			{ { hold = 3 }, "Empty", "the hold label of a pair summary must be a non-empty string" },
		}
		for _, case in ipairs(cases) do
			local text, here = refusal(helpers, function() return Labels.summary(case[1], case[2]) end)
			helpers.assert_eq({ text, here }, { case[3], true })
		end
	end)
end

--- Sends one notice against doubles of the key names, the translator, the
--- notifier and the logger, and answers what they were asked.
--- @param doubles table { label = any, raise = boolean, send = function|false|"missing" }
local function notice(doubles, send)
	local seen = { warned = {} }
	local names = {
		["platform.input.keycodes.key_names"] = { label = function(key_id, driver, translate)
			seen.asked = { key_id, driver, translate("probe") }
			if doubles.raise then error("no name") end
			return doubles.label
		end },
		["platform.system.notifier"] = doubles.send ~= "missing" and { send = doubles.send or function(message, options)
			seen.message, seen.options = message, options
			return true
		end } or {},
		["core.i18n.engine.i18n"] = { get = function(key) return "{1} {2} " .. key end },
	}
	local saved = {}
	for name, double in pairs(names) do
		saved[name] = package.loaded[name]
		package.loaded[name] = double
	end
	local logger = { warn = function(tag, format, ...) seen.warned = { tag, string.format(format, ...) } end }
	local ok, err = pcall(send, logger, function(key) return "{1}:{2}:{3} " .. key end)
	for name in pairs(names) do package.loaded[name] = saved[name] end
	assert(ok, err)
	return seen
end

local OPTIONS = { kind = "warning" }

local function notice_cases(helpers)
	helpers.it("names the key, the field and the limit of a dance too long", function()
		local seen = notice({ label = "Caps %1" }, function(logger, translate)
			DanceNotice.notify_limit("caps_lock", "tap_9_action", 3, "linux", OPTIONS, translate, logger, "tag")
		end)
		helpers.assert_eq(seen.message, "Caps %1:tap_9_action:3 notify.tap_dance_too_many_taps")
		helpers.assert_eq(seen.asked, { "caps_lock", "linux", "{1}:{2}:{3} probe" })
		helpers.assert_true(seen.options == OPTIONS, "the caller's options")
		helpers.assert_eq(seen.warned, {})
	end)

	helpers.it("names a key without a label by its id", function()
		for _, doubles in ipairs({ { label = 4 }, { raise = true, label = "x" }, {} }) do
			local seen = notice(doubles, function(logger, translate)
				DanceNotice.notify_risky("space", "macos", OPTIONS, translate, logger, "tag")
			end)
			helpers.assert_eq(seen.message, "space:{2}:{3} notify.tap_dance_risky_key")
			local unknown = notice(doubles, function(logger)
				HoldNotice.notify("alt_gr", "Maj %2", "linux", OPTIONS, logger, "tag")
			end)
			helpers.assert_eq(unknown.message, "alt_gr Maj %2 notify.tap_hold_unknown_hold_modifier")
		end
		local seen = notice({ label = "AltGr" }, function(logger)
			HoldNotice.notify("alt_gr", "Maj", "linux", OPTIONS, logger, "tag")
		end)
		helpers.assert_eq(seen.message, "AltGr Maj notify.tap_hold_unknown_hold_modifier")
		helpers.assert_true(seen.options == OPTIONS)
		helpers.assert_eq(seen.warned, {})
	end)

	helpers.it("says in the log that a notice was not shown", function()
		local broken = {
			{ send = "missing" },
			{ send = function() return false end },
			{ send = function() return nil end },
		}
		for _, doubles in ipairs(broken) do
			local seen = notice(doubles, function(logger, translate)
				DanceNotice.notify_risky("space", "linux", OPTIONS, translate, logger, "tag")
			end)
			helpers.assert_eq(seen.warned, { "tag", "The tap-dance notice for 'space' was not shown." })
			seen = notice(doubles, function(logger)
				HoldNotice.notify("alt_gr", "Maj", "linux", OPTIONS, logger, "tag")
			end)
			helpers.assert_eq(seen.warned, { "tag", "The unknown hold notice for 'alt_gr' was not shown." })
		end
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	helpers.describe("tap-hold small rules (" .. driver .. ") (tap-hold-small-rules)", function()
		timing_cases(helpers)
		shift_cases(helpers)
		label_cases(helpers)
		notice_cases(helpers)
	end)
end

return M
