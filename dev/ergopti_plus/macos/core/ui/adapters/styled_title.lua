--- core/ui/adapters/styled_title.lua

--- ==============================================================================
--- MODULE: Styled Menu Title (Hammerspoon)
--- DESCRIPTION:
--- Builds the hs.styledtext a menu row's title may be: hs.menubar draws a
--- styled title with its own font and colours per span. The tray's shortcut
--- hints (menu/ui/builder/shortcut_hint.lua) name their spans as plain data and
--- this adapter is the one place that turns them into the native object, and
--- the one that measures a text in a menu font (the hint's tab stop).
--- ==============================================================================

local M = {}

local hs = hs

--- Concatenates styled spans into one title.
--- @param spans table Array of { text = string, attributes = table } (hs.styledtext attributes).
--- @return any title An hs.styledtext.
function M.compose(spans)
	assert(type(spans) == "table" and #spans > 0, "styled title: no span to draw")
	local title = nil
	for _, span in ipairs(spans) do
		assert(type(span.text) == "string" and type(span.attributes) == "table",
			"styled title: a span needs its text and its attributes")
		local piece = hs.styledtext.new(span.text, span.attributes)
		title = title == nil and piece or title .. piece
	end
	return title
end

--- Width of a text drawn on one line in a font.
--- @param text string The text to measure.
--- @param font table { name, size } (hs.styledtext font attributes).
--- @return number|nil width In points, nil when AppKit cannot measure it.
--- @return string|nil error Why the text was not measured.
function M.width(text, font)
	assert(type(text) == "string", "styled title: only a string is measured")
	assert(type(font) == "table" and type(font.name) == "string" and type(font.size) == "number",
		"styled title: a width needs its font name and size")
	local ok, size = pcall(hs.drawing.getTextDrawingSize, text, { font = font.name, size = font.size })
	if not ok then return nil, tostring(size) end
	if type(size) ~= "table" or type(size.w) ~= "number" then return nil, "hs.drawing gave no width" end
	return size.w, nil
end

return M
