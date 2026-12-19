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
	neutral_sources = { none = "boolean", manual = "boolean" },
}

-- Strings that are names, not colours: the Storage keys of the saved position.
local REQUIRED_NAMES = {
	position = { storage_x = true, storage_y = true, storage_pair = true },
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

--- Reads and checks the canon.
--- @param path string The constants.toml path, resolved by the driver.
--- @param decode function TOML text → table.
--- @return table|nil canon, string|nil error
function M.load(path, decode)
	if type(path) ~= "string" or path == "" then return nil, "no canon path" end
	local fh = io.open(path, "r")
	if not fh then return nil, "cannot open " .. path end
	local text = fh:read("*a")
	fh:close()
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
--- @return table|nil ledger { category, correction_section, completion_section }
--- @return string|nil err
function M.load_ledger(path, decode)
	if type(path) ~= "string" or path == "" then return nil, "no dictionary constants path" end
	local fh = io.open(path, "r")
	if not fh then return nil, "cannot open " .. path end
	local text = fh:read("*a")
	fh:close()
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
--- @param opts table { now_s, hold_s, use_colors, resolve, unit }
--- @return table
function M.compact_frame(canon, stats, opts)
	local c = canon.compact
	local background, source = current_colour(canon, stats, opts)
	return {
		mode = "compact",
		width = c.width,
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
--- @param opts table { now_s, hold_s, use_colors, resolve, unit }
--- @return table
function M.graph_frame(canon, history, stats, opts)
	local g = canon.graph
	local colour, source = current_colour(canon, stats, opts)
	local inner_w = g.width - 2 * g.padding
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
		width = g.width,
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

--- The pill's default top-left corner: the screen's bottom-right, inset.
--- @param canon table
--- @param screen table { x, y, w, h } — the full screen.
--- @return number x, number y
function M.default_anchor(canon, screen)
	local c = canon.compact
	local height = c.height_number + c.height_gap + c.height_unit
	return screen.x + screen.w - c.width - c.edge_margin, screen.y + screen.h - height - c.edge_margin
end

--- Where a frame's top-left goes for the pill anchored at (x, y): the graph
--- shares the pill's bottom-right corner.
--- @param canon table
--- @param frame table From compact_frame() or graph_frame().
--- @param anchor_x number
--- @param anchor_y number
--- @return number x, number y
function M.frame_origin(canon, frame, anchor_x, anchor_y)
	if frame.mode ~= "graph" then return anchor_x, anchor_y end
	local c = canon.compact
	local pill_h = c.height_number + c.height_gap + c.height_unit
	return anchor_x + c.width - frame.width, anchor_y + pill_h - frame.height
end

--- The pill anchor for a frame whose top-left the user dragged to (x, y).
--- @param canon table
--- @param frame table
--- @param x number
--- @param y number
--- @return number anchor_x, number anchor_y
function M.anchor_from_origin(canon, frame, x, y)
	if frame.mode ~= "graph" then return x, y end
	local c = canon.compact
	local pill_h = c.height_number + c.height_gap + c.height_unit
	return x + frame.width - c.width, y + frame.height - pill_h
end

return M
