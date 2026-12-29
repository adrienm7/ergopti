--- _shared/tests/lua/ai/policy/context_buffer_behaviour_contract.lua

--- ==============================================================================
--- MODULE: AI Context Buffer Behaviour Contract
--- DESCRIPTION:
--- States what the shared context buffer promises both Lua drivers: what a
--- navigation keeps, what stays private after an expansion, how the rolling
--- window mirrors edits, and how a caller bug is refused.
--- ==============================================================================

local M = {}

local MODULE = "ai.engine.policy.context_buffer"
local ContextBuffer = require(MODULE)

local CALLER_PREFIX = "^[^:]*context_buffer_behaviour_contract%.lua:%d+: "

--- Runs a call that must raise, naming the argument and blaming this file.
--- @param helpers table Driver assertions.
--- @param label string Case label.
--- @param call function Performs the faulty call, not as a tail call.
--- @param words string Plain text the message must carry.
local function assert_refused(helpers, label, call, words)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, label .. " must raise")
	helpers.assert_contains(tostring(err), words)
	helpers.assert_eq(tostring(err):match(CALLER_PREFIX) ~= nil, true,
		label .. " must blame the caller: " .. tostring(err))
end

--- Creates a buffer holding a text, with an optional capacity.
--- @param text string
--- @param capacity integer|nil
--- @return table buffer
local function holding(text, capacity)
	local buffer = ContextBuffer.new()
	if capacity then assert(buffer:set_capacity(capacity)) end
	buffer:set(text)
	return buffer
end

--- Asserts the text and the codepoint count of a buffer.
--- @param helpers table Driver assertions.
--- @param buffer table
--- @param text string
--- @param length integer
--- @param label string
local function assert_holds(helpers, buffer, text, length, label)
	helpers.assert_eq(buffer:text(), text, label)
	helpers.assert_eq(buffer:length(), length, label .. " (length)")
end

--- Navigation and Escape.
--- @param helpers table Driver assertions and case registration.
local function register_navigation(helpers)
	helpers.it("a navigation forgets the context only when reset_on_nav is on", function()
		helpers.assert_eq(ContextBuffer.retained_after_navigation("abc", true), "")
		helpers.assert_eq(ContextBuffer.retained_after_navigation("abc", false), "abc")

		local buffer = holding("abc")
		helpers.assert_eq(buffer:navigated(false), false, "kept context is not reported cleared")
		assert_holds(helpers, buffer, "abc", 3, "reset off")
		helpers.assert_eq(buffer:navigated(true), true, "forgotten context is reported")
		assert_holds(helpers, buffer, "", 0, "reset on")
		helpers.assert_eq(buffer:navigated(true), false, "nothing left to forget")
	end)

	helpers.it("a navigation refuses a malformed context or preference", function()
		assert_refused(helpers, "non-string context", function()
			ContextBuffer.retained_after_navigation(12, true)
		end, "context text must be a string")
		assert_refused(helpers, "non-boolean preference", function()
			ContextBuffer.retained_after_navigation("abc", "yes")
		end, "reset_on_nav must be a boolean")
		assert_refused(helpers, "missing preference", function()
			ContextBuffer.retained_after_navigation("abc", nil)
		end, "reset_on_nav must be a boolean")
	end)
end

--- What stays hidden after a private expansion.
--- @param helpers table Driver assertions and case registration.
local function register_private(helpers)
	-- text, mark, visible, next mark, label
	local cases = {
		{ "hello", "", "hello", "", "no mark hides nothing" },
		{ "IBAN FR76 then", "IBAN FR76", " then", "IBAN FR76", "text typed after the mark is visible" },
		{ "secret", "secret", "", "secret", "the mark alone shows nothing" },
		{ "mutated then", "mutated", " then", "mutated", "whatever word the mark holds stays hidden" },
		{ "my se", "my secret", "", "my se", "a Backspace into the mark keeps the rest hidden" },
		{ "my sand", "my secret", "and", "my s", "a divergence keeps the common prefix marked" },
		{ "other", "secret", "other", "", "another field keeps no mark" },
		{ "", "secret", "", "", "a reset keeps no mark" },
		{ "a\195\169 x", "a\195\168", "\195\169 x", "a", "a codepoint is never split" },
		{ "\195\128z", "\195\129", "\195\128z", "", "lowest continuation byte steps back" },
		{ "\195\191z", "\195\190", "\195\191z", "", "highest continuation byte steps back" },
		{ "\226\130\172!", "\226\130\171", "\226\130\172!", "", "two bytes of a sign step back" },
		{ "a\195\169", "a\195\168", "\195\169", "a", "a split codepoint may end the text" },
		{ "\195\169a", "\195\169b", "a", "\195\169", "a divergence after a whole codepoint stays there" },
		{ "ab\195\169", "abz", "\195\169", "ab", "a lead byte is already a boundary" },
		{ "a\192z", "ab", "\192z", "a", "the byte above the continuation range is a boundary" },
		{ "\128abc", "x", "\128abc", "", "a stray continuation byte never empties the step back" },
	}
	helpers.it("only what follows the private mark may reach a prompt", function()
		for _, case in ipairs(cases) do
			local visible, mark = ContextBuffer.after_private(case[1], case[2])
			helpers.assert_eq(visible, case[3], case[5])
			helpers.assert_eq(mark, case[4], case[5] .. " (mark)")
		end
	end)

	helpers.it("the private filter refuses anything but strings", function()
		assert_refused(helpers, "non-string text", function()
			ContextBuffer.after_private(nil, "")
		end, "context text must be a string")
		assert_refused(helpers, "non-string mark", function()
			ContextBuffer.after_private("abc", false)
		end, "private mark must be a string")
	end)
end

--- The rolling window and its capacity.
--- @param helpers table Driver assertions and case registration.
local function register_window(helpers)
	helpers.it("a new buffer is empty and keeps the last 2048 codepoints", function()
		local buffer = ContextBuffer.new()
		assert_holds(helpers, buffer, "", 0, "new")
		buffer:append("x" .. string.rep("a", 2047))
		assert_holds(helpers, buffer, "x" .. string.rep("a", 2047), 2048, "full window")
		buffer:append("b")
		assert_holds(helpers, buffer, string.rep("a", 2047) .. "b", 2048, "oldest dropped")
	end)

	helpers.it("the window counts codepoints and cuts between them", function()
		local buffer = holding("a\195\169\226\130\172z", 2)
		assert_holds(helpers, buffer, "\226\130\172z", 2, "set is trimmed")
		buffer:append("\195\160")
		assert_holds(helpers, buffer, "z\195\160", 2, "append is trimmed")
		buffer:replace_tail(1, "\195\169\195\168")
		assert_holds(helpers, buffer, "\195\169\195\168", 2, "replacement is trimmed")
	end)

	helpers.it("lowering the capacity discards the oldest text at once", function()
		local buffer = holding("abcdef")
		helpers.assert_eq(buffer:set_capacity(3), true)
		assert_holds(helpers, buffer, "def", 3, "lowered")
		helpers.assert_eq(buffer:set_capacity(1), true, "one is the smallest window")
		assert_holds(helpers, buffer, "f", 1, "smallest")
		helpers.assert_eq(buffer:set_capacity(4000), true, "4000 is the largest window")
		buffer:set(string.rep("a", 4001))
		helpers.assert_eq(buffer:length(), 4000)
		helpers.assert_eq(ContextBuffer.MAX_CONTEXT_LENGTH, 4000)
		helpers.assert_eq(ContextBuffer.CAPACITY_CODEPOINTS, 2048)
	end)

	helpers.it("an unusable capacity is refused and changes nothing", function()
		local refused = { { 0 }, { 0.5 }, { -1 }, { 2.5 }, { 4001 }, { math.huge }, { 0 / 0 }, { "3" }, {} }
		local buffer = holding("abcd", 4)
		for index, case in ipairs(refused) do
			helpers.assert_eq(buffer:set_capacity(case[1]), false, "case " .. index)
			assert_holds(helpers, buffer, "abcd", 4, "case " .. index)
		end
		buffer:append("e")
		assert_holds(helpers, buffer, "bcde", 4, "the previous window still applies")
	end)
end

--- Mirrored edits.
--- @param helpers table Driver assertions and case registration.
local function register_edits(helpers)
	helpers.it("a Backspace drops the last codepoint, and nothing from empty text", function()
		local buffer = holding("a\226\130\172")
		buffer:backspace()
		assert_holds(helpers, buffer, "a", 1, "sign erased")
		buffer:backspace()
		buffer:backspace()
		assert_holds(helpers, buffer, "", 0, "empty")
		buffer:append("b")
		assert_holds(helpers, buffer, "b", 1, "still usable")
	end)

	-- start, deletes, replacement, expected text, expected length
	local cases = {
		{ "btw\226\128\152", 4, "by the way", "by the way", 10 },
		{ "say a\195\169", 2, "\226\130\172", "say \226\130\172", 5 },
		{ "abc", 0, "d", "abcd", 4 },
		{ "abc", 1, "", "ab", 2 },
		{ "abc", 3, "xy", "xy", 2 },
		{ "abc", 9, "xy", "xy", 2 },
		{ "abc", math.huge, "xy", "xy", 2 },
		{ "", 0, "xy", "xy", 2 },
		{ "", 2, "", "", 0 },
	}
	helpers.it("an expansion deletes its trigger and appends what was produced", function()
		for index, case in ipairs(cases) do
			local buffer = holding(case[1])
			buffer:replace_tail(case[2], case[3])
			assert_holds(helpers, buffer, case[4], case[5], "case " .. index)
		end
	end)

	helpers.it("clear forgets everything", function()
		local buffer = holding("abc")
		buffer:clear()
		assert_holds(helpers, buffer, "", 0, "cleared")
	end)
end

--- Caller bugs on the buffer object.
--- @param helpers table Driver assertions and case registration.
local function register_refusals(helpers)
	helpers.it("a malformed edit raises and leaves the context untouched", function()
		local buffer = holding("abc")
		local cases = {
			{ "set number", function() buffer:set(3) end, "context text must be a string" },
			{ "set bytes", function() buffer:set("\255") end, "context text is not valid UTF-8" },
			{ "append nil", function() buffer:append(nil) end, "appended text must be a string" },
			{ "append bytes", function() buffer:append("\195") end, "appended text is not valid UTF-8" },
			{ "tail text", function() buffer:replace_tail(1, {}) end, "replacement text must be a string" },
			{ "tail bytes", function() buffer:replace_tail(1, "\128") end, "replacement text is not valid UTF-8" },
			{ "count string", function() buffer:replace_tail("1", "x") end, "delete count must be a non-negative integer" },
			{ "count negative", function() buffer:replace_tail(-1, "x") end, "delete count must be" },
			{ "count fraction", function() buffer:replace_tail(1.5, "x") end, "delete count must be" },
			{ "count NaN", function() buffer:replace_tail(0 / 0, "x") end, "delete count must be" },
		}
		for _, case in ipairs(cases) do
			assert_refused(helpers, case[1], case[2], case[3])
			assert_holds(helpers, buffer, "abc", 3, case[1])
		end
	end)
end

--- Loads a second copy of the module under a chosen global utf8 library.
--- @param library table|nil The value of the global while the module loads.
--- @return table module
local function load_with_utf8(library)
	local saved_utf8, saved_module = rawget(_G, "utf8"), package.loaded[MODULE]
	rawset(_G, "utf8", library)
	package.loaded[MODULE] = nil
	local ok, loaded = pcall(require, MODULE)
	rawset(_G, "utf8", saved_utf8)
	package.loaded[MODULE] = saved_module
	assert(ok, loaded)
	return loaded
end

--- Which UTF-8 library counts the codepoints.
--- @param helpers table Driver assertions and case registration.
local function register_utf8_library(helpers)
	local shim = require("core.lifecycle.engine.compat.utf8")

	helpers.it("a runtime without a usable utf8 global still counts codepoints", function()
		local incomplete = { { label = "no global" }, { label = "not a table", value = "utf8" },
			{ label = "no offset", value = { len = function() return 99 end } },
			{ label = "no len", value = { offset = function() return 99 end } } }
		for _, case in ipairs(incomplete) do
			local buffer = load_with_utf8(case.value).new()
			buffer:set("a\195\169")
			assert_holds(helpers, buffer, "a\195\169", 2, case.label)
			buffer:backspace()
			assert_holds(helpers, buffer, "a", 1, case.label)
		end
	end)

	helpers.it("a complete utf8 global is the one used", function()
		local asked = {}
		local library = {
			len = function(text) asked[#asked + 1] = text return shim.len(text) end,
			offset = shim.offset,
		}
		load_with_utf8(library).new():append("abc")
		helpers.assert_eq(asked, { "abc" })
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared AI context buffer behaviour", function()
		register_navigation(helpers)
		register_private(helpers)
		register_window(helpers)
		register_edits(helpers)
		register_refusals(helpers)
		register_utf8_library(helpers)
	end)
end

return M
