--- tests/unit/menu/renderer/test_renderer_survivors_captions_mut.lua

--- ==============================================================================
--- MODULE: Renderer Caption Identity Refusals
--- DESCRIPTION:
--- A group that a child template captions from its own getters must still carry
--- a usable identity and label key: nothing before the caption rule checks them
--- on that path.
--- ==============================================================================

local h = require("tests.helpers")
local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local answers, with = Fixture.answers, Fixture.with

-- A key without a text of its own would be refused by the translation check
-- alone: each invalid key gets one, so only the declaration rule can refuse it.
local TEXTS = { k = "Caption", [""] = "Empty", [5] = "Five", word = "Word %s" }

local CHILDREN = { go = { { label = "child" } }, [""] = { { label = "child" } }, [5] = { { label = "child" } } }

--- Supplies one declaration as a child template of its own.
--- @return table|nil rows, table lines
local function template(item, getters)
	local renderer, lines = Fixture.bind({ menu = { item } }, { texts = TEXTS })
	return renderer.template_rows("menu", {}, getters, CHILDREN), lines
end

h.describe("renderer survivors: ordered caption values", function()
	local item = { type = "group", id = "go", i18n = "word", caption_getters = { "a" } }
	local getters = { a = answers("one") }

	h.it("captions a group that declares its identity", function()
		local rows, lines = template(item, getters)
		h.assert_eq(rows[1].label, "Word one")
		h.assert_eq(lines, {})
	end)

	h.it("refuses a group whose identity is empty or not a name", function()
		for _, id in ipairs({ "", 5 }) do
			local rows, lines = template(with(item, { id = id }), getters)
			h.assert_nil(rows, "identity " .. tostring(id))
			h.assert_eq(lines, {})
		end
	end)
end)

h.describe("renderer survivors: caption layout", function()
	local item = { type = "group", id = "go", i18n = "k", caption_layout = "suffix", caption_joiner = " ",
		caption_getter = "v" }
	local getters = { v = answers("42") }

	h.it("joins the value to the caption of a group that declares its identity", function()
		local rows, lines = template(item, getters)
		h.assert_eq(rows[1].label, "42 Caption")
		h.assert_eq(lines, {})
	end)

	h.it("refuses a group without a usable identity or label key", function()
		local changes = { { id = "" }, { id = 5 }, { i18n = "" }, { i18n = 5 } }
		for index, change in ipairs(changes) do
			local rows, lines = template(with(item, change), getters)
			h.assert_nil(rows, "change " .. index)
			h.assert_eq(lines, { "error|Invalid explicit caption source — row refused." }, "change " .. index)
		end
	end)
end)
