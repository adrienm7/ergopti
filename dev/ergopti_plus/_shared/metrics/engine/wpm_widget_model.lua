--- _shared/metrics/engine/wpm_widget_model.lua

--- ==============================================================================
--- MODULE: WPM Readouts — What To Draw (Shared)
--- DESCRIPTION:
--- Everything the typing-speed readouts decide, for every Lua driver: the
--- pill's colours and text, the graph's curve, the menu bar label, when the
--- widget shows, and where it sits by default. A driver keeps only its drawing
--- surface.
---
--- FEATURES & RATIONALE:
--- 1. One canon, read and checked here. _shared/metrics/data/wpm_widget/constants.toml
---    is validated key by key when it is loaded; a missing key refuses the
---    whole canon rather than drawing with a guess.
--- 2. Pure. Every function takes the time and the stats it needs, so the whole
---    behaviour — colour holds, idle hiding, the curve — is testable without a
---    screen, on both drivers, against the same file.
--- 3. Windows owns pointer hiding and held-source precedence. Rendering also
---    shares one canon: the drivers used to differ on the
---    strip's darkening (one of them kept 60 % of each channel where the others
---    kept 40 %), on the graph's corners and history, and on whether the unit
---    was translated. Each of those is now one line here.
--- ==============================================================================

local M = {}




-- =========================================
-- =========================================
-- ======= 1/ The canon ====================
-- =========================================
-- =========================================

-- Every key a driver reads, and the type it must have. A key is listed here
-- only if some surface draws with it.
local REQUIRED = {
	compact = {
		width = "number", height = "number", height_number = "number", height_gap = "number",
		height_unit = "number", number_font_size = "number", unit_font_size = "number",
		unit_strip_darken_factor = "number", corner_radius = "number",
		number_text_alpha = "number", unit_text_alpha = "number", edge_margin = "number",
	},
	graph = {
		width = "number", height = "number", corner_radius = "number", padding = "number",
		history_samples = "number", scale_max = "number", background = "string",
		background_alpha = "number", border = "string", border_alpha = "number",
		border_width = "number", line_width = "number", line_alpha = "number",
		fill_alpha = "number", text_color = "string", text_size = "number",
	},
	menubar = {
		font_size = "number", background_alpha = "number", text_color = "string",
		neutral_background = "string", icon_font_ratio = "number", icon_inset_ratio = "number",
		icon_radius_ratio = "number", icon_min_width_scale = "number",
		icon_digit_gap_ratio = "number",
	},
	colors = {
		bg_manual = "string", bg_ai = "string", bg_idle = "string", text_active = "string",
		text_idle = "string", fallback_accent = "string",
	},
	transparency = { alpha_active = "number", alpha_idle = "number" },
	edit = {
		min_scale = "number", max_scale = "number", bar_height = "number", bar_min_width = "number",
		bar_font_size = "number", bar_background_alpha = "number", button_radius = "number",
		outline_width = "number", grip_size = "number",
		simulation_center_wpm = "number", simulation_swing_wpm = "number", simulation_period_s = "number",
	},
	dock = { gap_margin = "number", max_gap_fraction = "number", min_width = "number" },
	neutral_sources = { none = "boolean", manual = "boolean" },
}

-- Strings that are names, not colours: the Storage keys of the saved position.
local REQUIRED_NAMES = {
	position = { storage_x = true, storage_y = true, storage_scale = true, storage_pair = true },
}

-- Non-empty lists of names: the typing burst rule's KeyboardEvent.code names and
-- registry groups. hs_level_codes is macOS's own extra list, which
-- wpm/typing_keys.lua reads as "<field>_level_codes".
local REQUIRED_LISTS = {
	typing_burst = { ending_groups = true, modifier_codes = true, neutral_codes = true, level_codes = true,
		hs_level_codes = true },
}

--- Checks a decoded canon.
--- @param canon table|nil
--- @return table|nil canon, string|nil error
function M.validate(canon)
	if type(canon) ~= "table" then return nil, "the canon is not a table" end
	for section, keys in pairs(REQUIRED) do
		if type(canon[section]) ~= "table" then return nil, "missing [" .. section .. "]" end
		for key, kind in pairs(keys) do
			local value = canon[section][key]
			if type(value) ~= kind then
				return nil, string.format("[%s].%s must be a %s", section, key, kind)
			end
			-- Every string the canon holds is a colour.
			if kind == "string" and not value:match("^#%x%x%x%x%x%x$") then
				return nil, string.format("[%s].%s is not a #RRGGBB colour", section, key)
			end
		end
	end
	-- A size the user could never reach, or one that inverts the bounds, is no
	-- range to clamp a saved size into.
	local edit = canon.edit
	if edit.min_scale <= 0 or edit.max_scale < edit.min_scale then
		return nil, "[edit].min_scale must be positive and no greater than [edit].max_scale"
	end
	if edit.simulation_period_s <= 0 or edit.simulation_swing_wpm > edit.simulation_center_wpm then
		return nil, "[edit] simulation needs a positive period and a swing no wider than its centre"
	end
	local dock = canon.dock
	if dock.gap_margin < 0 or dock.min_width <= 0 or dock.max_gap_fraction <= 0 or dock.max_gap_fraction > 1 then
		return nil, "[dock] needs a non-negative margin, a positive minimum width and a gap fraction in (0, 1]"
	end
	for section, keys in pairs(REQUIRED_NAMES) do
		if type(canon[section]) ~= "table" then return nil, "missing [" .. section .. "]" end
		for key in pairs(keys) do
			local value = canon[section][key]
			if type(value) ~= "string" or value == "" then
				return nil, string.format("[%s].%s must be a non-empty string", section, key)
			end
		end
	end
	for section, keys in pairs(REQUIRED_LISTS) do
		if type(canon[section]) ~= "table" then return nil, "missing [" .. section .. "]" end
		for key in pairs(keys) do
			local list = canon[section][key]
			if type(list) ~= "table" or #list == 0 then
				return nil, string.format("[%s].%s must be a non-empty list", section, key)
			end
			for _, value in ipairs(list) do
				if type(value) ~= "string" or value == "" then
					return nil, string.format("[%s].%s holds a value that is not a name", section, key)
				end
			end
		end
	end
	return canon
end

--- Reads and checks the canon. The driver owns the file system: it hands the
--- path and its reader, so this module makes no OS call.
--- @param path string The constants.toml path, resolved by the driver.
--- @param decode function TOML text → table.
--- @param read function path → text, or nil when it cannot be read.
--- @return table|nil canon, string|nil error
function M.load(path, decode, read)
	assert(type(read) == "function", "wpm_widget_model.load needs the driver's file reader")
	if type(path) ~= "string" or path == "" then return nil, "no canon path" end
	local text = read(path)
	if type(text) ~= "string" then return nil, "cannot open " .. path end
	local ok, decoded = pcall(decode, text)
	if not ok then return nil, "cannot parse " .. path .. ": " .. tostring(decoded) end
	return M.validate(decoded)
end




-- =========================================
-- =========================================
-- ======= 2/ Colours ======================
-- =========================================
-- =========================================

--- "#RRGGBB" → { red, green, blue } in 0..1, or nil.
--- @param hex string|nil
--- @return table|nil
function M.rgb(hex)
	if type(hex) ~= "string" then return nil end
	local r, g, b = hex:match("^#?(%x%x)(%x%x)(%x%x)$")
	if not r then return nil end
	return { red = tonumber(r, 16) / 255, green = tonumber(g, 16) / 255, blue = tonumber(b, 16) / 255 }
end

--- Each channel × factor, rounded half up — the rounding the AHK driver uses.
--- @param hex string
--- @param factor number
--- @return string|nil "#rrggbb"
function M.darken_hex(hex, factor)
	local h = type(hex) == "string" and hex:gsub("^#", "") or ""
	if not h:match("^%x%x%x%x%x%x$") then return nil end
	local channels = {}
	for index = 1, 5, 2 do
		channels[#channels + 1] = math.floor(tonumber(h:sub(index, index + 1), 16) * factor + 0.5)
	end
	return string.format("#%02x%02x%02x", channels[1], channels[2], channels[3])
end

--- Resolves held sources in Windows order: AI, hotstring, autocorrection.
--- Neutral producers never displace an earlier coloured hold.
--- @param stats table|nil { source_holds = { { source, variant, time } } }
--- @param hold_s number
--- @param now_s number
--- @param canon table Validated shared constants.
--- @return string The source, or "none".
function M.active_source(stats, hold_s, now_s, canon)
	local selected, priority, selected_at = "none", 0, -math.huge
	for _, hold in ipairs(type(stats) == "table" and stats.source_holds or {}) do
		local source = hold.source == "llm" and "llm" or hold.variant
		local age = now_s - hold.time
		if age >= 0 and age < hold_s and not canon.neutral_sources[source] then
			local rank = source == "llm" and 3 or (source == "autocorrection" and 1 or 2)
			if rank > priority or (rank == priority and (hold.time > selected_at
				or (hold.time == selected_at and source < selected))) then
				selected, priority, selected_at = source, rank, hold.time
			end
		end
	end
	return selected
end

--- Reads the dictionary's [ledger] (_shared/dictionary/data/constants.toml):
--- the category and the sections its outputs are recorded under.
--- @param path string Path of the dictionary constants.
--- @param decode function TOML text → table.
--- @param read function path → text, or nil when it cannot be read.
--- @return table|nil ledger { category, correction_section, completion_section }
--- @return string|nil err
function M.load_ledger(path, decode, read)
	assert(type(read) == "function", "wpm_widget_model.load_ledger needs the driver's file reader")
	if type(path) ~= "string" or path == "" then return nil, "no dictionary constants path" end
	local text = read(path)
	if type(text) ~= "string" then return nil, "cannot open " .. path end
	local ok, parsed = pcall(decode, text)
	local ledger = ok and type(parsed) == "table" and parsed.ledger or nil
	if type(ledger) ~= "table" then return nil, "no [ledger] in " .. path end
	for _, key in ipairs({ "category", "correction_section", "completion_section" }) do
		if type(ledger[key]) ~= "string" or ledger[key] == "" then return nil, "[ledger] " .. key .. " missing" end
	end
	return ledger
end

--- The hotstring group whose colour a source takes. The dictionary records
--- its corrections and completions under sections of its own (the source of
--- a readout), which are not groups: they take their category's colour. Read
--- as a group, `dictionary_completion` sent the colour lookup to a catalogue
--- file that does not exist (field report 2026-12-19).
--- @param source string The readout's source.
--- @param ledger table M.load_ledger() result.
--- @return string group
function M.colour_group(source, ledger)
	if source == ledger.correction_section or source == ledger.completion_section then return ledger.category end
	return source
end

--- The colour a source paints with.
--- @param canon table
--- @param source string
--- @param resolve function|nil group name → "#rrggbb"|nil (the hotstring group's colour).
--- @return string "#rrggbb"
function M.source_hex(canon, source, resolve)
	if source == "llm" then return canon.colors.bg_ai end
	if canon.neutral_sources[source] == true or type(source) ~= "string" then
		return canon.colors.bg_manual
	end
	if type(resolve) == "function" then
		local ok, hex = pcall(resolve, source)
		if ok and type(hex) == "string" then
			local normalised = (hex:sub(1, 1) == "#") and hex or ("#" .. hex)
			if normalised:match("^#%x%x%x%x%x%x$") then return normalised:lower() end
		end
	end
	return canon.colors.fallback_accent
end




-- =========================================
-- =========================================
-- ======= 3/ Frames =======================
-- =========================================
-- =========================================

--- The colour the readouts use now.
--- @param canon table
--- @param stats table|nil
--- @param opts table { now_s, hold_s, use_colors, resolve }
--- @return string hex, string source
local function current_colour(canon, stats, opts)
	local source = M.active_source(stats, opts.hold_s, opts.now_s, canon)
	if not opts.use_colors or source == "none" then return canon.colors.bg_manual, source end
	return M.source_hex(canon, source, opts.resolve), source
end

--- The compact pill: the number over a darker strip holding the unit.
--- @param canon table
--- @param stats table|nil
--- @param opts table { now_s, hold_s, use_colors, resolve, unit, width }
---   width: the frame's width at scale 1 when a placement narrows it; nil = the canon's.
--- @return table
function M.compact_frame(canon, stats, opts)
	local c = canon.compact
	local background, source = current_colour(canon, stats, opts)
	return {
		mode = "compact",
		width = opts.width or c.width,
		height = c.height_number + c.height_gap + c.height_unit,
		radius = c.corner_radius,
		number = tostring(math.floor(tonumber(stats and stats.wpm) or 0)),
		unit = opts.unit,
		background = background,
		strip = M.darken_hex(background, c.unit_strip_darken_factor),
		alpha = canon.transparency.alpha_active / 255,
		text = canon.colors.text_active,
		number_alpha = c.number_text_alpha,
		unit_alpha = c.unit_text_alpha,
		number_font_size = c.number_font_size,
		unit_font_size = c.unit_font_size,
		height_number = c.height_number,
		strip_y = c.height_number + c.height_gap,
		height_unit = c.height_unit,
		source = source,
	}
end

--- Appends one sample to the graph's history, keeping the canon's count.
--- @param canon table
--- @param history table Array of { wpm, source }.
--- @param wpm number
--- @param source string
function M.push_history(canon, history, wpm, source)
	history[#history + 1] = { wpm = math.floor(tonumber(wpm) or 0), source = source }
	while #history > canon.graph.history_samples do table.remove(history, 1) end
end

--- The graph panel: "123 MPM" over the curve of the recent samples.
--- @param canon table
--- @param history table Array of { wpm, source }, oldest first.
--- @param stats table|nil
--- @param opts table { now_s, hold_s, use_colors, resolve, unit, width }
---   width: the panel's width at scale 1 when a placement narrows it; nil = the canon's.
--- @return table
function M.graph_frame(canon, history, stats, opts)
	local g = canon.graph
	local colour, source = current_colour(canon, stats, opts)
	local width = opts.width or g.width
	local inner_w = width - 2 * g.padding
	local inner_h = g.height - 2 * g.text_size
	local bottom = g.height - g.padding
	local step = inner_w / math.max(1, #history - 1)
	local points = {}
	for index, sample in ipairs(history) do
		local ratio = math.min(1, sample.wpm / g.scale_max)
		points[#points + 1] = { x = g.padding + (index - 1) * step, y = bottom - ratio * inner_h }
	end
	return {
		mode = "graph",
		width = width,
		height = g.height,
		radius = g.corner_radius,
		padding = g.padding,
		bottom = bottom,
		background = g.background,
		background_alpha = g.background_alpha,
		border = g.border,
		border_alpha = g.border_alpha,
		border_width = g.border_width,
		line = colour,
		line_width = g.line_width,
		line_alpha = g.line_alpha,
		fill_alpha = g.fill_alpha,
		points = points,
		label = M.readout_label(stats and stats.wpm, opts.unit),
		text = g.text_color,
		text_size = g.text_size,
		source = source,
	}
end

--- "123 MPM", the text of the graph and of the menu bar readout.
--- @param wpm number|nil
--- @param unit string
--- @return string
function M.readout_label(wpm, unit)
	return string.format("%d %s", math.floor(tonumber(wpm) or 0), unit)
end

--- The menu bar / tray readout.
--- @param canon table
--- @param stats table|nil
--- @param opts table { now_s, hold_s, use_colors, resolve, unit }
--- @return table { label, background|nil, background_alpha, text, font_size, source }
function M.menubar_frame(canon, stats, opts)
	local source = M.active_source(stats, opts.hold_s, opts.now_s, canon)
	local coloured = opts.use_colors and source ~= "none"
	return {
		label = M.readout_label(stats and stats.wpm, opts.unit),
		number = tostring(math.floor(tonumber(stats and stats.wpm) or 0)),
		background = coloured and M.source_hex(canon, source, opts.resolve) or nil,
		background_alpha = canon.menubar.background_alpha,
		neutral_background = canon.menubar.neutral_background,
		text = canon.menubar.text_color,
		font_size = canon.menubar.font_size,
		source = source,
	}
end

--- The tray icon's geometry in pixels for an icon of `side` pixels, from the
--- canon's ratios: the number's font size, its side inset and the fill's radius.
--- @param canon table
--- @param side number The icon's side in pixels.
--- @return table { font_px, gap_px, inset_px, radius_px, available_px, min_width_scale }
function M.icon_geometry(canon, side)
	local c = canon.menubar
	local inset = side * c.icon_inset_ratio
	return {
		font_px = side * c.icon_font_ratio,
		gap_px = side * c.icon_font_ratio * c.icon_digit_gap_ratio,
		inset_px = inset,
		radius_px = side * c.icon_radius_ratio,
		available_px = side - 2 * inset,
		min_width_scale = c.icon_min_width_scale,
	}
end

--- Fits the number into the icon's width. A number too wide is first narrowed,
--- down to min_scale, so it keeps its height; only beyond that does the font
--- shrink. Width grows linearly with the font size, so one measure suffices.
--- Windows mirrors this in tray/adapters/notify_icon.ahk NotifyIcon_FitText.
--- @param width number The text's width at font_px.
--- @param font_px number
--- @param available number The width the text may take.
--- @param min_scale number The narrowest horizontal scale allowed (0 < x <= 1).
--- @return number font_px, number scale_x
function M.icon_text_fit(width, font_px, available, min_scale)
	if width <= available then return font_px, 1 end
	local scale = available / width
	if scale >= min_scale then return font_px, scale end
	return font_px * available / (width * min_scale), min_scale
end

--- The whole number of pixels nearest to `height` with the parity of `side`,
--- so a band of that height centres on whole pixels; at least 1 and at most
--- side - 2, which keeps a round digit's overshoot inside the icon.
local function snap_to_parity(height, side)
	local low = math.floor(height)
	if (side - low) % 2 ~= 0 then
		low = (height - (low - 1) <= (low + 1) - height) and low - 1 or low + 1
	end
	local ceiling = side - 2
	if (side - ceiling) % 2 ~= 0 then ceiling = ceiling - 1 end
	return math.max((side % 2 == 0) and 2 or 1, math.min(low, ceiling))
end

--- Lays the digits of the tray number out on their ink, pixel-snapped, so
--- every number sits on the icon's centre whatever its digits. The driver
--- measures each digit's ink width at the geometry's font size (a « 1 » is
--- its plain stem, drawn as a bar) and the height of a flat digit's ink; this
--- scales them so that height is a whole number of pixels centred on the
--- icon, gives each digit and gap a whole number of columns, and centres the
--- row. A row too wide is fitted by icon_text_fit first.
--- Windows mirrors this in tray/adapters/notify_icon.ahk NotifyIcon_DigitLayout.
--- @param widths number[] Each digit's ink width at the font size, in pixels.
--- @param gap_px number The ink gap between two digits at the font size.
--- @param height_px number A flat digit's ink height at the font size.
--- @param side number The icon's side in pixels.
--- @param available number The width the row may take.
--- @param min_scale number The narrowest horizontal scale allowed.
--- @return table { top, height, scale_y, lefts = number[], widths = number[] }
function M.icon_digit_layout(widths, gap_px, height_px, side, available, min_scale)
	assert(#widths > 0 and height_px > 0 and gap_px >= 0, "icon_digit_layout: invalid measures")
	local total = gap_px * (#widths - 1)
	for _, width in ipairs(widths) do
		assert(width > 0, "icon_digit_layout: a digit without ink")
		total = total + width
	end
	local shrink, scale_x = M.icon_text_fit(total, 1, available, min_scale)
	local height = snap_to_parity(height_px * shrink, side)
	local scale_y = height / height_px
	local sx = scale_y * scale_x
	-- Snapping the height up, then rounding every digit and gap to whole
	-- columns, can widen the row past the whole columns it may take: narrow
	-- it until it fits.
	local room = math.floor(available)
	sx = math.min(sx, room / total)
	local out_widths, gap, row
	for _ = 1, 40 do
		out_widths, row = {}, 0
		gap = (#widths > 1) and math.max(1, math.floor(gap_px * sx + 0.5)) or 0
		for i, width in ipairs(widths) do
			out_widths[i] = math.max(1, math.floor(width * sx + 0.5))
			row = row + out_widths[i] + (i > 1 and gap or 0)
		end
		if row <= room then break end
		sx = sx * 0.98
	end
	local lefts, x = {}, math.floor((side - row) / 2)
	for i, width in ipairs(out_widths) do
		lefts[i] = x
		x = x + width + gap
	end
	return { top = (side - height) / 2, height = height, scale_y = scale_y, lefts = lefts, widths = out_widths }
end




-- =========================================
-- =========================================
-- ======= 4/ Showing and placing ==========
-- =========================================
-- =========================================

--- Whether the menu bar readout shows: while typing, while a hotstring
--- preview is up, or while a source still colours it.
--- @param stats table|nil
--- @param source string From active_source().
--- @param tooltip_visible boolean
--- @return boolean
function M.menubar_visible(stats, source, tooltip_visible)
	return (tonumber(stats and stats.wpm) or 0) > 0 or tooltip_visible == true or source ~= "none"
end

--- Whether the floating widget shows: only during a typing burst (TWD-2,
--- decided by the maintainer on 2026-11-16). The last text key must be newer than
--- the last burst end (shortcut, ending key, modifier tapped alone, focus change)
--- and the last pointer use, and within the idle delay. A preview is the only
--- exception.
--- @param ctx table { tooltip_visible, now_s, last_input_s, last_break_s, last_mouse_s, idle_hide_s }
--- @return boolean
function M.widget_visible(ctx)
	if ctx.tooltip_visible == true then return true end
	local input = ctx.last_input_s
	if type(input) ~= "number" or input > ctx.now_s then return false end
	return (ctx.now_s - input) < ctx.idle_hide_s
		and (ctx.last_mouse_s == nil or ctx.last_mouse_s <= input)
		and (ctx.last_break_s == nil or ctx.last_break_s < input)
end

--- The pill's size at scale 1, from the canon.
--- @param canon table
--- @return number width, number height
function M.pill_size(canon)
	local c = canon.compact
	return c.width, c.height_number + c.height_gap + c.height_unit
end

--- A size factor brought inside the canon's [edit] bounds; anything that is not
--- a finite number is no size, and answers nil.
--- @param canon table
--- @param scale any
--- @return number|nil
function M.clamp_scale(canon, scale)
	if type(scale) ~= "number" and type(scale) ~= "string" then return nil end
	scale = tonumber(scale)
	if not scale or scale ~= scale or scale == math.huge or scale == -math.huge then return nil end
	return math.max(canon.edit.min_scale, math.min(canon.edit.max_scale, scale))
end

--- The band a bottom Dock (macOS), taskbar (Windows) or panel (Linux) reserves:
--- the strip between the visible frame's bottom and the full screen's bottom.
--- A Dock on the left or right, or one that hides itself, reserves no strip at
--- the bottom; nor does a strip thinner than the smallest pill the canon
--- allows ([edit].min_scale), which is what an auto-hidden Dock's trigger
--- edge leaves, and a pill that thin could not be read.
--- @param canon table
--- @param full table { x, y, w, h } — the whole screen.
--- @param visible table { x, y, w, h } — the screen minus menu bar and Dock.
--- @return table|nil { top, bottom } in screen coordinates, nil without a bottom band.
function M.dock_band(canon, full, visible)
	if type(full) ~= "table" or type(visible) ~= "table" then return nil end
	local full_bottom = full.y + full.h
	local visible_bottom = visible.y + visible.h
	local _, pill_h = M.pill_size(canon)
	if full_bottom - visible_bottom < pill_h * canon.edit.min_scale then return nil end
	return { top = visible_bottom, bottom = full_bottom }
end

--- A frame's size at scale 1, for the mode drawn.
--- @param canon table
--- @param mode string "compact" or "graph".
--- @return number width, number height
function M.base_size(canon, mode)
	if mode == "graph" then return canon.graph.width, canon.graph.height end
	return M.pill_size(canon)
end

--- The fallback place: the frame at its canon size, [compact].edge_margin
--- inside the visible frame's bottom-right corner. The visible frame excludes
--- the menu bar and a Dock, taskbar or panel the system reserves room for, on
--- whichever side it sits, so this corner never overlaps one. An auto-hidden
--- Dock reserves nothing, but revealing it takes a pointer move, which ends the
--- typing burst and hides the widget first ([typing_burst]).
--- @param canon table
--- @param visible table { x, y, w, h } — the screen minus menu bar and Dock.
--- @param mode string "compact" or "graph".
--- @param reason string Why the Dock gap was not used, for the log.
--- @return table { placement = "corner", reason, x, y, w, h, scale, base_width }
function M.corner_placement(canon, visible, mode, reason)
	local base_w, base_h = M.base_size(canon, mode)
	local scale = M.clamp_scale(canon, 1)
	local margin = canon.compact.edge_margin
	local w, h = base_w * scale, base_h * scale
	return {
		placement = "corner", reason = reason,
		x = visible.x + visible.w - margin - w, y = visible.y + visible.h - margin - h,
		w = w, h = h, scale = scale, base_width = base_w,
	}
end

local function finite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

--- The widget's default place and size beside a bottom Dock (macOS, maintainer
--- 2026-12-20): exactly as tall as the Dock, its top on the Dock's top and its
--- bottom on the Dock's bottom, inside the empty strip between the Dock's right
--- edge and the screen's, never over the Dock. Its width is the mode's natural
--- width at that height, capped at [dock].max_gap_fraction of the gap left once
--- [dock].gap_margin is kept from the Dock and from the screen edge; it sits
--- against the screen edge.
---
--- Every other case falls back to corner_placement(), which never overlaps the
--- Dock: no Dock frame read; a Dock on another screen; no bottom band (a Dock
--- on the left or right, or auto-hidden, or a band thinner than the smallest
--- pill, [edit].min_scale); a Dock whose height needs a size outside [edit];
--- or a gap narrower than [dock].min_width.
--- @param canon table
--- @param geometry table { full, visible, dock } — the screen's full and visible
---   frames, and the Dock's on-screen frame (nil when unknown), all { x, y, w, h }
---   in the same top-left-origin coordinates.
--- @param mode string "compact" or "graph".
--- @return table { placement = "dock_gap"|"corner", reason, x, y, w, h, scale, base_width }
---   x, y, w, h is the frame drawn; base_width is its width at scale 1.
function M.dock_placement(canon, geometry, mode)
	local full, visible, dock = geometry.full, geometry.visible or geometry.full, geometry.dock
	if type(dock) ~= "table" or not (finite(dock.x) and finite(dock.y) and finite(dock.w) and finite(dock.h))
		or dock.w <= 0 or dock.h <= 0 then
		return M.corner_placement(canon, visible, mode, "no_dock_frame")
	end
	local centre_x, centre_y = dock.x + dock.w / 2, dock.y + dock.h / 2
	if centre_x < full.x or centre_x >= full.x + full.w or centre_y < full.y or centre_y >= full.y + full.h then
		return M.corner_placement(canon, visible, mode, "dock_on_other_screen")
	end
	if not M.dock_band(canon, full, visible) then
		return M.corner_placement(canon, visible, mode, "no_bottom_dock")
	end
	local base_w, base_h = M.base_size(canon, mode)
	local scale = dock.h / base_h
	if scale < canon.edit.min_scale or scale > canon.edit.max_scale then
		return M.corner_placement(canon, visible, mode, "dock_height_out_of_range")
	end
	local margin = canon.dock.gap_margin
	local screen_right = full.x + full.w
	local available = screen_right - (dock.x + dock.w) - 2 * margin
	local w = math.min(base_w * scale, available * canon.dock.max_gap_fraction)
	if w < canon.dock.min_width then
		return M.corner_placement(canon, visible, mode, "gap_too_small")
	end
	return {
		placement = "dock_gap", reason = "bottom_dock",
		x = screen_right - margin - w, y = dock.y, w = w, h = dock.h,
		scale = scale, base_width = w / scale,
	}
end

--- The pill's default place where no Dock frame is known (Linux, and the
--- mirror on Windows): corner_placement() of the compact pill. A bottom
--- taskbar or panel spans the screen's width and holds the tray and clock at
--- its right end, so there is no empty strip beside it to fill: the pill sits
--- above it, inside the work area.
--- @param canon table
--- @param full table { x, y, w, h } — the whole screen.
--- @param visible table|nil { x, y, w, h } — the visible frame; nil = the whole screen.
--- @return number x, number y, number scale The pill's top-left and its size factor.
function M.default_placement(canon, full, visible)
	local place = M.corner_placement(canon, visible or full, "compact", "no_dock_frame")
	return place.x, place.y, place.scale
end

--- The pill's default top-left corner at its canon size: the screen's
--- bottom-right, inset — default_placement() with no Dock to match.
--- @param canon table
--- @param screen table { x, y, w, h } — the full screen.
--- @return number x, number y
function M.default_anchor(canon, screen)
	local x, y = M.default_placement(canon, screen, screen)
	return x, y
end

--- A saved place brought back onto a screen that still exists: the screen
--- holding the pill's centre, else the first (main) one, with the whole pill
--- inside it. A display that was unplugged no longer strands the widget.
--- @param canon table
--- @param x number The pill's top-left.
--- @param y number
--- @param scale number
--- @param screens table Array of { x, y, w, h }, the main screen first.
--- @return number x, number y
function M.clamp_anchor(canon, x, y, scale, screens)
	if type(screens) ~= "table" or not screens[1] then return x, y end
	local pill_w, pill_h = M.pill_size(canon)
	local w, h = pill_w * scale, pill_h * scale
	local cx, cy = x + w / 2, y + h / 2
	local target = screens[1]
	for _, screen in ipairs(screens) do
		if cx >= screen.x and cx < screen.x + screen.w and cy >= screen.y and cy < screen.y + screen.h then
			target = screen
			break
		end
	end
	local nx = math.max(target.x, math.min(x, target.x + target.w - w))
	local ny = math.max(target.y, math.min(y, target.y + target.h - h))
	return nx, ny
end

-- The frame fields that are lengths, scaled with the widget's size.
local SCALED_FIELDS = {
	"width", "height", "radius", "number_font_size", "unit_font_size", "height_number", "strip_y",
	"height_unit", "padding", "bottom", "border_width", "line_width", "text_size",
}

--- A frame at the user's size: every length times `scale`, the curve too.
--- Scaling a scaled frame composes: its `scale` field is the total factor.
--- @param frame table From compact_frame() or graph_frame().
--- @param scale number
--- @return table A new frame; the input is untouched.
function M.scale_frame(frame, scale)
	local out = {}
	for key, value in pairs(frame) do out[key] = value end
	out.scale = (frame.scale or 1) * scale
	for _, key in ipairs(SCALED_FIELDS) do
		if type(frame[key]) == "number" then out[key] = frame[key] * scale end
	end
	if type(frame.points) == "table" then
		out.points = {}
		for index, point in ipairs(frame.points) do
			out.points[index] = { x = point.x * scale, y = point.y * scale }
		end
	end
	return out
end

--- Where a frame's top-left goes for the pill anchored at (x, y): the graph
--- shares the pill's bottom-right corner.
--- @param canon table
--- @param frame table From compact_frame() or graph_frame(), scaled or not.
--- @param anchor_x number
--- @param anchor_y number
--- @return number x, number y
function M.frame_origin(canon, frame, anchor_x, anchor_y)
	if frame.mode ~= "graph" then return anchor_x, anchor_y end
	local scale = frame.scale or 1
	local pill_w, pill_h = M.pill_size(canon)
	return anchor_x + pill_w * scale - frame.width, anchor_y + pill_h * scale - frame.height
end

--- The pill anchor for a frame whose top-left the user dragged to (x, y).
--- @param canon table
--- @param frame table
--- @param x number
--- @param y number
--- @return number anchor_x, number anchor_y
function M.anchor_from_origin(canon, frame, x, y)
	if frame.mode ~= "graph" then return x, y end
	local scale = frame.scale or 1
	local pill_w, pill_h = M.pill_size(canon)
	return x + frame.width - pill_w * scale, y + frame.height - pill_h * scale
end




-- =========================================
-- =========================================
-- ======= 5/ Placing it by hand ===========
-- =========================================
-- =========================================

--- A believable typing speed for the widget while the user places it: a slow
--- swell with two quicker ripples over it, inside the canon's centre ± swing,
--- so the readout and the graph move as they do while typing.
--- @param canon table
--- @param t number Seconds, any origin.
--- @return number Whole words per minute, never negative.
function M.simulated_wpm(canon, t)
	local e = canon.edit
	local phase = 2 * math.pi * t / e.simulation_period_s
	local wave = 0.6 * math.sin(phase) + 0.3 * math.sin(phase * 2.7 + 1) + 0.1 * math.sin(phase * 7.3 + 2)
	return math.max(0, math.floor(e.simulation_center_wpm + e.simulation_swing_wpm * wave + 0.5))
end

--- How the edit chrome is drawn: the [edit] sizes, with colours the widget
--- already has rather than new ones, so the theme's palette stays the source.
--- The bar takes the graph panel's background, the done button the manual
--- keystroke colour, and its label and the outline the active text colour.
--- @param canon table
--- @return table A fresh table the caller may keep.
function M.edit_style(canon)
	local style = {}
	for key, value in pairs(canon.edit) do style[key] = value end
	style.bar_background = canon.graph.background
	style.button_background = canon.colors.bg_manual
	style.text_color = canon.colors.text_active
	style.outline_color = canon.colors.text_active
	return style
end

--- The surface while the widget is being placed: the frame with a bar above
--- it holding the done button, the bar at least [edit].bar_min_width wide so
--- its label fits a small pill, and a resize grip in the frame's bottom-right
--- corner. The surface's right edge stays on the frame's right edge.
--- @param canon table
--- @param frame table A scaled frame.
--- @return table { width, height, frame_x, frame_y, bar, button, grip } in surface coordinates.
function M.edit_layout(canon, frame)
	local e = canon.edit
	local width = math.max(frame.width, e.bar_min_width)
	local frame_x = width - frame.width
	local inset = e.outline_width
	return {
		width = width,
		height = frame.height + e.bar_height,
		frame_x = frame_x,
		frame_y = e.bar_height,
		bar = { x = 0, y = 0, w = width, h = e.bar_height },
		button = { x = inset, y = inset, w = width - 2 * inset, h = e.bar_height - 2 * inset },
		grip = { x = width - e.grip_size, y = e.bar_height + frame.height - e.grip_size,
			w = e.grip_size, h = e.grip_size },
	}
end

local function inside(rect, x, y)
	return x >= rect.x and x < rect.x + rect.w and y >= rect.y and y < rect.y + rect.h
end

--- What a press at (x, y) on the editing surface does.
--- @param layout table From edit_layout().
--- @param x number Surface coordinates.
--- @param y number
--- @return string "done", "resize" or "move".
function M.edit_hit(layout, x, y)
	if inside(layout.button, x, y) then return "done" end
	if inside(layout.grip, x, y) then return "resize" end
	return "move"
end

--- The size a grip drag gives: the pill grows with the pointer's larger
--- relative move, so the widget keeps its proportions.
--- @param canon table
--- @param start_scale number The size when the drag began.
--- @param dx number Pointer travel since then.
--- @param dy number
--- @return number scale Inside the [edit] bounds.
function M.resize_scale(canon, start_scale, dx, dy)
	local pill_w, pill_h = M.pill_size(canon)
	local by_w = (pill_w * start_scale + dx) / pill_w
	local by_h = (pill_h * start_scale + dy) / pill_h
	return M.clamp_scale(canon, math.max(by_w, by_h))
end

return M
