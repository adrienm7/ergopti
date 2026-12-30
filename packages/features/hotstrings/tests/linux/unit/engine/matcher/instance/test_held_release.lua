--- tests/unit/hotstrings/engine/matcher/instance/test_held_release.lua

--- ==============================================================================
--- MODULE: The Hotstring That Waits (shared)
--- DESCRIPTION:
--- One that cannot be taken back waits while a longer one is possible: what
--- makes it wait, what its release erases and types back, and that nothing is
--- left waiting afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Drive = require("tests.support.hotstrings.matcher_drive")

local auto = Drive.auto

local function engine(shorter, others)
	local catalogue = { auto("ab", "", shorter), auto("abcd", "L") }
	for _, mapping in ipairs(others or {}) do catalogue[#catalogue + 1] = mapping end
	return Drive.engine(catalogue)
end

helpers.describe("shared.matcher: what makes a hotstring wait", function()
	helpers.it("waits for an action, a template or a pressed key", function()
		for _, fields in ipairs({ { action = "open" }, { template = {} }, { has_key_tokens = true } }) do
			local owner = engine(fields)
			helpers.assert_eq(owner:is_waiting(), false)
			helpers.assert_nil(Drive.type(owner, "ab"))
			helpers.assert_eq(owner:is_waiting(), true)
		end
	end)
end)

helpers.describe("shared.matcher: releasing the one that waited", function()
	helpers.it("erases the keys typed since and types them back", function()
		local owner = engine({ action = "open" })
		Drive.type(owner, "ab")
		local result = Drive.key(owner, "z")
		helpers.assert_eq(result.action, "open")
		helpers.assert_eq(result.backspace_count, 3)
		helpers.assert_eq(result.end_char, true)
		helpers.assert_eq(result.consume_terminator, false)
		helpers.assert_eq(result.terminator, "z")
		helpers.assert_eq(result.replay_terminator, "z")
		helpers.assert_eq(owner:is_waiting(), false)
	end)

	helpers.it("edits nothing for an action that keeps its trigger", function()
		local owner = engine({ action = "open", erase_trigger = false })
		Drive.type(owner, "ab")
		local result = Drive.key(owner, "z")
		helpers.assert_eq(result.backspace_count, 0)
		helpers.assert_nil(result.terminator)
	end)

	helpers.it("drops it for another hotstring that covers more", function()
		local owner = engine({ action = "open" }, { auto("abz", "W") })
		Drive.type(owner, "ab")
		helpers.assert_eq(Drive.key(owner, "z").replacement, "W")
		helpers.assert_eq(owner:is_waiting(), false)
	end)

	helpers.it("waits no more after a Backspace or a reset", function()
		for _, stop in ipairs({ "backspace", "reset" }) do
			local owner = engine({ action = "open" })
			Drive.type(owner, "ab")
			owner[stop](owner)
			helpers.assert_eq(owner:is_waiting(), false)
		end
		local owner = engine({ action = "open" })
		Drive.type(owner, "ab")
		owner:restore("x", true, false)
		helpers.assert_eq(owner:is_waiting(), false)
	end)
end)

helpers.describe("shared.matcher: keys and rows around a waiting or longer one", function()
	helpers.it("ignores a key that is no text", function()
		local owner = Drive.engine({ auto("ab", "X") })
		Drive.key(owner, "a")
		for _, ch in ipairs({ "", 5, false }) do
			helpers.assert_nil(owner:on_char(ch))
		end
		helpers.assert_nil(owner:on_char(nil))
		helpers.assert_eq(owner:current_buffer(), "a")
	end)

	helpers.it("lists no more rows than asked, the longer ones included", function()
		local owner = Drive.engine({ auto("ab", "X"), auto("abc", "Y"), auto("X", "shown") })
		Drive.type(owner, "ab")
		local all, over = owner:candidates(nil, "c")
		helpers.assert_eq(over, 1)
		helpers.assert_eq(#all, 2)
		helpers.assert_eq(#owner:candidates(1, "c"), 1)
	end)
end)

helpers.describe("shared.matcher: the no-break space before a French punctuation mark", function()
	local catalogue = { Drive.ending("abc", "LONG"), Drive.auto("ab", "XY") }

	helpers.it("keeps the longer end-character hotstring open for its mark", function()
		for _, space in ipairs({ Drive.NNBSP, Drive.NBSP }) do
			local owner = Drive.engine(catalogue)
			local last, results = Drive.type(owner, "abc" .. space .. ";")
			-- « ab » writes at once; « abc » takes its text back at the mark.
			helpers.assert_eq(#results, 2)
			helpers.assert_eq(last.replacement, "LONG")
			helpers.assert_eq(owner:current_buffer(), "LONG;")
		end
	end)

	helpers.it("releases the shorter one once another key follows the space", function()
		local owner = Drive.engine(catalogue)
		local _, results = Drive.type(owner, "abc" .. Drive.NNBSP .. "x")
		helpers.assert_eq(#results, 1)
		helpers.assert_eq(owner:current_buffer(), "XYc" .. Drive.NNBSP .. "x")
	end)

	helpers.it("does not wait past the space for an immediate longer one", function()
		local owner = Drive.engine({ Drive.auto("abc", "LONG"), Drive.auto("ab", "XY") })
		local _, results = Drive.type(owner, "ab" .. Drive.NNBSP)
		helpers.assert_eq(#results, 1)
		helpers.assert_eq(owner:current_buffer(), "XY" .. Drive.NNBSP)
	end)
end)
