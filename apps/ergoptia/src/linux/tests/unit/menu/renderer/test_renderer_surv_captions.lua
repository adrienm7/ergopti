--- tests/unit/menu/renderer/test_renderer_surv_captions.lua

--- ==============================================================================
--- MODULE: Renderer Template Caption Refusals (Linux)
--- DESCRIPTION:
--- A template group is found by any key its owner put in `children`, so the
--- caption readers are the only place an unusable identity or key of a group is
--- refused. The same holds for a caption getter named by an empty string.
--- ==============================================================================

local h = require("tests.helpers")
local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local TEXTS = { Title = "Count %s", Key = "Word", [""] = "Empty", [7] = "Seven" }

local function rows_of(item, getters, texts)
	local renderer = Fixture.bind({ menu = { item } }, { texts = texts or TEXTS })
	local children = {}
	if item.id ~= nil then children[item.id] = {} end
	return renderer.template_rows("menu", {}, getters, children)
end

local function value() return "v" end

h.describe("template captions", function()
	h.it("refuses a group with computed values under an empty or non-text identity", function()
		for _, id in ipairs({ "", 1 }) do
			h.assert_nil(rows_of({ type = "group", id = id, i18n = "Title", caption_getters = { "n" } }, { n = value }))
		end
	end)

	h.it("refuses a group with an explicit affix under an unusable identity or key", function()
		local base = { type = "group", id = "g", i18n = "Key", caption_layout = "prefix",
			caption_joiner = " ", caption_getter = "n" }
		h.assert_eq(rows_of(base, { n = value }), { { label = "Word v", items = {} } })
		for _, change in ipairs({ { id = "" }, { id = 1 }, { i18n = "" }, { i18n = 7 } }) do
			h.assert_nil(rows_of(Fixture.with(base, change), { n = value }))
		end
	end)

	h.it("refuses a caption getter named by an empty string, although one is registered", function()
		for _, kind in ipairs({ "label", "section_header" }) do
			h.assert_nil(rows_of({ type = kind, id = "l", i18n = "Title", caption_getter = "" }, { [""] = value }))
		end
	end)

	h.it("refuses a row whose translation is not text, without raising", function()
		local ok, rows = pcall(rows_of, { type = "group", id = "g", i18n = "Number", caption_getters = { "n" } },
			{ n = value }, { Number = 5 })
		h.assert_true(ok)
		h.assert_nil(rows)
	end)
end)
