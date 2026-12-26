--- tests/unit/hotstrings/engine/expander/replacement/test_after_output.lua

--- ==============================================================================
--- MODULE: After the Output
--- DESCRIPTION:
--- What a replacement keeps and reports once it is built: the text it knew when
--- a later step refuses, what the statistics, CapsWord, the typography layer and
--- the AI are told, and the failures it only logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local replace, count, first_error = Ledger.replace, Ledger.count, Ledger.first_error
local eq = helpers.assert_eq

--- Fills the state with known text, then a buffer edit that dirties all of it.
local function dirtied(w, edit)
	local s = w.state
	s.buffer, s.llm_buffer, s.llm_private_mark = "before", "ai", "mark"
	s.start_is_word_boundary, s.start_is_line_start = true, true
	return function()
		s.buffer, s.llm_buffer, s.llm_private_mark = "after", "ai after", "other"
		s.start_is_word_boundary, s.start_is_line_start = false, false
		if edit then edit() end
	end
end

helpers.describe("text kept when a replacement is refused", function()
	helpers.it("restores every part of it and marks the AI context as changed", function()
		for _, generation in ipairs({ 5, false }) do
			Ledger.with(function(w)
				w.state.llm_context_generation = generation or nil
				local edit = dirtied(w, function() error("cannot commit") end)
				eq(replace(w, { buffer = edit, terminator = {} }), false)
				eq(w.state.buffer, "before")
				eq(w.state.llm_buffer, "ai")
				eq(w.state.llm_private_mark, "mark")
				eq(w.state.start_is_word_boundary, true)
				eq(w.state.start_is_line_start, true)
				eq(w.state.llm_context_generation, (generation or 0) + 1)
				eq(count(w, "cancel_replay"), 1)
				eq(count(w, "cancel"), 1)
				helpers.assert_contains(first_error(w), "buffer_action failed")
			end)
		end
	end)

	helpers.it("refuses a secret the AI cannot be told to forget", function()
		Ledger.with(function(w)
			w.boom.mark_private = true
			eq(replace(w, { buffer = dirtied(w), private = true, terminator = {} }), false)
			eq(w.state.buffer, "before")
			eq(count(w, "cancel_replay"), 1)
			eq(count(w, "cancel"), 1)
			helpers.assert_contains(first_error(w), "private AI context mark failed")
		end)
	end)

	helpers.it("needs no buffer edit", function()
		Ledger.with(function(w)
			eq(replace(w), true)
			eq(#w.errors, 0)
		end)
	end)
end)

helpers.describe("what a committed replacement reports", function()
	helpers.it("lets the typography layer hold a final public replacement only", function()
		for _, case in ipairs({ { true, false, 1 }, { true, true, 0 }, { false, false, 0 } }) do
			Ledger.with(function(w)
				w.state.buffer = "quote"
				eq(replace(w, { final = case[1], private = case[2] }), true)
				eq(count(w, "hold"), case[3])
			end)
		end
	end)

	helpers.it("tells CapsWord the text that was typed", function()
		Ledger.with(function(w)
			replace(w, { emit = function() return 2, "a ", "a ", 0 end })
			eq(w.asked.capsword[1][1], "a ")
		end)
	end)

	helpers.it("counts an erase that typed nothing, as a hotstring by default", function()
		Ledger.with(function(w)
			eq(replace(w, { emit = function() return 0 end }), true)
			local told = w.asked.notify[1]
			eq(told[1], "")
			eq(told[2], "hotstring")
			eq(told[3], 1)
			eq(told[5], "")
		end)
	end)

	helpers.it("takes the echoed text as the typed text when an emitter gives no other", function()
		Ledger.with(function(w)
			replace(w, { emit = function() return 2, "ab" end })
			eq(w.asked.notify[1][1], "ab")
		end)
	end)

	helpers.it("logs statistics that fail and keeps the replacement", function()
		for step, expected in pairs({ notify = "notify_synthetic failed", set_buffer = "set_buffer failed" }) do
			Ledger.with(function(w)
				w.boom[step] = true
				eq(replace(w), true, step)
				eq(#w.errors, 1)
				helpers.assert_contains(first_error(w), expected)
			end)
		end
	end)
end)

helpers.describe("AI timer after a replacement", function()
	helpers.it("restarts only where the AI is on and able to run", function()
		for _, case in ipairs({ { true, nil, false, 1 }, { true, true, false, 1 }, { true, false, false, 0 },
			{ false, nil, false, 0 }, { false, true, false, 0 }, { true, true, true, 0 } }) do
			Ledger.with(function(w)
				w.llm_on = case[1]
				if case[2] ~= nil then w.llm.is_runtime_available = function() return case[2] end end
				eq(replace(w, { ignored = case[3] }), true)
				eq(count(w, "llm_timer"), case[4])
				eq(#w.errors, 0)
			end)
		end
	end)

	helpers.it("logs a timer that fails to restart", function()
		Ledger.with(function(w)
			w.llm_on, w.boom.llm_timer = true, true
			eq(replace(w), true)
			helpers.assert_contains(first_error(w), "LLM timer update failed")
		end)
	end)
end)
