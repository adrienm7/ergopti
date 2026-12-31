--- tests/unit/hotstrings/engine/matcher/instance/test_buffer_edits.lua

--- ==============================================================================
--- MODULE: Edits of the Typing Buffer (shared)
--- DESCRIPTION:
--- Reset, pause, Backspace, restore and applied expansions: the word start, the
--- hand-typed count, what stays claimed and the arguments refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Drive = require("tests.support.hotstrings.matcher_drive")

local auto, ending = Drive.auto, Drive.ending

local function engine()
	return Drive.engine({ auto("zz", "x") })
end

--- Types a final rule that changes nothing, which claims its text.
local function claimed()
	local owner = Drive.engine({ auto("sru", "sru", { final_result = true }), ending("sr", "sur"),
		ending("ab", "X") })
	helpers.assert_nil(Drive.type(owner, "sru"))
	return owner
end

helpers.describe("shared.matcher: the word start through edits", function()
	helpers.it("is restored by a long pause", function()
		local owner = engine()
		owner:reset(false)
		Drive.type(owner, "ab")
		helpers.assert_eq(owner:reset_after_pause(), true)
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), true)
		helpers.assert_eq(owner:buffer_length(), 0)
	end)

	helpers.it("stays unknown while a Backspace leaves characters", function()
		local owner = engine()
		owner:reset(false)
		Drive.type(owner, "ab")
		owner:backspace()
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), false)
		owner:backspace()
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), true)
	end)

	helpers.it("promises no empty line after a Backspace into unknown text", function()
		local owner = engine()
		owner:reset(false)
		owner:backspace()
		Drive.type(owner, "a")
		owner:backspace()
		owner:backspace()
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), false)
	end)

	helpers.it("promises no empty line after a restore", function()
		local owner = engine()
		owner:reset(true, true)
		owner:restore("a", false, false)
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), false)
		owner:backspace()
		owner:backspace()
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), false)
	end)
end)

helpers.describe("shared.matcher: the hand-typed count", function()
	helpers.it("follows Backspace and never goes below zero", function()
		local owner = engine()
		Drive.type(owner, "abc")
		helpers.assert_eq(owner:hand_typed(), 3)
		owner:backspace()
		helpers.assert_eq(owner:hand_typed(), 2)
		owner:backspace()
		owner:backspace()
		owner:backspace()
		helpers.assert_eq(owner:hand_typed(), 0)
	end)

	helpers.it("ends on demand, on a reset and on a restore", function()
		local owner = engine()
		for _, stop in ipairs({ owner.forget_hand_typed, owner.reset,
			function(self) self:restore("abc", true, false) end }) do
			Drive.type(owner, "ab")
			stop(owner)
			helpers.assert_eq(owner:hand_typed(), 0)
		end
	end)
end)

helpers.describe("shared.matcher: the claim of a rule that changes nothing", function()
	helpers.it("ends with a Backspace", function()
		local owner = claimed()
		owner:backspace()
		helpers.assert_eq(Drive.key(owner, " ").replacement, "sur")
	end)

	for name, clear in pairs({
		reset = function(owner) owner:reset() end,
		restore = function(owner) owner:restore("", true, false) end,
	}) do
		helpers.it("ends with a " .. name .. ", before a composed key", function()
			local owner = claimed()
			clear(owner)
			helpers.assert_eq(Drive.key(owner, "ab ", { is_terminator = true }).replacement, "X")
		end)
	end

	helpers.it("is not held by an engine that has typed nothing", function()
		local owner = Drive.engine({ ending("ab", "X") })
		helpers.assert_eq(Drive.key(owner, "ab ", { is_terminator = true }).replacement, "X")
	end)
end)

helpers.describe("shared.matcher: an expansion applied to the buffer", function()
	helpers.it("ignores what is no result", function()
		local owner = engine()
		Drive.type(owner, "ab")
		owner:apply_expansion(nil)
		helpers.assert_eq(owner:current_buffer(), "ab")
	end)

	helpers.it("erases and appends only what the result states", function()
		local owner = engine()
		Drive.type(owner, "ab")
		owner:apply_expansion({ replacement = "cd" })
		helpers.assert_eq(owner:current_buffer(), "abcd")
		owner:apply_expansion({ backspace_count = 1 })
		helpers.assert_eq(owner:current_buffer(), "abc")
	end)

	helpers.it("leaves a final text to the owner's own reset", function()
		local owner, called = engine(), 0
		Drive.type(owner, "ab")
		owner:forget_final_output(function() called = called + 1 end)
		helpers.assert_eq(called, 1)
		helpers.assert_eq(owner:current_buffer(), "ab")
		owner:forget_final_output()
		helpers.assert_eq(owner:current_buffer(), "")
	end)
end)

helpers.describe("shared.matcher: a restore it refuses, blaming the caller", function()
	helpers.it("needs a text, a boundary and a time or false", function()
		local owner = engine()
		for message, arguments in pairs({
			["the text must be a string"] = { 5, true, false },
			["the boundary must be a boolean"] = { "a", nil, false },
			["the time must be a number or false"] = { "a", true, "now" },
		}) do
			local ok, err = pcall(function()
				owner:restore(arguments[1], arguments[2], arguments[3])
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("test_buffer_edits%.lua:%d+: engine:restore%(%): ") ~= nil, err)
			helpers.assert_contains(tostring(err), message)
		end
	end)
end)
