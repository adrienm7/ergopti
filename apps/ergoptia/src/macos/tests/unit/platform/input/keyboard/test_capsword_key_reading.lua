--- tests/unit/platform/input/keyboard/test_capsword_key_reading.lua

--- ==============================================================================
--- MODULE: CapsWord Key Reading Tests
--- DESCRIPTION:
--- What the running CapsWord makes of one key-down: which keys carry which name,
--- which modifiers the policy hears of, and which keys are not the hand's.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"keyboard.adapters.capsword_keys", "keyboard.engine.caps_word_auto_off",
	"hotstrings.engine.expander.control_sentinels", "platform.input.synthetic_input",
	"diagnostics.adapters.event_provenance",
}
local AUTOREPEAT = 8

--- Settings that end CapsWord on the given key kinds only, and on no delimiter.
local function policy_of(Policy, ...)
	local kinds = {}
	for _, kind in ipairs(Policy.KEY_KINDS) do kinds[kind] = false end
	for _, kind in ipairs({ ... }) do kinds[kind] = true end
	return assert(Policy.compile({
		idle_timeout_seconds = 0, terminators = { "enter" }, key_kinds = kinds, pointer = { left_click = false },
	}, { "left_click" }))
end

--- Runs `body` over a freshly loaded reader.
--- @param body function body(reader): { Keys, Policy, heard, cause(kinds, code, flags, options) }.
local function with_reader(body)
	helpers.with_stub_scope(MODULES, function()
		local reader = { heard = {} }
		package.loaded["platform.input.synthetic_input"] = { defer_after_callback = function() return true end }
		package.loaded["diagnostics.adapters.event_provenance"] = {
			is_owned = function(event) return event.owned end,
		}
		local Policy = require("keyboard.engine.caps_word_auto_off")
		reader.Policy = Policy
		-- The real policy answers; what it is told of the held modifiers is kept.
		package.loaded["keyboard.engine.caps_word_auto_off"] = setmetatable({
			ends_on_chord = function(policy, mods)
				reader.heard[#reader.heard + 1] = mods
				return Policy.ends_on_chord(policy, mods)
			end,
			ends_on_keystroke = function(policy, name, mods)
				reader.heard[#reader.heard + 1] = mods
				return Policy.ends_on_keystroke(policy, name, mods)
			end,
		}, { __index = Policy })
		reader.Keys = helpers.load_with_stubs("keyboard.adapters.capsword_keys", {
			eventtap = { event = { properties = { keyboardEventAutorepeat = AUTOREPEAT } } },
		})
		function reader.cause(kinds, code, flags, options)
			options = options or {}
			local event = { owned = options.owned == true }
			function event.getFlags() return flags or {} end
			function event.getCharacters() return options.text or "" end
			function event.getKeyCode() return code end
			function event.getProperty(_, property)
				helpers.assert_eq(property, AUTOREPEAT)
				return options.autorepeat and 1 or 0
			end
			return reader.Keys.ending_cause(policy_of(Policy, table.unpack(kinds)), event)
		end
		body(reader)
	end)
end

helpers.describe("CapsWord names each key by its macOS code (capsword-key-names)", function()
	helpers.it("names every key that types nothing in the cause of the end", function()
		with_reader(function(reader)
			local rows = {
				{ "deletion", 51, "backspace" }, { "deletion", 117, "delete" }, { "other_key", 53, "escape" },
				{ "navigation", 123, "left" }, { "navigation", 124, "right" },
				{ "navigation", 125, "down" }, { "navigation", 126, "up" },
				{ "navigation", 115, "home" }, { "navigation", 119, "end" },
				{ "navigation", 116, "page_up" }, { "navigation", 121, "page_down" },
				{ "other_key", 114, "insert" },
				{ "other_key", 122, "f1" }, { "other_key", 120, "f2" }, { "other_key", 99, "f3" },
				{ "other_key", 118, "f4" }, { "other_key", 96, "f5" }, { "other_key", 97, "f6" },
				{ "other_key", 98, "f7" }, { "other_key", 100, "f8" }, { "other_key", 101, "f9" },
				{ "other_key", 109, "f10" }, { "other_key", 103, "f11" }, { "other_key", 111, "f12" },
			}
			for _, row in ipairs(rows) do
				helpers.assert_eq(reader.cause({ row[1] }, row[2]), "key " .. row[3], "key code " .. row[2])
				helpers.assert_nil(reader.cause({}, row[2]), "an unchecked box keeps CapsWord on: " .. row[3])
			end
		end)
	end)

	helpers.it("leaves a bare delimiter key to the text it types, and to its shortcuts", function()
		with_reader(function(reader)
			local every_kind = { "navigation", "shortcut", "tap_action", "other_key", "deletion" }
			for _, code in ipairs({ 48, 36, 76, 49 }) do
				helpers.assert_nil(reader.cause(every_kind, code), "a bare delimiter key " .. code)
				helpers.assert_eq(reader.cause(every_kind, code, { cmd = true }), "shortcut", "Cmd with key " .. code)
			end
		end)
	end)

	helpers.it("ends on the text of a checked delimiter, except under Ctrl or Cmd", function()
		with_reader(function(reader)
			helpers.assert_eq(reader.cause({}, 36, {}, { text = "\r" }), "delimiter typed")
			helpers.assert_eq(reader.cause({}, 36, { shift = true }, { text = "\r" }), "delimiter typed")
			helpers.assert_eq(reader.cause({}, 36, {}, { text = "\r", owned = true }), "delimiter typed",
				"the driver's own delimiter ends the word too")
			helpers.assert_nil(reader.cause({}, 36, { ctrl = true }, { text = "\r" }))
			helpers.assert_nil(reader.cause({}, 36, { cmd = true }, { text = "\r" }))
			helpers.assert_nil(reader.cause({}, 0, {}, { text = "a" }))
		end)
	end)
end)

helpers.describe("CapsWord reads the held modifiers (capsword-key-modifiers)", function()
	helpers.it("tells the policy which modifiers are held, Option as AltGr on a key that types", function()
		with_reader(function(reader)
			local LETTER, LEFT = 0, 123
			local rows = {
				{ LETTER, {}, nil, nil }, { LEFT, {}, nil, nil },
				{ LETTER, { ctrl = true }, "ctrl", "shortcut" }, { LEFT, { ctrl = true }, "ctrl", "key left" },
				{ LETTER, { cmd = true }, "meta", "shortcut" }, { LEFT, { cmd = true }, "meta", "key left" },
				{ LETTER, { shift = true }, "shift", nil }, { LEFT, { shift = true }, "shift", nil },
				{ LETTER, { alt = true }, "altgr", nil }, { LEFT, { alt = true }, "alt", "key left" },
			}
			for index, row in ipairs(rows) do
				local expected = { ctrl = false, meta = false, shift = false, altgr = false, alt = false }
				if row[3] then expected[row[3]] = true end
				helpers.assert_eq(reader.cause({ "shortcut" }, row[1], row[2]), row[4], "case " .. index)
				helpers.assert_eq(reader.heard[index], expected, "modifiers of case " .. index)
			end
		end)
	end)
end)

helpers.describe("CapsWord ignores keys that are not the hand's (capsword-key-driver)", function()
	helpers.it("passes over the driver's signals, repeats and own chords", function()
		with_reader(function(reader)
			local command = { cmd = true }
			for _, code in ipairs({ 90, 80, 110, 106 }) do
				helpers.assert_nil(reader.cause({ "shortcut", "other_key" }, code, command), "signal key " .. code)
			end
			helpers.assert_nil(reader.cause({ "shortcut" }, 0, command, { autorepeat = true }))
			helpers.assert_nil(reader.cause({ "shortcut" }, 0, command, { owned = true }))
			helpers.assert_eq(reader.cause({ "shortcut" }, 0, command), "shortcut", "the hand's own chord")
		end)
	end)

	helpers.it("reads F13, F14, F15, F17 and F18 as a tap-hold's command", function()
		with_reader(function(reader)
			for _, code in ipairs({ 105, 107, 113, 64, 79 }) do
				helpers.assert_eq(reader.cause({ "tap_action" }, code), "tap-hold command", "key code " .. code)
				helpers.assert_nil(reader.cause({ "shortcut", "other_key" }, code, { cmd = true }),
					"a command follows the tap-hold box alone: " .. code)
			end
		end)
	end)

	helpers.it("gives the marker of a command tap to the next key only", function()
		with_reader(function(reader)
			local tap = { "tap_action" }
			helpers.assert_nil(reader.cause(tap, 0), "no marker came in this session")
			reader.Keys.note_command_tap()
			helpers.assert_eq(reader.cause(tap, 0, { cmd = true }), "tap-hold command")
			helpers.assert_nil(reader.cause(tap, 0, { cmd = true }), "the marker is spent")
			reader.Keys.note_command_tap()
			reader.Keys.reset()
			helpers.assert_nil(reader.cause(tap, 0), "a new session forgets the marker")
		end)
	end)

	helpers.it("keeps the marker over a signal, and judges a deletion by its own box", function()
		with_reader(function(reader)
			local tap = { "tap_action" }
			reader.Keys.note_command_tap()
			helpers.assert_nil(reader.cause(tap, 90))
			helpers.assert_eq(reader.cause(tap, 0), "tap-hold command")
			reader.Keys.note_command_tap()
			helpers.assert_nil(reader.cause(tap, 51), "a deleting tap is a deletion")
			helpers.assert_nil(reader.cause(tap, 0), "and it spends the marker")
			reader.Keys.note_command_tap()
			helpers.assert_eq(reader.cause({ "deletion" }, 51), "key backspace")
		end)
	end)
end)
