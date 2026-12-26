--- tests/unit/hotstrings/engine/injector/test_insertion_policy_output.lua

--- ==============================================================================
--- MODULE: Insertion Policy on the Linux Output
--- DESCRIPTION:
--- Reads the evdev events the injector writes under the shipped insertion rules:
--- a multi-line expansion in a chat application is one paste and never an Enter,
--- with or without a clipboard; a short text there is typed one key at a time;
--- a terminal and an ordinary application keep the keys they had
--- (insertion-policy).
--- ==============================================================================

local helpers = require("tests.helpers")
local EvdevCodes = require("platform.input.evdev_codes")
local Policy = require("hotstrings.engine.matcher.insertion_policy")

local LAYOUT = {
	["a"] = { keycode = 16, level = 1, mods = {} },
	["b"] = { keycode = 48, level = 1, mods = {} },
}

local NAMES = {
	[16] = "a", [48] = "b", [EvdevCodes.KEY_BACKSPACE] = "bs", [EvdevCodes.KEY_ENTER] = "enter",
	[EvdevCodes.KEY_LEFTSHIFT] = "shift", [EvdevCodes.KEY_LEFT] = "left",
}

--- Loads the injector focused on `app`, over a clipboard that works or refuses.
--- @param app string Application identity.
--- @param clipboard_works boolean
--- @return table injector
--- @return table log Presses, pastes and waits in order.
local function load(app, clipboard_works)
	package.loaded["layouts.adapters.xkb_capture"] = nil
	require("layouts.adapters.xkb_capture").caps_locked = function() return false end
	helpers.load_module("layouts.adapters.keyboard_layout")._set_table_for_test(LAYOUT)
	local log = {}
	local clipboard = require("clipboard.adapters.clipboard")
	clipboard.is_available = function() return true end
	clipboard.paste_text = function(text)
		if clipboard_works then log[#log + 1] = "paste(" .. text .. ")" end
		return clipboard_works
	end
	clipboard.new_paste_stage = function(text)
		return {
			prepare = function() return clipboard_works end,
			paste = function() log[#log + 1] = "paste(" .. text .. ")"; return true end,
			close = function() return true end,
		}
	end
	clipboard.paste_keycode = function() return 47 end
	package.loaded["hotstrings.engine.injector"] = nil
	local injector = require("hotstrings.engine.injector")
	injector._set_uinput({
		is_open = function() return true end,
		sync = function() return true end,
		emit = function(code, value)
			if value == 1 then log[#log + 1] = NAMES[code] or tostring(code)
			elseif code == EvdevCodes.KEY_LEFTSHIFT then log[#log + 1] = "shift-up" end
			return true
		end,
	})
	injector._set_nanosleep_for_test(function() log[#log + 1] = "wait" end)
	injector.set_erase_pacing(function() return app == "org.kde.konsole" end)
	injector.set_insertion_rule(function() return Policy.shipped("linux").rule(app) end)
	return injector, log
end

local function done()
	for _, name in ipairs({ "layouts.adapters.xkb_capture", "hotstrings.engine.injector",
		"clipboard.adapters.clipboard", "layouts.adapters.keyboard_layout" }) do package.loaded[name] = nil end
end

--- The log without its waits.
local function keys(log)
	local out = {}
	for _, entry in ipairs(log) do if entry ~= "wait" then out[#out + 1] = entry end end
	return table.concat(out, " ")
end

--- Fires a parsed output and returns the injector's log.
local function fire(app, output, clipboard_works, terminator)
	local injector, log = load(app, clipboard_works)
	local result = injector.inject_tokens(2, require("hotstrings.engine.output_tokens").parse(output).tokens, false, terminator)
	helpers.assert_true(result.ok, tostring(result.error))
	done()
	return log
end

helpers.describe("insertion policy on the Linux output (insertion-policy)", function()
	helpers.it("(insertion-policy) pastes a multi-line expansion once in WhatsApp and never presses Enter", function()
		helpers.assert_eq(keys(fire("com.rtosta.zapzap", "a{Enter}b", true)), "bs bs paste(a\nb)")
	end)

	helpers.it("(insertion-policy) types soft line breaks in WhatsApp when the clipboard is refused", function()
		helpers.assert_eq(keys(fire("com.rtosta.zapzap", "a{Enter}b", false)), "bs bs a shift enter shift-up b")
	end)

	helpers.it("(insertion-policy) never sends on an Enter that ends the output", function()
		helpers.assert_eq(keys(fire("com.slack.Slack", "a{Enter}", true)), "bs bs paste(a\n)")
		helpers.assert_eq(keys(fire("com.slack.Slack", "a{Enter}", false)), "bs bs a shift enter shift-up")
	end)

	helpers.it("(insertion-policy) keeps the soft break around other keys", function()
		helpers.assert_eq(keys(fire("com.slack.Slack", "a{Enter}b{Left}{Enter}", true)),
			"bs bs paste(a\nb) left shift enter shift-up")
	end)

	helpers.it("(insertion-policy) still presses the Enter the user typed to complete the trigger", function()
		helpers.assert_eq(keys(fire("com.slack.Slack", "a{Enter}b", true, "\n")), "bs bs paste(a\nb) enter")
	end)

	helpers.it("(insertion-policy) presses Enter between the lines of a terminal", function()
		helpers.assert_eq(keys(fire("org.kde.konsole", "a{Enter}b", true)), "bs bs a enter b")
	end)

	helpers.it("(insertion-policy) keeps the Enter that ends a single line elsewhere", function()
		helpers.assert_eq(keys(fire("org.mozilla.firefox", "a{Enter}", true)), "bs bs a enter")
	end)

	helpers.it("(insertion-policy) waits after each key only where fast keys are lost", function()
		for app, waits in pairs({ ["com.rtosta.zapzap"] = 4, ["org.mozilla.firefox"] = 0 }) do
			local injector, log = load(app, true)
			helpers.assert_true(injector.inject(2, "ab").ok)
			done()
			helpers.assert_eq(keys(log), "bs bs a b")
			helpers.assert_eq(#log - 4, waits, app .. ": waits")
		end
	end)

	helpers.it("(insertion-policy) treats a template's {enter} as a line break and {key:enter} as the key", function()
		local enter = { chord = { mods = {}, key = EvdevCodes.KEY_ENTER } }
		local injector, log = load("com.slack.Slack", true)
		helpers.assert_true(injector.inject_template(1, { { text = "a" }, { line_break = true }, { text = "b" }, enter }).ok)
		done()
		helpers.assert_eq(keys(log), "bs paste(a\nb) enter")
	end)

	helpers.it("(insertion-policy) types as before when the rule cannot be read", function()
		local injector, log = load("com.slack.Slack", true)
		injector.set_insertion_rule(function() error("focus unreadable") end)
		helpers.assert_true(injector.inject(1, "ab").ok)
		done()
		helpers.assert_eq(keys(log), "bs a b")
	end)
end)
