--- tests/hardware/run_preview_bubble_pixels.lua

--- ==============================================================================
--- MODULE: Preview Bubble Pixels, Linux
--- DESCRIPTION:
--- The Linux twin of the Windows test_preview_bubble_pixels.ahk. The hotstring
--- preview's category glyphs (✓ autocorrection, ✦ magic key, ✎ personal,
--- • other, read from the catalogue) are drawn by the production cairo path
--- (graphics_renderer.paint_offscreen, the window's own paint) into an image,
--- on the plain panel and on a tint of every 30° of hue, and measured on its
--- pixels:
---   1. Pango maps each glyph to a font (no missing-glyph box);
---   2. the chip sits where the layout puts it, filled with the chip grey;
---   3. the chip holds glyph ink, inside its edges (nothing cut);
---   4. the ink reaches 7:1 against the chip (WCAG 2.2 1.4.6, AAA: the glyph
---      is hint-sized text, below WCAG's large text).
---
--- Exit 0 = every glyph passes. 1 = one does not. 2 = the environment cannot
--- host the test (no display, no lgi, no GTK).
--- ==============================================================================

local AAA = 7.0
-- A channel this far from the chip grey is glyph ink, not the chip.
local INK_DELTA = 24
-- The fewest ink pixels a drawn glyph leaves on its chip.
local MIN_INK = 6

local function abort(message)
	io.stderr:write("ENVIRONMENT: " .. message .. "\n")
	os.exit(2)
end

print("=== the preview bubble's category glyphs, on their pixels ===")

if not os.getenv("DISPLAY") then abort("no display server — run under xvfb-run.") end
local ok_lgi, lgi = pcall(require, "lgi")
if not ok_lgi then abort("lgi is not installed.") end
local Gdk = lgi.require("Gdk", "3.0")
local Pango = lgi.require("Pango")
local PangoCairo = lgi.require("PangoCairo")

-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local Renderer = require("core.ui.adapters.graphics_renderer")
if not Renderer.is_available() then abort("the renderer cannot bind GTK.") end
local Config = require("core.ui.ui.tooltip.config")
local Paths = require("core.fs.engine.paths")
local TomlReader = require("core.text.engine.toml.reader")

local failures = {}
local function expect(ok, label)
	print((ok and "  ok   " or "  FAIL ") .. label)
	if not ok then failures[#failures + 1] = label end
end





-- ==========================================
-- ==========================================
-- ======= 1/ The glyphs and the colours ====
-- ==========================================
-- ==========================================

--- One value of a catalogue TOML, or an error naming it.
local function catalogue_value(file, section, key)
	local parsed = TomlReader.parse(Paths.shared("hotstrings/data/catalogue/" .. file))
	-- The reader keeps [_meta] apart from the catalogue's sections.
	local tables = section == "_meta" and parsed and parsed.meta or (parsed and parsed.sections and parsed.sections[section])
	local value = type(tables) == "table" and tables[key] or nil
	assert(type(value) == "string" and value ~= "", "catalogue " .. file .. " [" .. section .. "] " .. key)
	return value
end

local GLYPHS = {
	{ name = "autocorrection", glyph = catalogue_value("autocorrection.toml", "_meta", "glyph") },
	{ name = "magic key", glyph = catalogue_value("magickey.toml", "_meta", "glyph") },
	{ name = "personal", glyph = catalogue_value("defaults.toml", "glyphs", "personal") },
	{ name = "other", glyph = catalogue_value("defaults.toml", "glyphs", "global_default") },
}

--- An accent of the given hue, at full saturation and mid lightness.
local function hue_accent(degrees)
	local h = degrees / 60
	local x = 1 - math.abs(h % 2 - 1)
	local rgb = ({ { 1, x, 0 }, { x, 1, 0 }, { 0, 1, x }, { 0, x, 1 }, { x, 0, 1 }, { 1, 0, x } })[math.floor(h) % 6 + 1]
	return { red = rgb[1], green = rgb[2], blue = rgb[3] }
end

local ACCENTS = { { name = "plain panel", accent = nil } }
for degrees = 0, 330, 30 do
	ACCENTS[#ACCENTS + 1] = { name = degrees .. "° tint", accent = hue_accent(degrees) }
end

--- WCAG relative luminance of 0..255 channels.
local function luminance(r, g, b)
	local function linear(c)
		c = c / 255
		return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
	end
	return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
end

local function contrast(a, b)
	local la, lb = luminance(a[1], a[2], a[3]), luminance(b[1], b[2], b[3])
	if la < lb then la, lb = lb, la end
	return (la + 0.05) / (lb + 0.05)
end





-- ==========================================
-- ==========================================
-- ======= 2/ Each glyph is in a font =======
-- ==========================================
-- ==========================================

local style = Config.load()
local probe = PangoCairo.create_layout(lgi.cairo.Context.create(lgi.cairo.ImageSurface.create("ARGB32", 1, 1)))
local description = Pango.FontDescription.from_string(style.fonts.main)
description:set_size(style.sizes.hint * Pango.SCALE)
probe:set_font_description(description)
for _, entry in ipairs(GLYPHS) do
	probe:set_text(entry.glyph, -1)
	expect(probe:get_unknown_glyphs_count() == 0,
		entry.name .. " glyph " .. entry.glyph .. " is drawn from a font, not a missing-glyph box")
end





-- ==========================================
-- ==========================================
-- ======= 3/ Each chip on its pixels =======
-- ==========================================
-- ==========================================

local chip_level = math.floor(style.colors.glyph_badge_white * 255 + 0.5)
local chip = { chip_level, chip_level, chip_level }
local weakest = math.huge

for _, entry in ipairs(GLYPHS) do
	for _, tint in ipairs(ACCENTS) do
		local label = entry.name .. " " .. entry.glyph .. " on the " .. tint.name
		local drawn = assert(Renderer.paint_offscreen(
			{ { text = "exemple", label = "ex", glyph = entry.glyph } },
			{ style = style, accent = tint.accent }))
		local m = drawn.metrics[1]
		assert(m.badge, label .. ": the row has a chip")
		local x = drawn.style.layout.pad_x
		local y = drawn.style.layout.pad_y + math.floor((m.height - m.badge.h) / 2)
		local w, h = math.floor(m.badge.w), math.floor(m.badge.h)
		local pixels = Gdk.pixbuf_get_from_surface(drawn.image, x, y, w, h)
		local stride, channels = pixels:get_rowstride(), pixels:get_n_channels()
		local bytes = pixels:get_pixels()
		local function at(px, py)
			local offset = py * stride + px * channels
			return { bytes:byte(offset + 1, offset + 3) }
		end
		local function is_ink(rgb)
			return math.abs(rgb[1] - chip_level) > INK_DELTA or math.abs(rgb[2] - chip_level) > INK_DELTA
				or math.abs(rgb[3] - chip_level) > INK_DELTA
		end

		-- The chip's corners, which no glyph reaches, are the chip grey.
		local corners_ok = true
		for _, corner in ipairs({ { 0, 0 }, { w - 1, 0 }, { 0, h - 1 }, { w - 1, h - 1 } }) do
			if is_ink(at(corner[1], corner[2])) then corners_ok = false end
		end

		local ink, edge, best = 0, false, 0
		for py = 0, h - 1 do
			for px = 0, w - 1 do
				local rgb = at(px, py)
				if is_ink(rgb) then
					ink = ink + 1
					if px == 0 or py == 0 or px == w - 1 or py == h - 1 then edge = true end
					best = math.max(best, contrast(rgb, chip))
				end
			end
		end
		weakest = math.min(weakest, best)
		expect(corners_ok and ink >= MIN_INK and not edge and best >= AAA, string.format(
			"%s: chip at %d,%d (%dx%d), %d ink pixel(s) inside its edges, %.2f:1", label, x, y, w, h, ink, best))
	end
end

print(string.format("  weakest glyph ink on its chip: %.2f:1 (AAA asks %.1f:1)", weakest, AAA))
if #failures > 0 then
	print(#failures .. " check(s) failed.")
	os.exit(1)
end
print("PASS every category glyph is drawn, inside its chip, at 7:1 or more")
os.exit(0)
