--- tests/unit/hotstrings/ui/test_ax_caret_text.lua

--- ==============================================================================
--- MODULE: Text at the Caret Test (macOS driver)
--- DESCRIPTION:
--- The focused field says through Accessibility whether something is selected and
--- what stands on both sides of its caret, within a bound; a field that fails to
--- answer is unknown, never « nothing selected ».
--- ==============================================================================

local helpers = require("tests.helpers")

--- Reads a field of ASCII text through a fake Accessibility element.
--- @param text string|nil The field's text, nil for one that gives none.
--- @param location number
--- @param length number
--- @param limit number
--- @return table|nil field
--- @return number asked The longest range asked.
local function read(text, location, length, limit)
	local saved, asked = package.loaded["hs.axuielement"], 0
	local element = {
		attributeValue = function(_, name)
			if name == "AXSelectedTextRange" then return location and { location = location, length = length } end
			if name == "AXNumberOfCharacters" then return text and #text end
			error("unexpected attribute " .. name)
		end,
		parameterizedAttributeValue = function(_, name, range)
			helpers.assert_eq(name, "AXStringForRange")
			asked = math.max(asked, range.length)
			return text:sub(range.location + 1, range.location + range.length)
		end,
	}
	package.loaded["hs.axuielement"] = { systemWideElement = function()
		return { attributeValue = function() return element end }
	end }
	package.loaded["core.ui.adapters.ax_caret_text"] = nil
	local ok, field = pcall(function() return require("core.ui.adapters.ax_caret_text").read(limit) end)
	package.loaded["hs.axuielement"] = saved
	package.loaded["core.ui.adapters.ax_caret_text"] = nil
	if not ok then error(field, 0) end
	return field, asked
end

helpers.describe("text at the caret (macOS)", function()
	helpers.it("reads both sides within the bound and says where it stopped", function()
		local field, asked = read("one two three four", 9, 0, 5)
		helpers.assert_eq(field.selected, false)
		helpers.assert_eq(field.before .. "|" .. field.after, "two t|hree ")
		helpers.assert_eq(tostring(field.cut_before) .. tostring(field.cut_after), "truetrue")
		helpers.assert_eq(asked, 5)
		field = read("ab", 2, 0, 5)
		helpers.assert_eq(field.before .. "|" .. field.after, "ab|")
		helpers.assert_eq(tostring(field.cut_before) .. tostring(field.cut_after), "falsefalse")
	end)

	helpers.it("says that something is selected without reading it", function()
		local field, asked = read("secret", 0, 6, 5)
		helpers.assert_eq(field.selected, true)
		helpers.assert_nil(field.before)
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("answers nothing for a field that does not say", function()
		helpers.assert_nil(read("ab", nil, nil, 5))
		helpers.assert_nil(read(nil, 0, 0, 5))
		helpers.assert_nil(read("ab", 9, 0, 5))
	end)
end)
