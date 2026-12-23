--- menu/ui/builder/shortcut_hint.lua

--- ==============================================================================
--- MODULE: Tray Shortcut Hints
--- DESCRIPTION:
--- Shows, beside « Suspendre », « Recharger » and « Quitter », the chord that
--- runs the same action (maintainer, 2026-11-24), in the grey of a secondary
--- label and against the menu's right edge, as Windows shows it after a tab
--- and Linux in the label text.
---
--- FEATURES & RATIONALE:
--- 1. The chord is the one the Shortcuts submenu names (menu.ui.script_chord_labels)
---    for the slot the shared rule picks (keyboard.engine.layers.script_chords,
---    hint_slot): the first slot whose live chord runs the action.
--- 2. A styled title, not a native key equivalent: an NSMenu key equivalent
---    is one key with Command, Option, Control or Shift and cannot name the
---    right Option key alone, nor a chord typed as a sequence.
--- 3. Applied to the finished root, after its compositions: the declared root
---    compositions admit string titles only, while hs.menubar draws a styled
---    one. A row is found by its declared caption (menu.engine.tray_shortcut_hints),
---    so the top-level row builders stay as they are. The checkmark and the
---    disabled state stay row fields; a disabled row greys its styled text
---    itself, which AppKit does not do for it.
--- 4. The Key That Works Now: the chord is named with the key it is pressed
---    with as the system receives it (script_control.chord_holder): the right
---    Option key, which the advised Karabiner remap sends from the physical
---    right Command key (the maintainer, 2026-12-19).
--- 5. Right-Aligned Like A Key Equivalent: the hint follows a tab to one
---    right-aligned tab stop shared by every hinted row, so the hints end
---    together at the menu's right edge as Windows' accelerator column does
---    (maintainer, 2026-12-21: four spaces left them just after each label).
---    The stop is the header pill's image width, which is the title column
---    (canvas_badge, « The Image Is The Widest Row »), and never less than the
---    widest hinted row drawn with HINT_MIN_GAP: the preview the pill measures
---    is drawn at that narrowest stop, so a wider stop cannot widen the next
---    build's image. The widths are measured in the face the rows are drawn
---    in (the reading font, else the menu font), since a stop measured in
---    another face misses the edge.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local CanvasBadge = require("menu.ui.builder.canvas_badge")
local ChordLabels = require("menu.ui.script_chord_labels")
local StyledTitle = require("core.ui.adapters.styled_title")
local Timings = require("core.timing.engine.timings")
local TrayHints = require("menu.engine.tray_shortcut_hints")
local i18n = require("core.i18n.engine.i18n")

local LOG = "menu.shortcut_hint"

-- AppKit's semantic colours, which follow the light and dark appearance.
local HINT_COLOR = { list = "System", name = "secondaryLabelColor" }
local DISABLED_COLOR = { list = "System", name = "disabledControlTextColor" }

-- What separates a row's label from its hint: a tab to the right tab stop.
local HINT_SEPARATOR = "\t"

-- The narrowest space, in points, a hinted row leaves between its label and
-- its hint ([ui] menu_shortcut_hint_min_gap_points).
local HINT_MIN_GAP = Timings.count("ui", "menu_shortcut_hint_min_gap_points")

--- The key the chords are pressed with now, nil when the owner cannot say.
--- @param script_control table|nil The script control owner (ctx.script_control).
--- @return string|nil holder "right_option".
local function holder_of(script_control)
	if type(script_control) ~= "table" or type(script_control.script_chord_holder) ~= "function" then
		Logger.error(LOG, "The script control owner cannot name the chord key — the tray shows no shortcut.")
		return nil
	end
	return script_control.script_chord_holder()
end

--- The chord shown beside a tray row, nil when no chord runs its action.
--- @param script_control table|nil The script control owner (ctx.script_control).
--- @param action string The row's action id.
--- @param holder string The key the chords are pressed with now (holder_of).
--- @return string|nil hint
function M.text(script_control, action, holder)
	if type(script_control) ~= "table" or type(script_control.script_chord_hint_slot) ~= "function" then
		Logger.error(LOG, "The script control owner is absent — the '%s' row shows no shortcut.", tostring(action))
		return nil
	end
	local slot = script_control.script_chord_hint_slot(action)
	if slot == nil then return nil end
	return ChordLabels.label(slot, holder)
end

--- The narrowest space, in points, between a hinted row's label and hint.
--- @return number gap
function M.min_gap() return HINT_MIN_GAP end

--- A row title followed by its hint in the secondary label colour, the hint
--- ending on a right-aligned tab stop.
--- @param label string The row's title.
--- @param hint string The chord's name.
--- @param disabled boolean Whether the row is greyed.
--- @param font table { name, size } the row is drawn in.
--- @param stop number Where the hint ends, in points from the title's start.
--- @return any title An hs.styledtext (core.ui.adapters.styled_title).
function M.title(label, hint, disabled, font, stop)
	assert(type(font) == "table", "shortcut hint: a title needs its font")
	assert(type(stop) == "number" and stop > 0, "shortcut hint: a title needs its tab stop")
	-- A paragraph takes its tab stops from its first character; both spans
	-- carry them so neither half can be drawn with the default stops.
	-- "right" is hs.styledtext's name of a right-aligned NSTextTab: the hint
	-- ends on the stop.
	local paragraph = { tabStops = { { location = stop, tabStopType = "right" } } }
	local body = { font = font, paragraphStyle = paragraph }
	if disabled then body.color = DISABLED_COLOR end
	return StyledTitle.compose({
		{ text = label, attributes = body },
		{ text = HINT_SEPARATOR .. hint, attributes = { font = font, paragraphStyle = paragraph,
			color = disabled and DISABLED_COLOR or HINT_COLOR } },
	})
end

--- The width of the widest hinted row drawn at its narrowest, nil when a text
--- cannot be measured (logged).
--- @param hinted table Array of { row, hint }.
--- @param font table { name, size } the rows are drawn in.
--- @return number|nil width
local function narrowest_stop(hinted, font)
	local widest = 0
	for _, entry in ipairs(hinted) do
		local label_w, label_err = StyledTitle.width(entry.row.title, font)
		local hint_w, hint_err = StyledTitle.width(entry.hint, font)
		if label_w == nil or hint_w == nil then
			Logger.error(LOG, "The '%s' row cannot be measured (%s) — the tray shows no shortcut.",
				tostring(entry.row.title), tostring(label_err or hint_err))
			return nil
		end
		widest = math.max(widest, label_w + HINT_MIN_GAP + hint_w)
	end
	return widest
end

--- Styles the titles of the finished root rows of Suspend, Reload and Quit
--- whose action a chord runs, their hints ending together on one tab stop.
--- @param rows table The finished root, in place.
--- @param script_control table|nil The script control owner (ctx.script_control).
--- @param layout table|nil { font, column }: the reading font the rows take (nil
---   for the menu font) and the title column's width (the pill's image), nil
---   to end the hints at the widest hinted row.
--- @return number count The rows styled.
function M.decorate(rows, script_control, layout)
	layout = layout or {}
	local holder = holder_of(script_control)
	if holder == nil then return 0 end
	local font = layout.font or CanvasBadge.menu_font()
	local captions = TrayHints.captions(require("menu.engine.manifest_menu").get_array("top_level"), "hs", i18n.get)
	-- First the hints, then the one stop they share, then the titles.
	local hinted = {}
	TrayHints.decorate(rows, captions, function(action) return M.text(script_control, action, holder) end,
		function(row, hint)
			hinted[#hinted + 1] = { row = row, hint = hint }
			return row.title
		end)
	if #hinted == 0 then return 0 end
	local stop = narrowest_stop(hinted, font)
	if stop == nil then return 0 end
	if type(layout.column) == "number" and layout.column > stop then stop = layout.column end
	for _, entry in ipairs(hinted) do
		entry.row.title = M.title(entry.row.title, entry.hint, entry.row.disabled == true, font, stop)
	end
	return #hinted
end

--- The titles M.decorate will give the finished root rows, without changing
--- them: the header pill measures the rows before the hints are drawn (the
--- root compositions admit string titles only), and a hint row is often the
--- widest one.
--- Drawn at the narrowest stop, so the pill measures the hinted rows at their
--- least width and the stop it then hands to M.decorate is stable.
--- @param rows table The finished root, left unchanged.
--- @param script_control table|nil The script control owner (ctx.script_control).
--- @param font table|nil The reading font the rows take, nil for the menu font.
--- @return table titles Row -> its hinted title, for the hinted rows only.
function M.preview(rows, script_control, font)
	local probes, origins = {}, {}
	for _, row in ipairs(rows) do
		if type(row) == "table" then
			probes[#probes + 1] = { title = row.title, disabled = row.disabled }
			origins[#probes] = row
		end
	end
	M.decorate(probes, script_control, { font = font })
	local titles = {}
	for index, probe in ipairs(probes) do
		local row = origins[index]
		if not rawequal(probe.title, row.title) then titles[row] = probe.title end
	end
	return titles
end

return M
