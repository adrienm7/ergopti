--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_erasures.lua

--- ==============================================================================
--- MODULE: Typography After a Backspace
--- DESCRIPTION:
--- The drivers hand the layer the text that opens a word and empty their own
--- buffer. An undo or a Backspace then changes what is on screen, and the layer
--- must not keep a mark or a space the screen no longer holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Typography = require("hotstrings.engine.dynamic.typography")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root() .. "/../_shared/hotstrings/data/typography.json", "rb"))
local rules = Typography.compile(assert(Json.decode(handle:read("*a"))))
handle:close()

local fr = rules.data.languages.fr

local function engine()
	return Typography.new(rules, { language = "fr", apostrophe = true, quotes = true,
		spaces = true, ellipsis = true, dashes = true })
end

local function typed(self, char, before)
	return self:typed(char, before, before == "", true)
end

--- Types `un "` as a driver does: the layer keeps the line that opens a word.
local function opened()
	local self = engine()
	local edit = typed(self, '"', "un ")
	helpers.assert_eq(edit.insert, "«" .. fr.quote_space)
	self:hold("un " .. edit.insert)
	return self, edit
end

helpers.describe("typography: a conversion taken back, then erased", function()
	helpers.it("forgets the quotation the undo took back", function()
		local self, edit = opened()
		-- The first Backspace gives the straight quote back, the second erases it.
		self:undone(edit.erase)
		self:erased('"')
		helpers.assert_eq(self.held, "")
		local closing = typed(self, '"', "un mot")
		helpers.assert_true(closing == nil or not closing.insert:find("»", 1, true))
	end)

	helpers.it("keeps the text held before the undone edit", function()
		local self = engine()
		self:hold("l'eau. ")
		local edit = typed(self, '"', "")
		self:hold(edit.insert)
		self:undone(edit.erase)
		helpers.assert_eq(self.held, "l'eau. ")
	end)
end)

helpers.describe("typography: a Backspace into the text the layer keeps", function()
	helpers.it("drops the erased character, so no space is replaced that is gone", function()
		local self = engine()
		self:hold("« v ")
		self:erased(nil)
		local edit = typed(self, "?", "")
		helpers.assert_eq(edit and edit.erase, "?")
	end)

	helpers.it("closes the remembered quotation once its mark is erased", function()
		local self = opened()
		self:erased(nil)
		self:erased(nil)
		helpers.assert_eq(self.held, "un ")
		local long = string.rep("a", rules.data.context_chars + 1) .. " "
		local edit = typed(self, '"', long)
		helpers.assert_eq(edit and edit.insert, "«" .. fr.quote_space)
	end)

	helpers.it("closes it when the mark is erased from the driver's own text", function()
		local self = engine()
		typed(self, '"', "")
		self:erased("«")
		local long = string.rep("a", rules.data.context_chars + 1) .. " "
		local edit = typed(self, '"', long)
		helpers.assert_eq(edit and edit.insert, "«" .. fr.quote_space)
	end)
end)
