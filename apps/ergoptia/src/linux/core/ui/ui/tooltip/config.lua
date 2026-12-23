--- core/ui/ui/tooltip/config.lua

--- ==============================================================================
--- MODULE: Tooltip Style (Linux)
--- DESCRIPTION:
--- Reads _shared/core/ui/data/tooltip/constants.toml into the tables the renderer
--- draws with. It is the twin of macOS's core/ui/ui/tooltip/config.lua and of the
--- Windows ui_style.ahk, and the three read the same file.
---
--- WHY FAIL-FAST AND NOT DEFAULTS:
--- A missing key here is a broken install, and the alternative is worse than an
--- error: a driver that substituted its own padding would draw a tooltip that
--- looks ALMOST like the other two, and "almost" is exactly the failure nobody
--- reports and nobody can diagnose from a screenshot. The other drivers already
--- raise; this one now does too.
---
--- FOLLOW THE TOML, NOT SPEC.md:
--- _shared/core/ui/data/tooltip/SPEC.md sources screen_margin from [positioning];
--- the TOML declares it under [layout]. The TOML is what every driver reads, so
--- it is what this module reads — and no gate pins the prose against the data,
--- so the drift is worth stating rather than silently working around.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Paths = require("core.fs.engine.paths")
local TomlReader = require("core.text.engine.toml.reader")
local LlmLine = require("core.ui.engine.tooltip.llm_line")
local KeyNames = require("platform.input.keycodes.key_names")

local LOG = "core.ui.ui.tooltip.config"

-- The suffix this driver's per-driver keys carry. macOS reads _hs, Windows _ahk.
local DRIVER_SUFFIX = "_linux"




-- =============================================
-- =============================================
-- ======= 1/ Reading the canon ================
-- =============================================
-- =============================================

--- The parsed sections, read once.
local _sections = nil

--- Loads the shared constants file, or raises.
--- @return table Section name → key → value.
local function sections()
	if _sections then return _sections end

	local path = Paths.shared("core/ui/data/tooltip/constants.toml")
	local parsed = TomlReader.parse(path)
	if type(parsed) ~= "table" or type(parsed.sections) ~= "table" then
		error("[tooltip.config] shared tooltip constants not readable: " .. tostring(path))
	end
	_sections = parsed.sections
	return _sections
end

--- One required key, or an error naming exactly what is missing, through the
--- accessor macOS reads its copy of the constants with.
--- @type fun(section: string, key: string): any
local require_key = require("core.ui.engine.tooltip.constant_keys").reader(sections, "[tooltip.config]")

--- A per-driver key, falling back to the shared one when the file declares only
--- a single value for every driver.
---
--- The fallback is NOT a default: it is the file saying "this value is the same
--- everywhere", which is true of the padding and the corner radius and false of
--- the fonts. A key that exists in neither form still raises.
--- @param section string
--- @param key string Base name, without the driver suffix.
--- @return any
local function require_driver_key(section, key)
	local s = sections()[section]
	if type(s) == "table" and s[key .. DRIVER_SUFFIX] ~= nil then
		return s[key .. DRIVER_SUFFIX]
	end
	return require_key(section, key)
end

--- Parses "#RRGGBB" into 0..1 components.
--- @param hex string
--- @return table { red, green, blue }
local function parse_hex(hex)
	local r, g, b = tostring(hex):match("^#(%x%x)(%x%x)(%x%x)$")
	if not r then
		error("[tooltip.config] not a #RRGGBB colour: " .. tostring(hex))
	end
	return {
		red   = tonumber(r, 16) / 255,
		green = tonumber(g, 16) / 255,
		blue  = tonumber(b, 16) / 255,
	}
end




-- =============================================
-- =============================================
-- ======= 2/ The style tables =================
-- =============================================
-- =============================================

--- Builds every style table the renderer needs. Raises on a missing key.
--- @return table
function M.load()
	local bg = parse_hex(require_key("colors", "bg_hex"))

	local style = {
		fonts = {
			main = require_driver_key("typography", "font_main"),
			bold = require_driver_key("typography", "font_bold"),
		},
		sizes = {
			main = require_driver_key("typography", "font_size_main"),
			hint = require_driver_key("typography", "font_size_hint"),
			info = require_driver_key("typography", "font_size_info"),
		},
		layout = {
			pad_x            = require_key("layout", "pad_x"),
			pad_y            = require_key("layout", "pad_y"),
			line_spacing     = require_key("layout", "line_spacing"),
			hint_spacing     = require_key("layout", "hint_spacing"),
			label_gap        = require_key("layout", "label_gap"),
			-- The framed badge of a preview row's category glyph
			-- (CategoryGlyph.badge_geometry).
			glyph_badge_pad_x  = require_key("layout", "glyph_badge_pad_x"),
			glyph_badge_pad_y  = require_key("layout", "glyph_badge_pad_y"),
			glyph_badge_gap    = require_key("layout", "glyph_badge_gap"),
			glyph_outline      = require_key("layout", "glyph_outline"),
			llm_max_content_width = require_key("layout", "llm_max_content_width"),
			corner_radius    = require_key("layout", "corner_radius"),
			separator_height = require_key("layout", "separator_height"),
			-- SPEC.md files this under [positioning]; the TOML declares it under
			-- [layout] and the TOML is what every driver reads.
			screen_margin    = require_key("layout", "screen_margin"),
		},
		positioning = {
			caret_offset_x      = require_key("positioning", "caret_offset_x"),
			caret_offset_y      = require_key("positioning", "caret_offset_y"),
			window_offset_y     = require_key("positioning", "window_offset_y"),
			-- Named in full rather than composed from a suffix. A cross-driver gate
			-- records which driver reads which shared positioning constant, and it
			-- reads SOURCE — so a key assembled at runtime is a key that reach
			-- record cannot see, and the value would drop out of the ledger while
			-- still being used.
			window_bottom_inset = require_key("positioning", "window_bottom_inset_linux"),
			max_caret_height    = require_key("positioning", "max_caret_height"),
		},
		colors = {
			bg           = { red = bg.red, green = bg.green, blue = bg.blue },
			bg_alpha     = require_key("colors", "bg_alpha"),
			canvas_alpha = require_driver_key("colors", "canvas_alpha"),
			border_white = require_key("colors", "border_white"),
			border_alpha = require_driver_key("colors", "border_alpha"),
			sep_alpha    = require_driver_key("colors", "sep_alpha"),
			-- The fill of the category glyph chip, 4.5:1 against every tint.
			glyph_badge_white = require_key("colors", "glyph_badge_white"),
		},
		tint = {
			lightness  = require_key("tint", "lightness"),
			saturation = require_key("tint", "saturation"),
		},
	}

	Logger.done(LOG, "Tooltip style loaded (pad %d/%d, radius %d, font %s %d).",
		style.layout.pad_x, style.layout.pad_y, style.layout.corner_radius,
		tostring(style.fonts.main), style.sizes.main)
	return style
end

--- How long a preview with no trigger delay stays: the shared [timing]
--- safety_timeout_sec, read on the three OS (TWD-1, decided by the maintainer on
--- 2026-11-16), so a bubble never lingers after the typing stopped.
--- @return number seconds
function M.safety_timeout_seconds()
	return require_key("timing", "safety_timeout_sec")
end

--- A preview's visible lifetime for its trigger delay: the shared decrement
--- hides the bubble just before the trigger window closes, never below the
--- shared floor, as on Windows and macOS. A delay of 0 or less is no expiry.
--- @param delay number Trigger delay in seconds.
--- @return number seconds 0 when the preview never expires.
function M.effective_delay(delay)
	if type(delay) ~= "number" or delay ~= delay or delay <= 0 then return 0 end
	local decrement = require_key("timing", "timeout_decrement_sec")
	local floor = require_key("timing", "timeout_floor_sec")
	return math.max(floor, delay - decrement)
end

--- The hotstring category whose delay override sets an AI suggestion's
--- lifetime: the Delays submenu's AI row, the key Windows and macOS read too.
--- @return string category
function M.llm_delay_category()
	return require_key("llm_ui", "delay_category")
end

--- The shared default lifetime of an AI suggestion before the decrement, the
--- value the Delays submenu's AI row shows while the user has set none.
--- @return number seconds
function M.llm_timeout_default()
	return require_key("timing", "llm_timeout_sec")
end

--- An AI suggestion's lifetime: the user's llm_prediction delay when one is set,
--- else the shared [timing] llm_timeout_sec, less the shared decrement and never
--- below the floor, as on Windows and macOS. A delay of 0 keeps the suggestion
--- until the next activity, as on macOS.
--- @param override number|nil The user's llm_prediction delay in seconds.
--- @return number seconds 0 when the suggestion never expires.
function M.llm_timeout_seconds(override)
	if override ~= nil and (type(override) ~= "number" or override ~= override or override < 0) then
		error("llm_timeout_seconds: the override must be a non-negative number of seconds, got " .. tostring(override), 2)
	end
	local timeout = override or M.llm_timeout_default()
	if timeout == 0 then return 0 end
	return math.max(require_key("timing", "timeout_floor_sec"),
		timeout - require_key("timing", "timeout_decrement_sec"))
end

--- The chrome of an AI prediction line, read once.
local _llm_line = nil

--- The mark, the spacing and the colours of the AI prediction lines.
---
--- Apart from M.load() because the suggestion overlay builds its rows before
--- any panel style reaches it, and what a line reads must not depend on which
--- renderer draws it.
--- @return table { mark, align, shortcut_spec, colors = { typed, corrected,
---   next, cursor, label } }
function M.llm_line()
	if _llm_line then return _llm_line end
	-- The shortcut column's modifiers (_shared/core/ui/engine/tooltip/llm_line.lua), named
	-- by the shared key name table in the active language (« Ctrl+Maj+3 »).
	local shortcut_spec = LlmLine.shortcut_spec(require_key("llm_ui", "shortcut_modifier_order"),
		require_key("llm_ui", "shortcut_joiner_linux"), function(name)
			return KeyNames.label(name, "linux", require("core.i18n.engine.i18n").get)
		end)
	if not shortcut_spec then
		error("[llm_ui].shortcut_modifier_order and shortcut_joiner_linux must declare the shortcut column")
	end
	_llm_line = {
		mark          = require_key("llm_ui", "active_prefix"),
		align         = require_key("llm_ui", "inactive_align_char"),
		shortcut_spec = shortcut_spec,
		colors = {
			typed     = parse_hex(require_key("llm_colors", "unsel_gray_hex")),
			corrected = parse_hex(require_key("llm_colors", "corr_sel_hex")),
			next      = parse_hex(require_key("llm_colors", "nw_sel_hex")),
			cursor    = parse_hex(require_key("llm_colors", "cursor_hex")),
			-- The shortcut column is muted on every row, the selected one included.
			label     = parse_hex(require_key("llm_colors", "cmd_dim_hex")),
		},
	}
	return _llm_line
end

--- Test seam: forgets the parsed file so a case can drive a different one.
function M._reset()
	_sections = nil
	_llm_line = nil
end

return M
