--- tests/unit/hotstrings/engine/matcher/instance/test_buffer_bounds.lua

--- ==============================================================================
--- MODULE: The Rolling Buffer's Bound (shared)
--- DESCRIPTION:
--- The buffer holds 256 characters; past them its start is no word start and no
--- empty line, whichever way the text grew.
--- ==============================================================================

local helpers = require("tests.helpers")
local Drive = require("tests.support.hotstrings.matcher_drive")

local CAPACITY = 256

--- The three ways the text grows, each by `count` characters.
local GROW = {
	typing = function(engine, count)
		for _ = 1, count do Drive.key(engine, "m") end
	end,
	["an expansion"] = function(engine, count)
		engine:apply_expansion({ replacement = string.rep("m", count), backspace_count = 0 })
	end,
}

local function empty(engine)
	while engine:buffer_length() > 0 do engine:backspace() end
end

local function engine()
	return Drive.engine({ Drive.auto("zz", "x") })
end

helpers.describe("shared.matcher: the buffer keeps its last 256 characters", function()
	for way, grow in pairs(GROW) do
		helpers.it("keeps the word start at exactly the bound, by " .. way, function()
			local owner = engine()
			grow(owner, CAPACITY)
			helpers.assert_eq(owner:buffer_length(), CAPACITY)
			helpers.assert_eq(owner:buffer_starts_at_word_boundary(), true)
			grow(owner, 1)
			helpers.assert_eq(owner:buffer_length(), CAPACITY)
			helpers.assert_eq(owner:buffer_starts_at_word_boundary(), false)
		end)

		helpers.it("forgets the empty line once it evicted text, by " .. way, function()
			local owner = engine()
			owner:reset(true, true)
			grow(owner, CAPACITY + 1)
			empty(owner)
			helpers.assert_eq(owner:buffer_starts_at_word_boundary(), true)
			owner:backspace()
			helpers.assert_eq(owner:buffer_starts_at_word_boundary(), false)
		end)
	end

	for way, grow in pairs(GROW) do
		helpers.it("drops the oldest character first, by " .. way, function()
			local owner = engine()
			owner:restore("ab", true, false)
			grow(owner, CAPACITY - 1)
			helpers.assert_eq(owner:current_buffer(), "b" .. string.rep("m", CAPACITY - 1))
		end)
	end

	helpers.it("bounds a restored text and its word start", function()
		local owner = engine()
		owner:restore(string.rep("m", CAPACITY), true, false)
		helpers.assert_eq(owner:buffer_length(), CAPACITY)
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), true)
		owner:restore(string.rep("m", CAPACITY) .. "n", true, false)
		helpers.assert_eq(owner:buffer_length(), CAPACITY)
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), false)
		helpers.assert_eq(owner:current_buffer(), string.rep("m", CAPACITY - 1) .. "n")
		owner:restore("ab" .. string.rep("m", CAPACITY - 1), true, false)
		helpers.assert_eq(owner:current_buffer(), "b" .. string.rep("m", CAPACITY - 1))
	end)
end)
