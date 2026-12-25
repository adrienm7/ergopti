--- tests/unit/core/ui/adapters/test_styled_title_spans.lua

--- ==============================================================================
--- MODULE: Styled Title Spans And Width
--- DESCRIPTION:
--- Proves the order and attributes of the spans a menu title is composed of, the
--- native measurement it asks for, and each refusal of a malformed request.
---
--- WHY:
--- The shortcut hint tests replace this adapter's results; its own checks and
--- its two "not measured" answers had no direct proof.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.adapters.styled_title"

local StyledText = {}
StyledText.__concat = function(left, right)
	return setmetatable({ parts = table.move(right.parts, 1, #right.parts, #left.parts + 1,
		table.move(left.parts, 1, #left.parts, 1, {})) }, StyledText)
end

--- Runs a scenario over a recording hs surface.
--- @param measure function|nil hs.drawing.getTextDrawingSize.
--- @param callback function Receives the adapter.
local function with_adapter(measure, callback)
	helpers.with_stub_scope({ MODULE }, function()
		_G.hs = {
			styledtext = { new = function(text, attributes)
				return setmetatable({ parts = { { text, attributes } } }, StyledText)
			end },
			drawing = { getTextDrawingSize = measure },
		}
		callback(require(MODULE))
	end)
end

--- The message a refused call raises, without its source position.
local function refusal(callback, ...)
	local ok, err = pcall(callback, ...)
	helpers.assert_eq(ok, false)
	return (tostring(err):gsub("^.-:%d+: ", ""))
end

helpers.describe("styled menu title: compose", function()
	helpers.it("concatenates the spans in order, each with its own attributes", function()
		with_adapter(nil, function(adapter)
			local a, b, c = { size = 1 }, { size = 2 }, { size = 3 }
			helpers.assert_eq(adapter.compose({ { text = "one", attributes = a } }).parts, { { "one", a } })
			helpers.assert_eq(adapter.compose({
				{ text = "one", attributes = a }, { text = "", attributes = b }, { text = "three", attributes = c },
			}).parts, { { "one", a }, { "", b }, { "three", c } })
		end)
	end)

	helpers.it("refuses a request with no span or a malformed one", function()
		with_adapter(nil, function(adapter)
			local none = "styled title: no span to draw"
			local malformed = "styled title: a span needs its text and its attributes"
			helpers.assert_eq(refusal(adapter.compose, nil), none)
			helpers.assert_eq(refusal(adapter.compose, "text"), none)
			helpers.assert_eq(refusal(adapter.compose, {}), none)
			helpers.assert_eq(refusal(adapter.compose, { { attributes = {} } }), malformed)
			helpers.assert_eq(refusal(adapter.compose, { { text = 3, attributes = {} } }), malformed)
			helpers.assert_eq(refusal(adapter.compose, { { text = "one" } }), malformed)
			helpers.assert_eq(refusal(adapter.compose,
				{ { text = "one", attributes = {} }, { text = "two", attributes = "bold" } }), malformed)
		end)
	end)
end)

helpers.describe("styled menu title: width", function()
	local FONT = { name = "Menu", size = 13 }

	helpers.it("answers the native width of the text in the font, and no error", function()
		local asked = {}
		with_adapter(function(...) asked[#asked + 1] = table.pack(...); return { w = 42.5, h = 9 } end, function(adapter)
			helpers.assert_eq(table.pack(adapter.width("label", FONT)), table.pack(42.5, nil))
			helpers.assert_eq(asked, { table.pack("label", { font = "Menu", size = 13 }) })
		end)
	end)

	helpers.it("answers nil and why when AppKit cannot measure", function()
		with_adapter(function() error("no font", 0) end, function(adapter)
			helpers.assert_eq(table.pack(adapter.width("label", FONT)), table.pack(nil, "no font"))
		end)
		for _, answer in ipairs({ false, "42", {}, { w = "42" } }) do
			with_adapter(function() return answer end, function(adapter)
				helpers.assert_eq(table.pack(adapter.width("label", FONT)),
					table.pack(nil, "hs.drawing gave no width"))
			end)
		end
	end)

	helpers.it("refuses a text or a font it cannot measure", function()
		local measured = 0
		with_adapter(function() measured = measured + 1; return { w = 1 } end, function(adapter)
			helpers.assert_eq(refusal(adapter.width, 3, FONT), "styled title: only a string is measured")
			for _, font in ipairs({ false, "Menu", { size = 13 }, { name = 3, size = 13 }, { name = "Menu" },
				{ name = "Menu", size = "13" } }) do
				helpers.assert_eq(refusal(adapter.width, "label", font),
					"styled title: a width needs its font name and size")
			end
			helpers.assert_eq(measured, 0)
		end)
	end)
end)

return true
