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

local handle = assert(io.open(helpers.driver_root() .. "/../common/hotstrings/data/typography.json", "rb"))
local rules = Typography.compile(assert(Json.decode(handle:read("*a"))))
handle:close()

local fr = rules.data.languages.fr

local function engine(language)
	return Typography.new(rules, { language = language or "fr", apostrophe = true, quotes = true,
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

	helpers.it("keeps it once the Backspace erased all that was typed since", function()
		local self = engine()
		self:hold("l")
		typed(self, "a", "")
		self:erased("a", true)
		local edit = typed(self, "'", "")
		helpers.assert_eq(edit and edit.insert, "’")
	end)

	helpers.it("forgets it when the empty text is not that Backspace's doing", function()
		for _, erasure in ipairs({ { "b", false }, { nil, true } }) do
			local self = engine()
			self:hold("ml")
			typed(self, "a", "")
			self:erased(erasure[1], erasure[2])
			helpers.assert_nil(typed(self, "'", ""))
		end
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

helpers.describe("typography: what a Backspace keeps", function()
	local long = string.rep("a", rules.data.context_chars + 1) .. " "
	local OPENING = "«" .. fr.quote_space

	helpers.it("opens a new quotation after the undo of the opening one", function()
		local self, edit = opened()
		self:undone(edit.erase)
		local after = typed(self, '"', long)
		helpers.assert_eq(after and after.insert, OPENING)
	end)

	helpers.it("keeps the outer quotation after the undo of an inner one", function()
		local self = opened()
		local inner = typed(self, '"', long)
		self:undone(inner.erase)
		-- Elsewhere: the place of the undone edit itself is left alone.
		local again = typed(self, '"', "b" .. long:sub(2, -3) .. "c ")
		helpers.assert_eq(again and again.insert, inner.insert)
	end)

	helpers.it("keeps the quotation when another character is erased", function()
		local self = opened()
		self:erased("x")
		local after = typed(self, '"', long)
		helpers.assert_true(after ~= nil and after.insert ~= OPENING)
	end)

	helpers.it("restores nothing typed before the Backspace", function()
		local self = engine()
		typed(self, "'", "l")
		self:erased("’")
		helpers.assert_nil(typed(self, "a", "l"))
	end)

	helpers.it("completes no pending mark after a Backspace", function()
		local self = engine()
		typed(self, "'", "")
		-- The text still ends with a straight quote: another one stood there.
		self:erased("'")
		helpers.assert_nil(typed(self, "9", "'"))
	end)

	helpers.it("leaves no place alone for an undo after a Backspace", function()
		local self = engine()
		local edit = typed(self, "?", "mot")
		self:erased("x")
		self:undone(edit.erase)
		local again = typed(self, "?", "mot")
		helpers.assert_eq(again and again.insert, edit.insert)
	end)

	-- Hebrew writes one mark at both ends: erasing it says nothing of which
	-- end it was, and only an open quotation makes the key write behind a letter.
	helpers.it("keeps a quotation whose two marks are the same when one is erased", function()
		local self = engine("he")
		local he = rules.data.languages.he
		typed(self, '"', "")
		self:erased(he.quote_close)
		local after = typed(self, '"', long:sub(1, -2))
		helpers.assert_eq(after and after.insert, he.quote_close)
	end)
end)
