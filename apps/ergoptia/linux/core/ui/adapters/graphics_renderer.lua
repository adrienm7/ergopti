--- core/ui/adapters/graphics_renderer.lua

--- ==============================================================================
--- MODULE: GraphicsRenderer Adapter (Linux)
--- DESCRIPTION:
--- Draws the preview tooltip: an undecorated, click-through GTK window with a
--- cairo-painted rounded panel and Pango-measured text.
---
--- WHY GTK AND CAIRO RATHER THAN A WEBVIEW:
--- The driver already embeds WebKit2GTK for its settings windows, and a tooltip
--- is not a settings window. It appears on a keystroke, must be measured before
--- it is placed (the layout maths needs the panel's size to clamp it on screen),
--- must never take focus, and must never eat a click. A WebView gives none of
--- those cheaply and costs a page load per preview.
---
--- WHY IT IS AN ADAPTER AND NOT A UI MODULE:
--- Everything here is the OS drawing surface. What to draw — which candidates,
--- in what order, dimmed or not — is core/ui/ui/tooltip/preview.lua, and the geometry
--- and colours are shared with the other two drivers. This file knows about
--- cairo and knows nothing about hotstrings.
---
--- FEATURES & RATIONALE:
--- 1. Measured, then placed. Pango reports the text extents, the panel size
---    follows from them, and only then does the shared layout decide where the
---    window goes — so the clamp has a real size to clamp.
--- 2. Click-through and focus-free. An input region of zero area makes the
---    window transparent to the pointer; accept-focus and focus-on-map are off,
---    so a preview cannot steal the keystroke that produced it.
--- 3. Degrades to nothing. Without lgi, GTK or a display, is_available() is
---    false and every call is a no-op. A driver whose expansions work must not
---    stop working because it cannot draw a hint about them.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Tint = require("core.ui.engine.tooltip.tint")
local Layout = require("core.ui.engine.tooltip.layout")
local LlmLine = require("core.ui.engine.tooltip.llm_line")
local SystemA11y = require("core.ui.adapters.system_accessibility")
local CategoryGlyph = require("hotstrings.engine.category_glyph")

local LOG = "core.ui.adapters.graphics_renderer"

-- Pango works in its own units; a point size is multiplied by this to get them.
local PANGO_SCALE = 1024

-- The window type that gets no decoration, no taskbar entry and stays above.
-- "popup" in GTK terms; the enum value is GTK_WINDOW_POPUP.
local GTK_WINDOW_POPUP = 1

-- The per-row accent bar: how wide, and how far in from the panel's left edge.
-- Deliberately inside the padding, so it reads as a marker belonging to the row
-- rather than as a border belonging to the panel, and so it cannot collide with
-- the text that starts at pad_x.
local ACCENT_BAR_WIDTH = 3
local ACCENT_BAR_INSET = 4

--- Whether a hotstring row shows a category glyph. The glyph is the row's
--- first cell, at its far left in a framed badge, so it reads as an annotation
--- and not as text the expansion types; the trigger label stays alone at the
--- right.
--- @param row table { glyph? }
--- @return boolean
function M.has_glyph(row)
	return type(row.glyph) == "string" and row.glyph ~= ""
end




-- ==============================================
-- ==============================================
-- ======= 1/ Binding ===========================
-- ==============================================
-- ==============================================

-- nil until probed; false when this machine cannot draw.
local _gtk = nil

-- The live window and its cached drawing state.
local _window = nil
local _destroying = false
local _hiding = false
local _showing = false
local _surface_rows = nil
local _style = nil
local _size = { w = 0, h = 0 }
-- The screen frame of the last draw, and the window's top-left corner.
local _screen = nil
local _position = nil

--- Binds lgi and the GTK namespaces, or records that it cannot.
--- @return table|nil { lgi, Gtk, Gdk, cairo, Pango, PangoCairo }
local function bind()
	if _gtk ~= nil then return _gtk or nil end
	_gtk = false

	local ok_lgi, lgi = pcall(require, "lgi")
	if not ok_lgi or type(lgi) ~= "table" then
		Logger.info(LOG, "lgi is not installed — no tooltip preview on this machine.")
		return nil
	end

	local ok, bound = pcall(function()
		return {
			lgi        = lgi,
			Gtk        = lgi.require("Gtk", "3.0"),
			Gdk        = lgi.require("Gdk", "3.0"),
			cairo      = lgi.cairo,
			Pango      = lgi.require("Pango"),
			PangoCairo = lgi.require("PangoCairo"),
			-- The accessibility toolkit names the window for AT-SPI; a
			-- machine without its introspection data still draws.
			Atk        = (function()
				local found, atk = pcall(lgi.require, "Atk")
				return found and atk or nil
			end)(),
		}
	end)
	if not ok or type(bound) ~= "table" then
		Logger.warn(LOG, "GTK 3 could not be bound through lgi — no tooltip preview.")
		return nil
	end

	_gtk = bound
	Logger.debug(LOG, "Tooltip renderer bound (lgi + GTK 3).")
	-- A preview can be drawn: from now on it follows the desktop's high
	-- contrast and screen reader, read in the background.
	SystemA11y.ensure_started()
	return _gtk
end

--- Test seam: forces the binding without touching a library.
--- @param value table|false|nil
function M._set_binding_for_test(value)
	_gtk = value
end

--- Whether a preview can be drawn at all.
--- @return boolean
function M.is_available()
	return bind() ~= nil
end




-- ==============================================
-- ==============================================
-- ======= 2/ Measuring =========================
-- ==============================================
-- ==============================================

--- Measures one row of text with Pango.
---
--- Measurement has to happen before placement: the shared layout clamps the
--- panel inside the screen, and it cannot do that without the panel's size. A
--- renderer that drew first and measured after would place every tooltip using
--- the PREVIOUS one's dimensions.
--- @param layout userdata A Pango layout.
--- @param text string
--- @param font string
--- @param size number Point size.
--- @return number width, number height
local function measure(layout, text, font, size)
	local g = bind()
	local description = g.Pango.FontDescription.from_string(font)
	description:set_size(size * PANGO_SCALE)
	layout:set_font_description(description)
	layout:set_text(text, -1)
	local w, h = layout:get_pixel_size()
	return w, h
end

--- The font and point size one segment of a segmented row is set in.
--- @param segment table { bold?, small? }
--- @param style table
--- @return string font, number size
local function segment_font(segment, style)
	return segment.bold and style.fonts.bold or style.fonts.main,
		segment.small and style.sizes.hint or style.sizes.main
end

--- Measures a segmented row: a prefix, then pieces that each have their own
--- colour, weight and size, laid out one after the other on a single line,
--- and an optional label right-aligned on the same line (the AI tooltip's
--- shortcut column).
--- @param row table { prefix?, segments, label? }
--- @param style table
--- @param pango_layout userdata
--- @return table { text_w, text_h, label_w, height, prefix_w, segments }
local function measure_segmented_row(row, style, pango_layout)
	local prefix_w, height = 0, 0
	if row.prefix and row.prefix ~= "" then
		prefix_w, height = measure(pango_layout, row.prefix, style.fonts.main, style.sizes.main)
	end
	local width = prefix_w
	local sizes = {}
	for index, segment in ipairs(row.segments) do
		local font, size = segment_font(segment, style)
		local w, h = measure(pango_layout, segment.text or "", font, size)
		sizes[index] = { w = w, h = h }
		width = width + w
		height = math.max(height, h)
	end
	local label_w, label_h = 0, 0
	if row.label and row.label ~= "" then
		label_w, label_h = measure(pango_layout, row.label, style.fonts.main, style.sizes.hint)
	end
	return {
		text_w = width, text_h = height, label_w = label_w, label_h = label_h,
		height = math.max(height, label_h), prefix_w = prefix_w, segments = sizes,
	}
end

--- Sets the prediction rows' width and each one's line limit.
---
--- Only the prediction rows of the AI tooltip are segmented, so they alone stop
--- at [layout].llm_max_content_width and give the rest to the shortcut column.
--- @param metrics table Per-row metrics; segmented ones have a `segments` field.
--- @param widest_other number Widest row that is not segmented.
--- @param layout table style.layout.
--- @return number The panel's width between the paddings.
function M.fit_prediction_rows(metrics, widest_other, layout)
	local widest_line, widest_label = 0, 0
	for _, m in ipairs(metrics) do
		if m.segments then
			widest_line = math.max(widest_line, m.text_w)
			widest_label = math.max(widest_label, m.label_w)
		end
	end
	local column = LlmLine.shortcut_column(widest_line, widest_label,
		layout.label_gap, layout.llm_max_content_width)
	local content_w = math.max(column.preds_w, widest_other)
	for _, m in ipairs(metrics) do
		if m.segments then
			m.line_limit = LlmLine.column_placement(content_w, column.zone_w, m.label_w, m.text_w).line_limit
		end
	end
	return content_w
end

--- Computes the panel size for a set of rows.
---
--- @param rows table Array of { text, label } or { prefix, segments }.
--- @param style table From core/ui/ui/tooltip/config.lua.
--- @param pango_layout userdata
--- @return table { w, h }, table Per-row metrics.
function M.measure_rows(rows, style, pango_layout)
	local g = bind()
	if not g then return { w = 0, h = 0 }, {} end

	local metrics = {}
	local widest, total_height = 0, 0

	-- One badge column for the hotstring rows, as wide as their widest glyph, so
	-- the outputs stay aligned; zero wide, with no gap, when none shows a glyph.
	local glyph_w, glyph_h, glyph_widths = 0, 0, {}
	for i, row in ipairs(rows) do
		if type(row.segments) ~= "table" and M.has_glyph(row) then
			local w, h = measure(pango_layout, row.glyph, style.fonts.main, style.sizes.hint)
			glyph_widths[i] = w
			glyph_w, glyph_h = math.max(glyph_w, w), math.max(glyph_h, h)
		end
	end
	local badge = CategoryGlyph.badge_geometry(glyph_w, glyph_h, style.layout)

	for i, row in ipairs(rows) do
		local row_w, row_h
		if type(row.segments) == "table" then
			metrics[i] = measure_segmented_row(row, style, pango_layout)
			row_w = 0
			row_h = metrics[i].height
		else
			local text_w, text_h = measure(pango_layout, row.text or "", style.fonts.main, style.sizes.main)
			local label_w, label_h = 0, 0
			if row.label and row.label ~= "" then
				label_w, label_h = measure(pango_layout, row.label, style.fonts.main, style.sizes.hint)
			end

			-- The label is right-aligned on the same line, so the row is as wide as
			-- the badge column, the text and the label plus the gaps between them —
			-- not as wide as the wider of them.
			row_w = badge.zone + text_w + (label_w > 0 and (style.layout.label_gap + label_w) or 0)
			row_h = math.max(text_h, label_h, glyph_widths[i] and badge.h or 0)

			metrics[i] = { text_w = text_w, text_h = text_h, label_w = label_w, height = row_h,
				text_x = style.layout.pad_x + badge.zone, badge = glyph_widths[i] and badge or nil,
				glyph_w = glyph_widths[i] }
		end
		widest = math.max(widest, row_w)
		total_height = total_height + row_h
		if i < #rows then total_height = total_height + style.layout.line_spacing end
	end

	return {
		w = M.fit_prediction_rows(metrics, widest, style.layout) + style.layout.pad_x * 2,
		h = total_height + style.layout.pad_y * 2,
	}, metrics
end




-- ==============================================
-- ==============================================
-- ======= 3/ Drawing ===========================
-- ==============================================
-- ==============================================

--- Traces a rounded rectangle onto a cairo context.
--- @param cr userdata Cairo context.
--- @param w number
--- @param h number
--- @param radius number
local function rounded_rect(cr, w, h, radius)
	local pi = math.pi
	cr:new_sub_path()
	cr:arc(w - radius, radius,     radius, -pi / 2, 0)
	cr:arc(w - radius, h - radius, radius, 0,       pi / 2)
	cr:arc(radius,     h - radius, radius, pi / 2,  pi)
	cr:arc(radius,     radius,     radius, pi,      3 * pi / 2)
	cr:close_path()
end

--- Paints a segmented row: the prefix when it has a colour (without one it is
--- spacing only), then each piece in its own colour, weight and size. The
--- pieces sit on the row's bottom edge, so a smaller one lines up with the
--- text beside it instead of hanging from the top.
--- @param cr userdata Cairo context.
--- @param pango_layout userdata
--- @param row table { prefix?, prefix_color?, segments, label?, label_color? }
--- @param m table The row's metrics from measure_segmented_row.
--- @param style table
--- @param y number Top of the row.
--- @param panel_w number Width of the panel, for the right-aligned label.
local function paint_segmented_row(cr, pango_layout, row, m, style, y, panel_w)
	local g = bind()
	local x = style.layout.pad_x
	local line_end = x + m.line_limit

	-- A piece that passes max_w ends in an ellipsis; the layout is reused, so its
	-- width comes back off before the next piece is measured or drawn.
	local function draw(text, font, size, color, height, max_w)
		local description = g.Pango.FontDescription.from_string(font)
		description:set_size(size * PANGO_SCALE)
		pango_layout:set_font_description(description)
		pango_layout:set_text(text, -1)
		if max_w then
			pango_layout:set_width(math.floor(max_w * PANGO_SCALE))
			pango_layout:set_ellipsize("END")
		end
		cr:set_source_rgba(color.red, color.green, color.blue, 1)
		cr:move_to(x, y + (m.height - height))
		g.PangoCairo.show_layout(cr, pango_layout)
		if max_w then
			pango_layout:set_ellipsize("NONE")
			pango_layout:set_width(-1)
		end
	end

	if row.prefix_color and m.prefix_w > 0 then
		draw(row.prefix, style.fonts.main, style.sizes.main, row.prefix_color, m.height)
	end
	x = x + m.prefix_w

	for index, segment in ipairs(row.segments) do
		local room = line_end - x
		if room <= 0 then break end
		local font, size = segment_font(segment, style)
		local width = m.segments[index].w
		draw(segment.text or "", font, size, segment.color, m.segments[index].h,
			width > room and room or nil)
		x = x + width
	end

	if m.label_w > 0 then
		-- Right-aligned against the panel's inner edge, like the trigger column
		-- of the hotstring rows, on the row's bottom edge at the hint size.
		x = panel_w - style.layout.pad_x - m.label_w
		draw(row.label, style.fonts.main, style.sizes.hint, row.label_color, m.label_h)
	end
end

--- Paints the panel and its rows.
--- @param cr userdata Cairo context.
--- @param rows table
--- @param metrics table
--- @param style table
--- @param size table { w, h }
--- @param background table { red, green, blue, alpha }
local function paint(cr, rows, metrics, style, size, background)
	local g = bind()

	-- Transparent first, so the corners outside the rounded path are not black
	-- squares on a compositor that honours alpha.
	cr:set_operator("SOURCE")
	cr:set_source_rgba(0, 0, 0, 0)
	cr:paint()
	cr:set_operator("OVER")

	rounded_rect(cr, size.w, size.h, style.layout.corner_radius)
	cr:set_source_rgba(background.red, background.green, background.blue,
		background.alpha * style.colors.canvas_alpha)
	cr:fill_preserve()

	local border = style.colors.border_white
	cr:set_source_rgba(border, border, border, style.colors.border_alpha)
	cr:set_line_width(1)
	cr:stroke()

	local pango_layout = g.PangoCairo.create_layout(cr)
	local y = style.layout.pad_y

	for i, row in ipairs(rows) do
		local m = metrics[i]
		if type(row.segments) == "table" then
			paint_segmented_row(cr, pango_layout, row, m, style, y, size.w)
			y = y + m.height + style.layout.line_spacing
			goto continue
		end
		-- A dimmed row is one the engine will not fire — a candidate whose
		-- category is off, or one a higher-priority mapping beats. Showing it
		-- greyed rather than hiding it is what tells the user WHY nothing
		-- happened.
		local alpha = row.dimmed and 0.45 or 1.0

		-- The row's own accent, as a bar down its left edge. One accent for the
		-- WHOLE panel is what this used to draw, taken from the first candidate —
		-- so when several categories were pending at once, which is the common
		-- case, every row after the first was labelled by a colour belonging to
		-- another category. A bar per row is the smallest thing that cannot lie.
		if row.accent then
			cr:set_source_rgba(row.accent.red, row.accent.green, row.accent.blue, alpha)
			cr:rectangle(ACCENT_BAR_INSET, y, ACCENT_BAR_WIDTH, m.height)
			cr:fill()
		end

		-- The category glyph chip first, at the far left: a square fill in the
		-- chip grey, dimmed with the row like its label, and the glyph centred on
		-- it in the panel's own colour (knocked out), as on Windows and macOS.
		local text_y = y + math.floor((m.height - m.text_h) / 2)
		if m.badge then
			local badge = m.badge
			local badge_y = y + math.floor((m.height - badge.h) / 2)
			local white = style.colors.glyph_badge_white
			cr:set_source_rgba(white, white, white, alpha)
			cr:rectangle(style.layout.pad_x, badge_y, badge.w, badge.h)
			cr:fill()
			local glyph_description = g.Pango.FontDescription.from_string(style.fonts.main)
			glyph_description:set_size(style.sizes.hint * PANGO_SCALE)
			pango_layout:set_font_description(glyph_description)
			pango_layout:set_text(row.glyph, -1)
			cr:set_source_rgba(background.red, background.green, background.blue, 1)
			cr:move_to(style.layout.pad_x + math.floor((badge.w - m.glyph_w) / 2),
				badge_y + style.layout.glyph_badge_pad_y)
			-- Filled and outlined by a fraction of a pixel: DejaVu Sans draws ✎
			-- with strokes thinner than a pixel at the hint size, so no pixel of it
			-- reached the knocked-out colour and it read at 4.8:1 on its chip
			-- (tests/hardware/run_preview_bubble_pixels.lua asks 7:1).
			g.PangoCairo.layout_path(cr, pango_layout)
			cr:fill_preserve()
			cr:set_line_width(style.layout.glyph_outline)
			cr:stroke()
		end

		local description = g.Pango.FontDescription.from_string(style.fonts.main)
		description:set_size(style.sizes.main * PANGO_SCALE)
		pango_layout:set_font_description(description)
		pango_layout:set_text(row.text or "", -1)

		cr:set_source_rgba(1, 1, 1, alpha)
		cr:move_to(m.text_x, text_y)
		g.PangoCairo.show_layout(cr, pango_layout)

		if row.struck then
			-- Struck through, not omitted: a replacement the engine will refuse is
			-- more useful shown crossed out than absent, because absent looks like
			-- the driver failing to notice it.
			cr:set_line_width(1)
			cr:move_to(m.text_x, text_y + m.text_h / 2)
			cr:line_to(m.text_x + m.text_w, text_y + m.text_h / 2)
			cr:stroke()
		end

		if row.label and row.label ~= "" then
			local label_description = g.Pango.FontDescription.from_string(style.fonts.main)
			label_description:set_size(style.sizes.hint * PANGO_SCALE)
			pango_layout:set_font_description(label_description)
			pango_layout:set_text(row.label, -1)
			cr:set_source_rgba(1, 1, 1, alpha * 0.6)
			-- Right-aligned against the panel's inner edge, which is what makes a
			-- column of triggers readable down the right-hand side.
			cr:move_to(size.w - style.layout.pad_x - m.label_w, text_y)
			g.PangoCairo.show_layout(cr, pango_layout)
		end

		y = y + m.height + style.layout.line_spacing
		::continue::
	end
end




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




-- ==============================================
-- ==============================================
-- ======= 4/ The window ========================
-- ==============================================
-- ==============================================

--- Creates the popup window, once.
--- @return userdata|nil
local function ensure_window()
	local g = bind()
	if not g then return nil end
	if _window then return _window end

	local window = g.Gtk.Window({ type = GTK_WINDOW_POPUP })
	window:set_app_paintable(true)
	window:set_decorated(false)
	window:set_skip_taskbar_hint(true)
	window:set_skip_pager_hint(true)
	window:set_keep_above(true)
	-- A preview that took focus would swallow the next keystroke — the one the
	-- user is in the middle of typing, which is what produced the preview.
	window:set_accept_focus(false)
	window:set_focus_on_map(false)

	local screen = window:get_screen()
	local visual = screen:get_rgba_visual()
	if visual then window:set_visual(visual) end

	window.on_draw = function(_, cr)
		if _surface_rows and _style then
			paint(cr, _surface_rows.rows, _surface_rows.metrics, _style, _size, _surface_rows.background)
		end
		return true
	end

	_window = window
	return _window
end

--- Makes the window transparent to the pointer.
---
--- An empty input region rather than a hit-test callback: the region is set once
--- and costs nothing per event, and a callback would be asked on every motion
--- event that crosses the tooltip.
--- @param window userdata
local function make_click_through(window)
	local g = bind()
	local ok = pcall(function()
		local region = g.cairo.Region.create()
		window:get_window():input_shape_combine_region(region, 0, 0)
	end)
	if not ok then
		Logger.debug(LOG, "Click-through could not be set — the preview will absorb clicks.")
	end
end




-- ==============================================
-- ==============================================
-- ======= 5/ Public API ========================
-- ==============================================
-- ==============================================

--- Shows the preview.
---
--- @param rows table Array of { text, label?, dimmed?, struck? }.
--- @param opts table
---   style table         From core/ui/ui/tooltip/config.lua.
---   accent table|nil    { red, green, blue } category accent, or nil.
---   anchor table|nil    { type, x, y, h } from the anchoring cascade.
---   screen table        { x, y, w, h } the frame to clamp within.
--- @return boolean True when something was drawn.
--- The style, size, row metrics and background a preview is drawn with, for
--- the window and for an off-screen paint alike.
--- @param g table The bound namespaces.
--- @param rows table
--- @param opts table { style, accent? }
--- @return table desktop, table style, table size, table metrics, table background
local function prepare(g, rows, opts)
	local desktop = SystemA11y.settings()
	local style = M.scaled_style(opts.style, desktop.text_scale)
	local pango_layout = g.PangoCairo.create_layout(
		g.cairo.Context.create(g.cairo.ImageSurface.create("ARGB32", 1, 1)))

	local size, metrics = M.measure_rows(rows, style, pango_layout)

	local background = Tint.mix(opts.accent, {
		lightness  = style.tint.lightness,
		saturation = style.tint.saturation,
		alpha      = style.colors.bg_alpha,
		neutral    = {
			red = style.colors.bg.red, green = style.colors.bg.green,
			blue = style.colors.bg.blue, alpha = style.colors.bg_alpha,
		},
	})

	return desktop, style, size, metrics, M.contrast_background(background, desktop.high_contrast)
end

--- Paints a preview into an off-screen image exactly as its window draws it,
--- so a test can read the drawn pixels (tests/hardware/run_preview_bubble_pixels.lua).
--- @param rows table As for M.show.
--- @param opts table { style, accent? }
--- @return table|nil { image, size, metrics, style, background }, nil without lgi and GTK.
function M.paint_offscreen(rows, opts)
	local g = bind()
	if not g then return nil end
	if type(rows) ~= "table" or #rows == 0 then error("paint_offscreen needs rows", 2) end
	local _, style, size, metrics, background = prepare(g, rows, opts)
	local image = g.cairo.ImageSurface.create("ARGB32",
		math.floor(size.w + 0.5), math.floor(size.h + 0.5))
	paint(g.cairo.Context.create(image), rows, metrics, style, size, background)
	image:flush()
	return { image = image, size = size, metrics = metrics, style = style, background = background }
end

--- Moves the window to its place for an anchor, in the drawn size and frame.
--- @param window userdata
--- @param anchor table|nil
--- @return boolean placed
local function place(window, anchor)
	local position = Layout.compute_position(anchor, _size, _screen, {
		caret_offset_x  = _style.positioning.caret_offset_x,
		caret_offset_y  = _style.positioning.caret_offset_y,
		window_offset_y = _style.positioning.window_offset_y,
		screen_margin   = _style.layout.screen_margin,
	})
	local x, y = math.floor(position.x + 0.5), math.floor(position.y + 0.5)
	if window:move(x, y) == false then return false end
	_position = { x = x, y = y }
	return true
end

local function show_owned(rows, opts)
	local g = bind()
	if not g or type(rows) ~= "table" or #rows == 0 then return false end

	local window = ensure_window()
	if not window then return false end

	local desktop, style, size, metrics, background = prepare(g, rows, opts)
	_style = style
	_size = size
	_screen = opts.screen

	_surface_rows = { rows = rows, metrics = metrics, background = background }

	if window:resize(math.floor(size.w + 0.5), math.floor(size.h + 0.5)) == false then return false end
	if not place(window, opts.anchor) then return false end
	M.describe_window(window, g.Atk, rows, desktop.screen_reader)
	if window:show_all() == false then return false end
	make_click_through(window)
	if window:queue_draw() == false then return false end
	return true
end

function M.show(rows, opts)
	if _destroying or _hiding or _showing then return false end
	_showing = true
	local called, result = pcall(show_owned, rows, opts)
	_showing = false
	if not called then error(result, 0) end
	return result
end

--- Moves the visible preview to another anchor, without redrawing it. The
--- screen frame is the one it was drawn in: asking for it again would run a
--- command on every caret move.
--- @param anchor table { type, x, y, h }
--- @return boolean placed False when nothing is on screen or the move failed.
function M.move(anchor)
	if _destroying or _hiding or _showing or not _surface_rows or not M.is_visible() then return false end
	local before = _position
	local called, placed = pcall(place, _window, anchor)
	if not called or placed ~= true then
		_position = before
		Logger.error(LOG, "The preview could not follow the caret: %s", tostring(placed))
		return false
	end
	return true
end

--- Where the window was last placed.
--- @return table|nil { x, y }
function M.position()
	return _position and { x = _position.x, y = _position.y } or nil
end

--- Hides the preview.
function M.hide()
	if _destroying or _hiding or _showing then return false end
	if not _window then return true end
	local window = _window
	_hiding = true
	local ok, hidden = pcall(function()
		window:hide()
		return window:get_visible() == false
	end)
	_hiding = false
	if not ok or hidden ~= true or not rawequal(_window, window) then
		Logger.error(LOG, "Preview hide was not acknowledged.")
		return false
	end
	return true
end

--- @return boolean True when a preview is on screen.
function M.is_visible()
	if not _window then return false end
	local ok, visible = pcall(function() return _window:get_visible() end)
	return ok and visible == true
end

--- Destroys the window.
function M.destroy()
	if _destroying or _hiding or _showing then return false end
	if not _window then return true end
	local window = _window
	_destroying = true
	local called, result = pcall(function() return window:destroy() end)
	_destroying = false
	if not called or result == false or not rawequal(_window, window) then return false end
	_window = nil
	_surface_rows = nil
	return true
end

--- Test seam: paints rows onto a recording cairo context, so a test reads the
--- drawn order and geometry without a display.
M._paint_for_test = paint

return M
