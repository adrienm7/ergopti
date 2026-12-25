--- tests/unit/ai/engine/api/test_context_window.lua

--- ==============================================================================
--- MODULE: AI Typing Context Window Tests
--- DESCRIPTION:
--- Pins the capacity, private mark, generation and input validation of
--- ai.engine.api.context at their boundaries.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")
local Context = require("ai.engine.api.context")

local function assert_raises(fn, fragment)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		"expected '" .. fragment .. "', got " .. tostring(err))
end





-- =====================================
-- =====================================
-- ======= 1/ Capacity =================
-- =====================================
-- =====================================

helpers.describe("context capacity", function()
	helpers.it("refuses an invalid limit without touching the state", function()
		for _, value in ipairs({ "abc", 1.5, 4001 }) do
			local state = {}
			helpers.assert_eq(Context.configure(state, value), false)
			helpers.assert_eq(state, {})
		end
		helpers.assert_eq(Context.configure({}, nil), false)
	end)

	helpers.it("keeps the shared window as the floor", function()
		local state = {}
		helpers.assert_eq(Context.configure(state, 800), true)
		helpers.assert_eq(state.llm_context_requested_capacity, 2048)
		helpers.assert_eq(state.llm_context_capacity, 2048)
		helpers.assert_eq(state.llm_context_generation, 1)
	end)

	helpers.it("widens now, narrows only at the next reset", function()
		local state = {}
		Context.configure(state, "3000")
		helpers.assert_eq(state.llm_context_requested_capacity, 3000)
		helpers.assert_eq(state.llm_context_capacity, 3000)
		Context.configure(state, 2500)
		helpers.assert_eq(state.llm_context_requested_capacity, 2500)
		helpers.assert_eq(state.llm_context_capacity, 3000)
		helpers.assert_eq(state.llm_context_generation, 2)
		Context.seed(state, "old")
		Context.reset(state)
		helpers.assert_eq(state.llm_context_capacity, 2500)
		helpers.assert_eq(state.llm_context_text, "")
		helpers.assert_eq(state.llm_context_mark, "")
		helpers.assert_eq(state.llm_buffer, "")
		helpers.assert_eq(state.llm_context_generation, 4)
	end)

	helpers.it("resets to the shared window when no limit was requested", function()
		local state = { llm_context_capacity = 3 }
		Context.reset(state)
		helpers.assert_eq(state.llm_context_capacity, 2048)
	end)

	helpers.it("cuts the oldest codepoints, not bytes", function()
		local state = { llm_context_capacity = 3 }
		Context.seed(state, "abéèê")
		helpers.assert_eq(state.llm_context_text, "éèê")
		helpers.assert_eq(state.llm_buffer, "éèê")
		Context.seed(state, "xyz")
		helpers.assert_eq(state.llm_context_text, "xyz", "a full window loses nothing")
	end)

	helpers.it("cuts the private mark along with the text", function()
		local state = { llm_context_capacity = 3 }
		Context.seed(state, "abcde", "abc")
		helpers.assert_eq(state.llm_context_text, "cde")
		helpers.assert_eq(state.llm_context_mark, "c", "the last private codepoint stays hidden")
		helpers.assert_eq(state.llm_buffer, "de")
		Context.seed(state, "abcde", "abcd")
		helpers.assert_eq(state.llm_context_mark, "cd")
		helpers.assert_eq(state.llm_buffer, "e")
		Context.seed(state, "abcde", "a")
		helpers.assert_eq(state.llm_context_mark, "")
		helpers.assert_eq(state.llm_buffer, "cde")
	end)

	helpers.it("rejects invalid UTF-8 and keeps the previous context", function()
		local state = {}
		Context.seed(state, "ok")
		assert_raises(function() Context.seed(state, "a\255") end, "invalid UTF-8 AI context")
		helpers.assert_eq(state.llm_context_text, "ok")
		helpers.assert_eq(state.llm_context_generation, 1)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Edits ====================
-- =====================================
-- =====================================

helpers.describe("context edits", function()
	helpers.it("seeds without a mark as fully visible", function()
		local state = {}
		Context.seed(state, "hello")
		helpers.assert_eq(state.llm_context_mark, "")
		helpers.assert_eq(state.llm_buffer, "hello")
	end)

	helpers.it("keeps a seeded private prefix hidden across appends", function()
		local state = {}
		Context.seed(state, "secret ", "secret ")
		Context.append(state, "hi")
		helpers.assert_eq(state.llm_context_text, "secret hi")
		helpers.assert_eq(state.llm_context_mark, "secret ")
		helpers.assert_eq(state.llm_buffer, "hi")
	end)

	helpers.it("leaves an empty context untouched on Backspace", function()
		local state = {}
		Context.backspace(state)
		helpers.assert_eq(state, {})
	end)

	helpers.it("shortens the mark when Backspace enters private text", function()
		local state = {}
		Context.seed(state, "abc", "ab")
		Context.backspace(state)
		helpers.assert_eq(state.llm_context_mark, "ab")
		helpers.assert_eq(state.llm_buffer, "")
		Context.backspace(state)
		helpers.assert_eq(state.llm_context_text, "a")
		helpers.assert_eq(state.llm_context_mark, "a")
		helpers.assert_eq(state.llm_buffer, "")
	end)

	helpers.it("replaces the tail while keeping the mark", function()
		local state = {}
		Context.seed(state, "keyabc", "key")
		Context.replace_tail(state, 0, "d")
		helpers.assert_eq(state.llm_context_text, "keyabcd")
		Context.replace_tail(state, 2, "Z")
		helpers.assert_eq(state.llm_context_text, "keyabZ")
		helpers.assert_eq(state.llm_context_mark, "key")
		helpers.assert_eq(state.llm_buffer, "abZ")
		Context.replace_tail(state, 99, "new")
		helpers.assert_eq(state.llm_context_text, "new")
	end)

	helpers.it("writes into a state that never held text", function()
		local state = {}
		Context.replace_tail(state, 1, "x")
		helpers.assert_eq(state.llm_buffer, "x")
		local marked = {}
		Context.mark_private(marked)
		helpers.assert_eq(marked.llm_context_text, "")
		helpers.assert_eq(marked.llm_context_mark, "")
	end)

	helpers.it("rejects a malformed deletion", function()
		local state = {}
		Context.seed(state, "abc")
		for _, deletes in ipairs({ "1", -1, 1.5 }) do
			assert_raises(function() Context.replace_tail(state, deletes, "x") end, "invalid AI context deletion")
		end
		helpers.assert_eq(state.llm_context_text, "abc")
		helpers.assert_eq(state.llm_context_generation, 1)
	end)

	helpers.it("rejects a non-text replacement and a corrupt current context", function()
		local state = {}
		Context.seed(state, "abc")
		helpers.assert_eq(pcall(Context.replace_tail, state, 1, {}), false)
		helpers.assert_eq(state.llm_context_text, "abc")
		assert_raises(function() Context.replace_tail({ llm_context_text = "\255" }, 0, "x") end,
			"invalid UTF-8 AI context")
	end)
end)
