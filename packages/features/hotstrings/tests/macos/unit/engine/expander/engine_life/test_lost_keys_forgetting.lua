--- tests/unit/hotstrings/engine/expander/engine_life/test_lost_keys_forgetting.lua

--- ==============================================================================
--- MODULE: What Lost Keys, A Pause And A New Window Make The Keymap Forget
--- DESCRIPTION:
--- After a click it cannot read, a pause or a window change, nothing the keymap
--- believed about the text may still expand, be proposed or be replayed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

--- A click the keymap cannot read: keys or the caret were lost.
local function lose_track(w) w.pointer("leftMouseDown", { status = "unreadable" }) end

--- Types a word and marks it as the engine's private, undoable text.
local function typed_secret(w)
	w.type("ab")
	w.state.llm_private_mark = "ab"
	w.state.undoable = { trigger = "ab" }
end

--- Records what the held submit key owner is told.
local function record_discards()
	local heard = {}
	require("hotstrings.engine.expander.terminator_replay").discard_pending = function(reason, quiet)
		heard[#heard + 1] = { quiet = quiet, named = type(reason) == "string" and reason ~= "" }
		return true
	end
	return heard
end

--- A started keymap whose one-shot Shift counts how often it is disarmed.
local function with_one_shot(body)
	local shift = { disarmed = 0 }
	local owner = { new = function()
		return { disarm = function() shift.disarmed = shift.disarmed + 1 end, reset = function() end,
			key_down = function() return false end, flags_changed = function() end }
	end }
	World.with({ modules = { ["keyboard.adapters.one_shot_shift"] = owner } }, function(w)
		assert(w.keymap.start() == true)
		body(w, shift)
	end)
end

helpers.describe("keymap after keys it never saw", function()
	it("drops the typed text, the AI context, the private mark and the undo", function()
		World.with(function(w)
			typed_secret(w)
			local discards = record_discards()
			lose_track(w)
			helpers.assert_eq({ w.state.buffer, w.state.llm_buffer, w.state.llm_private_mark }, { "", "", "" })
			helpers.assert_eq(w.state.undoable, nil)
			helpers.assert_eq(discards, { { quiet = true, named = true } },
				"a held submit key is dropped without logging on the tap")
		end)
	end)

	it("disarms an armed one-shot Shift, as a pause does", function()
		with_one_shot(function(w, shift)
			lose_track(w)
			helpers.assert_eq(shift.disarmed, 1)
			w.keymap.pause_processing()
			helpers.assert_eq(shift.disarmed, 2)
		end)
	end)

	it("drops the AI context and the private mark at a pause", function()
		World.with(function(w)
			typed_secret(w)
			w.keymap.pause_processing()
			helpers.assert_eq({ w.state.llm_buffer, w.state.llm_private_mark }, { "", "" })
		end)
	end)
end)

--- Types "ab" in the first window, then changes it as `change` says.
local function change_window(w, change)
	w.type("ab")
	w.state.undoable = { trigger = "ab" }
	w.generation = w.generation + 1
	for key, value in pairs(change) do w[key] = value end
end

helpers.describe("keymap window change", function()
	it("starts a word after another window, not after another field of the same one", function()
		for _, case in ipairs({ { change = { focus_moved = true }, word_start = true },
			{ change = { field_changed = true }, word_start = false } }) do
			World.with(function(w)
				change_window(w, case.change)
				w.ignored = true
				local discards = record_discards()
				w.down(0, "c")
				helpers.assert_eq(w.state.buffer, "")
				helpers.assert_eq(w.state.start_is_word_boundary, case.word_start)
				helpers.assert_eq(w.state.undoable, nil)
				helpers.assert_eq(discards, { { quiet = true, named = true } })
			end)
		end
	end)

	it("does not call the very first key of a session a move to another window", function()
		World.with(function(w)
			w.generation, w.field_changed = 1, true
			w.down(0, "a")
			helpers.assert_eq(w.state.start_is_word_boundary, false)
		end)
	end)

	it("keeps the word and the AI context across a mere retitle", function()
		World.with(function(w)
			change_window(w, {})
			w.down(0, "c")
			helpers.assert_eq({ w.state.buffer, w.state.llm_buffer }, { "abc", "abc" })
			helpers.assert_eq(w.state.typed_word_withheld == true, false)
		end)
	end)

	it("never proposes a secret kept across a retitle, and forgets it for the AI", function()
		World.with(function(w)
			change_window(w, {})
			w.state.llm_private_mark = "ab"
			w.down(0, "c")
			helpers.assert_eq(w.state.buffer, "abc")
			helpers.assert_eq(w.state.llm_private_mark, "")
			helpers.assert_eq(w.state.llm_buffer, "c", "the secret leaves the AI context")
			helpers.assert_eq(w.state.typed_word_withheld, true)
			helpers.assert_eq(w.keymap.last_typed_word(), nil)
		end)
	end)

	it("forgets the AI context of the previous window", function()
		World.with(function(w)
			change_window(w, { focus_moved = true })
			w.down(0, "c")
			helpers.assert_eq(w.state.llm_buffer, "c")
		end)
	end)

	it("does not catch up on text typed before a change into an unwatched window", function()
		World.with(function(w)
			w.answers.is_runtime_available = false
			w.type("ab")
			w.generation, w.ignored = 1, true
			w.down(0, "c")
			w.answers.is_runtime_available = true
			w.ignored, w.answers.handle_llm_keys = false, true
			w.down(48, "\t")
			w.clear()
			w.run_timers()
			helpers.assert_eq(w.asked("update_preview"), 0)
		end)
	end)
end)
