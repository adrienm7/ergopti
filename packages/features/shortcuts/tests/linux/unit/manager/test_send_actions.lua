--- tests/unit/shortcuts/manager/test_send_actions.lua

--- ==============================================================================
--- MODULE: Send Text, Key And Shortcut Actions (Linux shortcuts)
--- DESCRIPTION:
--- A send_* binding types its text, presses its key or its combination on the
--- daemon's device, and presses nothing when its value or the keymap refuses it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")

local LEFTCTRL, LEFTSHIFT, RIGHTALT, TAB = 29, 42, 100, 15

--- Runs body with the handlers and a keymap answering `hit` for any character.
local function with_handlers(hit, body)
	Fixture.with(nil, function(world, manager)
		package.loaded["layouts.adapters.keyboard_layout"] = { resolve = function(char)
			world.resolved = char
			return hit
		end }
		body(world, manager.action_handlers(), manager)
	end)
end

helpers.describe("shortcuts manager: send_text", function()
	helpers.it("types the stored text into the retained field", function()
		with_handlers(nil, function(world, handlers)
			helpers.assert_eq(handlers.send_text(nil, "Bonjour"), true)
			helpers.assert_eq(world.injected[1].text, "Bonjour")
			helpers.assert_eq(world.records, { { app = "editor", key = "send_text" } })
		end)
	end)

	helpers.it("refuses a value that is no text", function()
		with_handlers(nil, function(world, handlers)
			helpers.assert_eq(handlers.send_text(nil, ""), false)
			helpers.assert_eq(world.injected, {})
		end)
	end)

	helpers.it("is refused without a text field", function()
		with_handlers(nil, function(world, handlers)
			world.current = false
			helpers.assert_eq(handlers.send_text(nil, "Bonjour"), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_true(world.logged("warn", "Text insertion refused"))
		end)
	end)
end)

helpers.describe("shortcuts manager: send_key", function()
	helpers.it("presses a named key even with no text field", function()
		with_handlers(nil, function(world, handlers)
			world.current = false
			helpers.assert_eq(handlers.send_key(nil, "tab"), true)
			helpers.assert_eq(world.codes[1], { mods = {}, codes = { TAB }, label = "tab" })
			helpers.assert_eq(world.records, { { app = "editor", key = "send_key" } })
			helpers.assert_true(not world.logged("warn", "Character insertion refused"))
			world.codes_ok = false
			helpers.assert_eq(handlers.send_key(nil, "tab"), false)
		end)
	end)

	helpers.it("types a character through the injector", function()
		with_handlers(nil, function(world, handlers)
			helpers.assert_eq(handlers.send_key(nil, "é"), true)
			helpers.assert_eq(world.injected[1].text, "é")
			helpers.assert_eq(world.injected[1].backspaces, 0)
			helpers.assert_eq(world.injected[1].flag, false)
			helpers.assert_eq(world.injected[1].publication.current(), true)
			helpers.assert_eq(world.codes, {})
			world.inject_result = { ok = false }
			helpers.assert_eq(handlers.send_key(nil, "é"), false)
			world.inject_result = nil
			helpers.assert_eq(handlers.send_key(nil, "é"), false)
		end)
	end)

	helpers.it("types no character without a text field", function()
		with_handlers(nil, function(world, handlers)
			world.current = false
			helpers.assert_eq(handlers.send_key(nil, "é"), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_true(world.logged("warn", "Character insertion refused"))
		end)
	end)

	helpers.it("refuses a value that names no key", function()
		with_handlers(nil, function(world, handlers)
			helpers.assert_eq(handlers.send_key(nil, "not a key"), false)
			helpers.assert_eq(world.codes, {})
			helpers.assert_eq(world.injected, {})
		end)
	end)
end)

helpers.describe("shortcuts manager: send_shortcut", function()
	helpers.it("presses a named key with its modifiers, one press each", function()
		with_handlers(nil, function(world, handlers)
			helpers.assert_eq(handlers.send_shortcut(nil, "primary+ctrl+shift+tab"), true)
			helpers.assert_eq(world.codes[1].mods, { LEFTCTRL, LEFTSHIFT })
			helpers.assert_eq(world.codes[1].codes, { TAB })
			helpers.assert_eq(world.records, { { app = "editor", key = "send_shortcut" } })
		end)
	end)

	helpers.it("presses the key the keymap types the character with", function()
		with_handlers({ keycode = 16 }, function(world, handlers)
			helpers.assert_eq(handlers.send_shortcut(nil, "ctrl+a"), true)
			helpers.assert_eq(world.resolved, "a")
			helpers.assert_eq(world.codes[1], { mods = { LEFTCTRL }, codes = { 16 }, label = "ctrl+a" })
			helpers.assert_eq(world.injected, {})
		end)
	end)

	helpers.it("adds the level modifiers of the character once", function()
		with_handlers({ keycode = 7, mods = { "shift", "altgr" } }, function(world, handlers)
			helpers.assert_eq(handlers.send_shortcut(nil, "shift+a"), true)
			helpers.assert_eq(world.codes[1].mods, { LEFTSHIFT, RIGHTALT })
		end)
	end)

	helpers.it("presses nothing when the keymap has no key for the character", function()
		with_handlers(nil, function(world, handlers)
			helpers.assert_eq(handlers.send_shortcut(nil, "ctrl+a"), false)
			helpers.assert_eq(world.codes, {})
			helpers.assert_true(world.logged("error", "has no key for 'a'"))
		end)
	end)

	helpers.it("presses nothing without a keymap", function()
		with_handlers(nil, function(world, handlers)
			package.loaded["layouts.adapters.keyboard_layout"] = {}
			helpers.assert_eq(handlers.send_shortcut(nil, "ctrl+a"), false)
			helpers.assert_eq(world.codes, {})
		end)
	end)

	helpers.it("presses nothing when a level modifier cannot be pressed", function()
		with_handlers({ keycode = 7, mods = { "level5" } }, function(world, handlers)
			helpers.assert_eq(handlers.send_shortcut(nil, "ctrl+a"), false)
			helpers.assert_eq(world.codes, {})
			helpers.assert_true(world.logged("error", "needs the modifier 'level5'"))
		end)
	end)

	helpers.it("refuses a value that is no shortcut", function()
		with_handlers(nil, function(world, handlers)
			helpers.assert_eq(handlers.send_shortcut(nil, "a"), false)
			helpers.assert_eq(world.codes, {})
		end)
	end)
end)

--- Loads the vocabulary from a replaced file reader.
local function vocabulary_with(status, body, check)
	Fixture.with(nil, function(_, manager)
		local writer = require("core.text.engine.toml_codec.writer")
		package.loaded["core.text.engine.toml_codec.writer"] = setmetatable(
			{ read_classified = function() return body, status end }, { __index = writer })
		check(manager)
	end)
end

local COMPLETE = '{"keys":[],"modifiers":[],"text_max_code_points":5}'

helpers.describe("shortcuts manager: the send vocabulary file", function()
	helpers.it("is read once", function()
		vocabulary_with("ok", COMPLETE, function(manager)
			local first = manager.send_vocabulary()
			helpers.assert_eq(first.text_max_code_points, 5)
			package.loaded["core.text.engine.toml_codec.writer"] = nil
			helpers.assert_true(manager.send_vocabulary() == first)
		end)
	end)

	helpers.it("raises on an unreadable file, naming it", function()
		vocabulary_with("error", COMPLETE, function(manager)
			local ok, message = pcall(manager.send_vocabulary)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("cannot read", 1, true) ~= nil)
			helpers.assert_true(tostring(message):find("send_keys.json", 1, true) ~= nil)
		end)
	end)

	local malformed = {
		["no JSON"] = "{",
		["a number"] = "4",
		["no keys"] = '{"modifiers":[],"text_max_code_points":5}',
		["no modifiers"] = '{"keys":[],"text_max_code_points":5}',
		["no text limit"] = '{"keys":[],"modifiers":[]}',
	}
	for name, body in pairs(malformed) do
		helpers.it("raises on a file with " .. name, function()
			vocabulary_with("ok", body, function(manager)
				local ok, message = pcall(manager.send_vocabulary)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(message):find("is not a send-input vocabulary", 1, true) ~= nil,
					tostring(message))
			end)
		end)
	end
end)
