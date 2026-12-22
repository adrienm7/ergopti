--- core/ui/adapters/ax_caret_text.lua

--- ==============================================================================
--- MODULE: Text at the Caret (macOS)
--- DESCRIPTION:
--- What the focused field says of its selection, and the text on both sides of
--- its caret when nothing is selected, read through Accessibility for an
--- explicit action. The caller has excluded password fields.
---
--- FEATURES & RATIONALE:
--- 1. Bounded: at most `limit` characters are asked on each side, whatever the
---    length of the document.
--- 2. A field that answers no range answers nothing here: whether something is
---    selected is then unknown, never « no ».
--- ==============================================================================

local M = {}

--- One Accessibility read, nil when it fails.
--- @param element userdata|table
--- @param method string
--- @param ... any
--- @return any
local function read(element, method, ...)
	local ok, value = pcall(element[method], element, ...)
	return ok and value or nil
end

--- Reads the focused field at its caret.
--- @param limit number Characters on each side.
--- @return table|nil field { selected = boolean, before, after, cut_before, cut_after }
---   (the texts only when nothing is selected), or nil when the field does not say.
function M.read(limit)
	local ok, element = pcall(function()
		return require("hs.axuielement").systemWideElement():attributeValue("AXFocusedUIElement")
	end)
	if not ok or not element then return nil end
	local range = read(element, "attributeValue", "AXSelectedTextRange")
	if type(range) ~= "table" or type(range.location) ~= "number" or type(range.length) ~= "number" then return nil end
	if range.length > 0 then return { selected = true } end
	local count = read(element, "attributeValue", "AXNumberOfCharacters")
	if type(count) ~= "number" or range.location < 0 or range.location > count then return nil end
	local first, last = math.max(0, range.location - limit), math.min(count, range.location + limit)
	local function text(from, to)
		if from == to then return "" end
		return read(element, "parameterizedAttributeValue", "AXStringForRange", { location = from, length = to - from })
	end
	local before, after = text(first, range.location), text(range.location, last)
	if type(before) ~= "string" or type(after) ~= "string" then return nil end
	return { selected = false, before = before, after = after, cut_before = first > 0, cut_after = last < count }
end

return M
