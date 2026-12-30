--- tests/unit/hotstrings/engine/expander/typing/test_key_gates.lua

--- ==============================================================================
--- MODULE: Keymap Key Gates
--- DESCRIPTION:
--- Which physical keys reach the application untouched, which the keymap takes
--- for itself, and which never enter the typed text.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local F16, TAB, BACKSPACE, KEY_A = 106, 48, 51, 0
local LOOPBACK = { loopback = true }

--- The AI keys the keymap asked about, as { keycode, loopback } pairs.
local function llm_keys(w)
	local seen = {}
	for _, call in ipairs(w.bridge) do
		if call[1] == "handle_llm_keys" then seen[#seen + 1] = { call[2], call[4] } end
	end
	return seen
end

helpers.describe("keymap echoes and loopbacks", function()
	it("swallows a stale loopback even while paused", function()
		World.with(function(w)
			w.keymap.pause_processing()
			helpers.assert_eq(w.down(F16, "", { provenance = { stale_loopback = true } }), true)
			helpers.assert_eq(w.down(F16, "", { provenance = LOOPBACK }), true)
			helpers.assert_eq(w.down(KEY_A, "a"), false)
			helpers.assert_eq(w.down(KEY_A, "a", { provenance = {} }), false)
		end)
	end)

	it("swallows a live loopback and asks the AI once, with no character typed", function()
		World.with(function(w)
			helpers.assert_eq(w.down(F16, "", { provenance = LOOPBACK }), true)
			helpers.assert_eq(llm_keys(w), { { F16, false } })
			helpers.assert_eq(w.state.buffer, "")
			helpers.assert_eq(w.asked("note_key_activity"), 0)
		end)
	end)

	it("swallows a stale loopback without asking the AI", function()
		World.with(function(w)
			helpers.assert_eq(w.down(F16, "", { provenance = { stale_loopback = true } }), true)
			helpers.assert_eq(llm_keys(w), {})
		end)
	end)

	it("lets only the first delivery of a loopback reach the AI", function()
		World.with(function(w)
			local first = { loopback = true, duplicate = true }
			helpers.assert_eq(w.down(F16, "", { provenance = first }), true)
			helpers.assert_eq(llm_keys(w), {})
		end)
	end)

	it("leaves an F16 the driver did not tag to the application", function()
		World.with(function(w)
			helpers.assert_eq(w.down(F16, "x"), false)
			helpers.assert_eq(w.state.buffer, "")
			helpers.assert_eq(w.asked("note_key_activity"), 1)
		end)
	end)

	it("lets an AI key consume the event and ignores it for the text", function()
		World.with(function(w)
			w.answers.handle_llm_keys = true
			helpers.assert_eq(w.down(TAB, "\t"), true)
			helpers.assert_eq(llm_keys(w), { { TAB, false } })
			helpers.assert_eq(w.asked("note_key_activity"), 0)
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)

	it("never asks the AI about the keys of an unread field", function()
		World.with(function(w)
			w.secure, w.window_mode = nil, true
			w.down(TAB, "\t")
			helpers.assert_eq(llm_keys(w), {})
			helpers.assert_eq(w.asked("note_key_activity"), 0)
		end)
	end)
end)

helpers.describe("keymap windows and fields it must not read", function()
	it("passes every key in an ignored or secure window", function()
		for _, setting in ipairs({ "ignored", "secure" }) do
			World.with(function(w)
				w[setting] = true
				helpers.assert_eq(w.down(KEY_A, "a"), false, setting)
				helpers.assert_eq(w.down(F16, "", { provenance = LOOPBACK }), true, setting)
				helpers.assert_eq(w.state.buffer, "", setting)
			end)
		end
	end)

	it("forgets what the AI read when the field cannot be classified", function()
		World.with(function(w)
			local resets = 0
			require("ai.engine.api.context").reset = function() resets = resets + 1 end
			w.type("a")
			helpers.assert_eq(resets, 0)
			w.secure, w.window_mode = nil, true
			w.type("b")
			helpers.assert_eq(resets, 1)
		end)
	end)

	it("reconciles the context off the tap on the first key of a new window", function()
		World.with(function(w)
			w.generation = 1
			w.down(KEY_A, "a")
			local armed = #w.timers
			w.run_timers()
			helpers.assert_eq(armed > 0, true)
			helpers.assert_eq(w.asked("reconcile_observation_gap") + w.asked("reset_quarantined_context"), 1)
		end)
	end)

	it("reconciles after keys passed in an ignored window of a new context", function()
		World.with(function(w)
			w.generation, w.ignored = 1, true
			w.down(KEY_A, "a")
			w.run_timers()
			w.ignored = false
			w.clear()
			w.down(KEY_A, "b")
			w.run_timers()
			helpers.assert_eq(w.asked("reconcile_observation_gap"), 1)
		end)
	end)

	it("reports missed keys when the provenance of an event is unreadable", function()
		World.with(function(w)
			w.type("ab")
			helpers.assert_eq(w.down(KEY_A, "c", { status = "unreadable" }), false)
			helpers.assert_eq(w.state.buffer, "")
			w.run_timers()
			helpers.assert_eq(w.logged("warn", "keystrokes were missed"), 1)
		end)
	end)
end)

helpers.describe("keymap features that take a key first", function()
	it("swallows the key a game chat or a sequence or the layout consumed", function()
		local GAME = { "hotstrings.engine.expander.game_chat_mode", "layouts.engine.registry.emulation" }
		World.with(function(w)
			require(GAME[1]).key_down = function() return true end
			helpers.assert_eq(w.down(KEY_A, "a"), true)
			helpers.assert_eq(w.state.buffer, "")
		end)
		World.with(function(w)
			package.loaded["shortcuts.engine.sequences"] = { on_event = function() return true end }
			helpers.assert_eq(w.down(KEY_A, "a"), true)
			package.loaded["shortcuts.engine.sequences"] = { on_event = function() return false end }
			helpers.assert_eq(w.down(KEY_A, "a"), false)
		end)
		World.with(function(w)
			require(GAME[2]).key_down = function() return true end
			helpers.assert_eq(w.down(KEY_A, "a"), true)
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)

	it("leaves every key of a game to the game", function()
		World.with(function(w)
			local Chat = require("layouts.engine.emulation.game_chat")
			require("hotstrings.engine.expander.game_chat_mode").key_down = function() return false, Chat.GAME end
			helpers.assert_eq(w.down(KEY_A, "a"), false)
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)

	it("asks no game mode about its own loopback", function()
		World.with(function(w)
			local asked = 0
			require("hotstrings.engine.expander.game_chat_mode").key_down = function() asked = asked + 1 end
			w.down(F16, "", { provenance = LOOPBACK })
			helpers.assert_eq(asked, 0)
		end)
	end)
end)

helpers.describe("keymap word timeout", function()
	--- A world whose typed word is followed by a pause, then by the given key.
	local function paused(code, chars, flags, body)
		World.with(function(w)
			w.type("ab")
			w.pause_typing()
			w.down(code, chars, { flags = flags })
			body(w)
		end)
	end

	it("starts a new word for a Backspace with a modifier", function()
		for _, flag in ipairs({ "cmd", "ctrl", "alt" }) do
			paused(BACKSPACE, "", { [flag] = true }, function(w)
				helpers.assert_eq(w.state.buffer, "", flag)
				helpers.assert_eq(w.asked("reset_predictions"), 1, flag)
			end)
		end
	end)

	it("remembers the word before the pause when a shortcut deletes after it", function()
		for _, flag in ipairs({ "cmd", "ctrl" }) do
			paused(BACKSPACE, "", { [flag] = true }, function(w)
				helpers.assert_eq(w.keymap.last_typed_word(), "ab", flag)
			end)
		end
	end)

	it("starts a new word even over an empty text that was not a word start", function()
		World.with(function(w)
			w.type("a")
			w.state.buffer, w.state.start_is_word_boundary = "", false
			w.pause_typing()
			w.type("z")
			helpers.assert_eq(w.state.start_is_word_boundary, true)
		end)
	end)

	it("keeps an empty line a terminal left, over a pause", function()
		World.with(function(w)
			w.type("a")
			w.state.buffer, w.state.start_is_word_boundary, w.state.start_is_line_start = "", true, true
			w.pause_typing()
			w.type("z")
			helpers.assert_eq(w.state.start_is_line_start, true)
		end)
	end)

	it("keeps the private mark of a text the pause leaves in place", function()
		World.with(function(w)
			w.type("a")
			w.state.llm_private_mark = "secret"
			w.pause_typing()
			w.down(BACKSPACE, "")
			helpers.assert_eq(w.state.llm_private_mark, "secret")
		end)
	end)

	it("lets an open quotation survive the pause unless the text is private", function()
		for mark, held in pairs({ [""] = 1, secret = 0 }) do
			World.with(function(w)
				local seen = 0
				require("hotstrings.engine.dynamic.typography.layer").hold = function() seen = seen + 1 end
				w.type("a")
				w.state.llm_private_mark = mark
				w.pause_typing()
				w.type("z")
				helpers.assert_eq(seen, held, "mark " .. mark)
			end)
		end
	end)
end)
