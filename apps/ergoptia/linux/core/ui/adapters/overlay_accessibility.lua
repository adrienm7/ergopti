--- core/ui/adapters/overlay_accessibility.lua

--- ==============================================================================
--- MODULE: Overlay Accessibility (Linux)
--- DESCRIPTION:
--- What the drawn preview window (graphics_renderer.lua) tells a screen reader,
--- and how it follows the desktop's high contrast and text scale.
--- ==============================================================================

local M = {}

local SystemA11y = require("core.ui.adapters.system_accessibility")

--- The plain text of a preview, for AT-SPI: the rows that will be sent, each
--- with the category its glyph stands for first, as the badge comes first in
--- the row, then its trigger, never the struck-through alternatives. The glyph
--- itself is not read: its name is.
--- @param rows table Array of { text, label?, glyph?, glyph_name_key?, dimmed?, struck? }.
--- @return string
function M.accessible_text(rows)
	local parts = {}
	for _, row in ipairs(type(rows) == "table" and rows or {}) do
		if type(row) == "table" and type(row.text) == "string" and row.text ~= "" and not row.dimmed and not row.struck then
			local label = type(row.label) == "string" and row.label ~= "" and (" " .. row.label) or ""
			local category = ""
			if type(row.glyph) == "string" and row.glyph ~= "" and type(row.glyph_name_key) == "string" then
				category = require("core.i18n.engine.i18n").get(row.glyph_name_key) .. ", "
			end
			parts[#parts + 1] = category .. row.text .. label
		end
	end
	return table.concat(parts, "; ")
end

-- Whether a running screen reader is told the drawn previews and finished
-- predictions (hotstrings.preview_announcements, the menu's switch since
-- 2026-11-21); set through the preview's toggles.
local _announcements_enabled = true

--- Lets or stops Orca being told the previews and finished predictions.
--- @param enabled boolean
function M.set_announcements_enabled(enabled)
	_announcements_enabled = enabled == true
end

--- @return boolean
function M.announcements_enabled()
	return _announcements_enabled
end

--- Names the window for AT-SPI. A cairo surface has no text a screen reader
--- can read: the window carries it as its accessible name. Its role is a
--- tooltip, or a notification while the desktop's screen reader is on, which
--- Orca speaks when it appears (decided 2026-11-17). The menu's
--- hotstrings.preview_announcements switch (2026-11-21) keeps the tooltip role
--- with the screen reader on, so Orca reads the window only when reached.
--- @param window userdata|table The GTK window.
--- @param atk table|nil The Atk namespace; nil leaves the window unnamed.
--- @param rows table
--- @param screen_reader boolean
--- @return boolean described
function M.describe_window(window, atk, rows, screen_reader)
	local notify = screen_reader and _announcements_enabled
	return SystemA11y.name_window(window, atk, notify and "NOTIFICATION" or "TOOL_TIP", M.accessible_text(rows))
end

--- The panel colour under the desktop's high-contrast setting: opaque, so
--- the text stands on its own colour, not on whatever lies behind.
--- @param background table { red, green, blue, alpha }
--- @param high_contrast boolean
--- @return table
function M.contrast_background(background, high_contrast)
	if not high_contrast or type(background) ~= "table" then return background end
	return { red = background.red, green = background.green, blue = background.blue, alpha = 1 }
end

-- The last scaled style, kept so a preview per keystroke builds no table.
local _scaled = { base = nil, factor = nil, style = nil }

--- The style at the desktop's text scale (GNOME « Large text »,
--- text-scaling-factor): GTK scales its own widgets by it, but the preview
--- sets its Pango sizes itself, so every font size is multiplied here, as the
--- Windows tooltips follow « Make text bigger ». The panel is measured from
--- its text, so it grows with it; the paddings stay.
--- @param style table From core/ui/ui/tooltip/config.lua; never mutated.
--- @param factor number|nil The text-scaling-factor; nil or 1 keeps the style.
--- @return table
function M.scaled_style(style, factor)
	if type(factor) ~= "number" or factor == 1 then return style end
	if _scaled.base == style and _scaled.factor == factor then return _scaled.style end
	local scaled = {}
	for key, value in pairs(style) do scaled[key] = value end
	scaled.sizes = {}
	for key, size in pairs(style.sizes) do scaled.sizes[key] = size * factor end
	_scaled.base, _scaled.factor, _scaled.style = style, factor, scaled
	return scaled
end

return M
