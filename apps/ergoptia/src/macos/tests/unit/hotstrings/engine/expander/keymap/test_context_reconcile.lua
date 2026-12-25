--- tests/unit/hotstrings/engine/expander/keymap/test_context_reconcile.lua

--- ==============================================================================
--- MODULE: Keymap Lost-Context Reconciliation
--- DESCRIPTION:
--- After a window change or missed keys, the keymap forgets what it read, tells
--- the AI off the event tap, and catches the preview up once the AI is open
--- again. A late timer or action callback must never undo a newer state.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local STALE_MS = 100000
local ESCAPE, CMD = 53, { cmd = true }

--- A key that waited behind the main thread: the keymap lost track of the text.
local function stale_key(w) w.down(0, "x", { lateness = STALE_MS }) end

--- Starts the keymap, begins a driver action and types while the AI is closed.
local function type_while_closed(w, text)
	assert(w.keymap.start() == true)
	w.epoch = {}
	w.answers.is_runtime_available = false
	w.type(text)
	w.answers.is_runtime_available = true
	w.clear()
end

helpers.describe("keymap action catch-up", function()
	it("previews the typed text once the AI reopens after an action", function()
		World.with(function(w)
			type_while_closed(w, "cd")
			w.listener(w.epoch)
			helpers.assert_eq(w.asked("update_preview"), 1)
		end)
	end)

	it("drops the catch-up when a shortcut made the text ineligible", function()
		World.with(function(w)
			type_while_closed(w, "ab")
			w.answers.is_runtime_available = false
			w.down(1, "s", { flags = CMD })
			w.answers.is_runtime_available = true
			w.clear()
			w.listener(w.epoch)
			helpers.assert_eq(w.asked("update_preview"), 0)
		end)
	end)
end)

helpers.describe("keymap observation gap", function()
	it("previews the first key of a new window once, after it is classified", function()
		World.with(function(w)
			assert(w.keymap.start() == true)
			w.epoch = {}
			w.generation = 1
			w.answers.is_runtime_available = false
			w.down(0, "a")
			w.answers.is_runtime_available = true
			w.clear()
			w.run_timers()
			helpers.assert_eq(w.asked("update_preview"), 1)
			w.listener(w.epoch)
			helpers.assert_eq(w.asked("update_preview"), 1, "the catch-up is consumed")
		end)
	end)

	it("logs a focus change at debug level only", function()
		World.with(function(w)
			w.generation = 1
			w.down(0, "a")
			w.run_timers()
			helpers.assert_eq(w.asked("reset_quarantined_context") + w.asked("reconcile_observation_gap"), 1)
			helpers.assert_eq(w.logged("debug", "invalidated after a focus transition"), 1)
			helpers.assert_eq(w.logged("warn", "keystrokes were missed"), 0)
		end)
	end)

	it("forgets the private mark when keys were missed", function()
		World.with(function(w)
			w.state.llm_private_mark = "secret"
			stale_key(w)
			helpers.assert_eq(w.state.llm_private_mark, "")
		end)
	end)

	it("ignores a timer cancelled before a later outage armed another one", function()
		World.with(function(w)
			stale_key(w)
			local cancelled = w.timers[1]
			w.keymap.stop()
			-- A click whose deferral is refused is a second outage, taps stopped.
			w.defer_refused = true
			w.keymap.note_click()
			w.clear()
			cancelled.fn()
			helpers.assert_eq(w.asked("reconcile_observation_gap"), 0)
			w.timers[#w.timers].fn()
			helpers.assert_eq(w.asked("reconcile_observation_gap"), 1)
		end)
	end)

	it("keeps the armed timer when an older one reports late", function()
		World.with(function(w)
			stale_key(w)
			local older = w.timers[1]
			w.keymap.pause_processing()
			w.keymap.resume_processing()
			local armed = #w.timers
			older.settled()
			stale_key(w)
			helpers.assert_eq(#w.timers, armed, "the pending timer is still the owner")
		end)
	end)
end)

helpers.describe("keymap events around a lost context", function()
	it("passes a key untouched when the AI context cannot take it", function()
		World.with(function(w)
			require("ai.engine.api.context").append = function() error("refused") end
			w.state.buffer = "ab"
			helpers.assert_eq(w.down(0, "c"), false)
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)

	it("forgets the typed text when game mode changes", function()
		World.with(function(w)
			local GameChatMode = require("hotstrings.engine.expander.game_chat_mode")
			local GameChat = require("layouts.engine.emulation.game_chat")
			w.type("ab")
			GameChatMode.key_down = function() return false, GameChat.NONE, true end
			w.down(0, "c")
			helpers.assert_eq(w.state.buffer, "c")
			helpers.assert_eq(w.state.start_is_word_boundary, false)
		end)
	end)

	it("stops the running workflows on Escape and on its Karabiner sentinel", function()
		World.with(function(w)
			local stopped = 0
			package.loaded["shortcuts.engine.workflows"] = { on_escape = function() stopped = stopped + 1 end }
			w.down(ESCAPE, "\27")
			w.down(113, "")
			w.down(0, "a")
			helpers.assert_eq(stopped, 2)
		end)
	end)
end)
