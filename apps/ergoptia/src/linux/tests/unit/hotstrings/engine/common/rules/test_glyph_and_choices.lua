--- tests/unit/hotstrings/engine/common/rules/test_glyph_and_choices.lua

--- Which symbol a preview badge may show, how large the badge is, and which
--- explicit category choice is reported as naming something removed.
local helpers = require("tests.helpers")
local Glyph = require("hotstrings.engine.category_glyph")
local Choices = require("hotstrings.engine.choice_catalogue")

helpers.describe("common category glyph: what may be shown", function()
	helpers.it("admits one visible character at every encoding length", function()
		for _, value in ipairs({ "!", "~", "\194\161", "\195\128", "\195\191", "\223\191", "\224\160\128",
			"\225\191\191", "\226\128\139", "\226\128\167", "\226\128\170", "\226\191\191", "\227\128\129",
			"\237\159\191", "\238\128\128", "\239\191\189", "\240\144\128\128", "\244\143\191\191" }) do
			helpers.assert_eq(Glyph.is_glyph(value, 1), true, (value:gsub(".", function(c) return c:byte() .. " " end)))
		end
	end)

	helpers.it("refuses spaces, controls and broken encodings", function()
		for _, value in ipairs({ "", " ", "\31", "\127", "\194\128", "\194\160", "\226\128\128", "\226\128\138",
			"\226\128\168", "\226\128\169", "\227\128\128", "\193\191", "\224\159\191", "\237\160\128",
			"\237\191\191", "\240\143\191\191", "\244\144\128\128", "\245\128\128\128", "\128", "\195",
			"a\195", "\195\127", "\195\192", "\226\130" }) do
			helpers.assert_eq(Glyph.is_glyph(value, 4), false, (value:gsub(".", function(c) return c:byte() .. " " end)))
		end
		helpers.assert_eq(Glyph.is_glyph(5, 1), false)
	end)

	helpers.it("bounds the number of characters and requires that bound", function()
		helpers.assert_eq(Glyph.is_glyph("ab", 2), true)
		helpers.assert_eq(Glyph.is_glyph("abc", 2), false)
		helpers.assert_contains(helpers.assert_throws(function() Glyph.is_glyph("a", 0) end), "max_codepoints")
		helpers.assert_contains(helpers.assert_throws(function() Glyph.is_glyph("a", "1") end), "max_codepoints")
	end)

	helpers.it("accepts only a dotted key as a glyph's spoken name", function()
		helpers.assert_eq(Glyph.is_name_key("a_1.b.c_d"), true)
		for _, value in ipairs({ "a", ".b", "a.", "a b.c", "x-a.b", "a.b-", 5 }) do
			helpers.assert_eq(Glyph.is_name_key(value), false, tostring(value))
		end
	end)

	helpers.it("falls rung by rung and keeps what it refused", function()
		local out = Glyph.resolve({ meta = { glyph = " ", glyph_name_key = "bad" }, category_glyph = " ",
			default_glyph = "•", default_name_key = "a.other", max_codepoints = 1 })
		helpers.assert_eq({ out.glyph, out.name_key }, { "•", "a.other" })
		helpers.assert_eq(out.rejected, { glyph = " ", glyph_name_key = "bad" })
		local own = Glyph.resolve({ meta = { glyph = "★" }, category_glyph = "✓", category_name_key = "a.cat",
			default_glyph = "•", default_name_key = "a.other", max_codepoints = 1 })
		helpers.assert_eq({ own.glyph, own.name_key }, { "★", "a.cat" })
		helpers.assert_nil(own.rejected)
		helpers.assert_eq(Glyph.resolve({ meta = "x" }), {})
		helpers.assert_eq(Glyph.resolve(), {})
	end)

	helpers.it("sizes the badge around the widest glyph", function()
		local layout = { glyph_badge_pad_x = 2, glyph_badge_pad_y = "3", glyph_badge_gap = 4 }
		helpers.assert_eq(Glyph.badge_geometry(10, 8, layout), { w = 14, h = 14, zone = 18 })
		helpers.assert_eq(Glyph.badge_geometry(1, 1, layout), { w = 5, h = 7, zone = 9 })
		for _, width in ipairs({ 0, -1, "10" }) do
			helpers.assert_eq(Glyph.badge_geometry(width, 8, layout), { w = 0, h = 0, zone = 0 })
		end
		helpers.assert_contains(helpers.assert_throws(function() Glyph.badge_geometry(1, 1) end), "tooltip layout")
		for key in pairs(layout) do
			local broken = { glyph_badge_pad_x = 2, glyph_badge_pad_y = 3, glyph_badge_gap = 4 }
			broken[key] = nil
			helpers.assert_contains(helpers.assert_throws(function() Glyph.badge_geometry(1, 1, broken) end), key)
		end
	end)
end)

helpers.describe("common choice catalogue: retired choices", function()
	helpers.it("retires only what a published catalogue can prove gone", function()
		local catalogue = { dated = { sections = { kept = true } }, mine = { unjudged = true, sections = {} },
			user = {} }
		local function lookup(id) return catalogue[id] end
		local cases = {
			{ true, "gone", nil, true }, { true, "gone", "s", true }, { false, "gone", nil, false },
			{ "yes", "gone", nil, false }, { true, "mine", "any", false }, { true, "user", "any", false },
			{ true, "dated", nil, false }, { true, "dated", "kept", false }, { true, "dated", "old", true },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(Choices.is_retired(case[1], lookup, case[2], case[3]), case[4], "case " .. index)
		end
		helpers.assert_contains(helpers.assert_throws(function() Choices.is_retired(true, nil, "a") end), "lookup")
	end)
end)
