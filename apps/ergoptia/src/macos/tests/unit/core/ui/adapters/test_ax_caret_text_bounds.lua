--- tests/unit/core/ui/adapters/test_ax_caret_text_bounds.lua

--- ==============================================================================
--- MODULE: Text at the Caret Bounds
--- DESCRIPTION:
--- Both sides of every bound of the caret text read, and each read that fails:
--- the answer must be unknown, never an empty or cut text.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Reads through a field answering from a plan.
local function read(plan, limit)
	local asked = {}
	return helpers.with_fresh_modules({ "core.ui.adapters.ax_caret_text", "hs.axuielement" }, function()
		local element = {
			attributeValue = function(_, name)
				local value = plan[name]
				if value == "raise" then error("x") end
				return value
			end,
			parameterizedAttributeValue = function(_, _, range)
				asked[#asked + 1] = range
				if plan.text then return plan.text(range) end
				return ("x"):rep(range.length)
			end,
		}
		package.loaded["hs.axuielement"] = { systemWideElement = function()
			return { attributeValue = function(_, name)
				assert(name == "AXFocusedUIElement")
				if plan.focus == "raise" then error("x") end
				if plan.focus == "none" then return nil end
				return element
			end }
		end }
		return require("core.ui.adapters.ax_caret_text").read(limit), asked
	end)
end

local function at(location, length, count)
	return { AXSelectedTextRange = { location = location, length = length }, AXNumberOfCharacters = count }
end

helpers.describe("ax_caret_text bounds", function()
	helpers.it("asks exactly the two ranges around the caret", function()
		local field, asked = read(at(10, 0, 30), 4)
		helpers.assert_eq(asked, { { location = 6, length = 4 }, { location = 10, length = 4 } })
		helpers.assert_eq(field, { selected = false, before = "xxxx", after = "xxxx",
			cut_before = true, cut_after = true })
	end)

	helpers.it("accepts the caret at both ends of the text", function()
		local field, asked = read(at(0, 0, 3), 3)
		helpers.assert_eq(field, { selected = false, before = "", after = "xxx", cut_before = false, cut_after = false })
		helpers.assert_eq(#asked, 1)
		field = read(at(3, 0, 3), 3)
		helpers.assert_eq(field, { selected = false, before = "xxx", after = "", cut_before = false, cut_after = false })
	end)

	helpers.it("reports one selected character as a selection", function()
		local field, asked = read(at(0, 1, 3), 3)
		helpers.assert_eq(field, { selected = true })
		helpers.assert_eq(asked, {})
	end)

	local unknown = {
		{ "a caret before the text", at(-1, 0, 3) }, { "a caret past the text", at(4, 0, 3) },
		{ "no count", at(0, 0, nil) }, { "a text count", at(0, 0, "3") },
		{ "no location", { AXSelectedTextRange = { length = 0 }, AXNumberOfCharacters = 3 } },
		{ "no length", { AXSelectedTextRange = { location = 0 }, AXNumberOfCharacters = 3 } },
		{ "a raising range", { AXSelectedTextRange = "raise", AXNumberOfCharacters = 3 } },
		{ "a number as range", { AXSelectedTextRange = 3, AXNumberOfCharacters = 3 } },
		{ "a raising focus read", { focus = "raise" } }, { "no focused element", { focus = "none" } },
	}
	for _, case in ipairs(unknown) do
		helpers.it("is unknown with " .. case[1], function()
			helpers.assert_nil((read(case[2], 3)))
		end)
	end

	helpers.it("is unknown when either side cannot be read", function()
		for _, broken in ipairs({ 0, 2 }) do
			local plan = at(2, 0, 4)
			plan.text = function(range) if range.location ~= broken then return "ab" end end
			helpers.assert_nil((read(plan, 2)), "side at " .. broken)
		end
	end)
end)

return true
