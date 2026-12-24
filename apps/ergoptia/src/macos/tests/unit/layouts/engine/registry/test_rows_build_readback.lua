--- tests/unit/layouts/engine/registry/test_rows_build_readback.lua

--- ==============================================================================
--- MODULE: Layout Rows Build: the Read-back (macOS)
--- DESCRIPTION:
--- A number-row build is kept only when the keyboard probe types its cells. The
--- comparison is exact in both directions: a dead key is not its text, a wrong
--- count proves nothing, and a key the layout leaves empty must type nothing
--- rather than shift every key after it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Build = require("layouts.engine.registry.rows_build")

local A = { Kind = "text", Text = "a" }
local DEAD = { Kind = "dead", Action = "circumflex", State = "circumflex", Text = "^" }

--- A receipt of the probe from { text, dead } pairs, on key codes 10, 11, …
local function receipt(...)
	local levels = {}
	for index, level in ipairs({ ... }) do
		levels[index] = { code = 9 + index, text = level[1], dead = level[2] == true, direct = level[1] ~= "" and not level[2] }
	end
	return { version = 1, levels = levels }
end

helpers.describe("layout rows build: the probe's cells against the build's", function()
	helpers.it("accepts a key the layout leaves empty when it types nothing (rows-readback-empty-key)", function()
		local cells = { digits = { { plain = A }, {} }, edges = { { plain = A }, {} } }
		helpers.assert_eq({ Build.compare_readback(cells, receipt({ "a" }, { "" }, { "a" }, { "" })) }, { true, "4 keys" })
		for _, typed in ipairs({ { "x" }, { "", true } }) do
			local matches, detail = Build.compare_readback(cells, receipt({ "a" }, typed, { "a" }, { "" }))
			helpers.assert_eq(matches, false)
			helpers.assert_contains(detail, "key 11")
		end
	end)

	helpers.it("tells a text cell from another text and from a dead key", function()
		for _, case in ipairs({
			{ A, { "a" }, true }, { A, { "b" }, false }, { A, { "a", true }, false }, { A, { "" }, false },
			{ DEAD, { "", true }, true }, { DEAD, { "^", true }, true }, { DEAD, { "^" }, false },
		}) do
			local matches, detail = Build.compare_readback({ digits = {}, edges = { { plain = case[1] } } }, receipt(case[2]))
			helpers.assert_eq(matches, case[3], detail)
		end
	end)

	helpers.it("names the first key that differs, what it types and what the build holds", function()
		local cells = { digits = { { plain = A }, { plain = DEAD } }, edges = { {} } }
		local _, text = Build.compare_readback(cells, receipt({ "a" }, { "é" }, { "x" }))
		for _, part in ipairs({ "key 11", "'é'", "dead '^'" }) do helpers.assert_contains(text, part) end
		helpers.assert_eq(text, "key 11 types 'é', the build holds dead '^'")
		local _, dead = Build.compare_readback(cells, receipt({ "q", true }, { "é" }, { "x" }))
		for _, part in ipairs({ "key 10", "'q' (dead)", "text 'a'" }) do helpers.assert_contains(dead, part) end
		local _, empty = Build.compare_readback(cells, receipt({ "a" }, { "", true }, { "x" }))
		for _, part in ipairs({ "key 12", "'x'", "nothing" }) do helpers.assert_contains(empty, part) end
	end)

	helpers.it("proves nothing from a receipt that is absent or read another number of keys", function()
		local cells = { digits = { { plain = A } }, edges = { { plain = A } } }
		for _, case in ipairs({ { nil, "0" }, { "text", "0" }, { {}, "0" }, { { levels = "text" }, "0" },
			{ receipt({ "a" }), "1" }, { receipt({ "a" }, { "a" }, { "a" }), "3" } }) do
			local matches, detail = Build.compare_readback(cells, case[1])
			helpers.assert_eq(matches, false)
			helpers.assert_eq(detail, "the probe read " .. case[2] .. " keys, 2 expected")
		end
	end)
end)
