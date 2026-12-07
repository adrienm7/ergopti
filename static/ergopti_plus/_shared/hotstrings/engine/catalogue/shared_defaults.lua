--- _shared/hotstrings/engine/catalogue/shared_defaults.lua

--- ==============================================================================
--- MODULE: Hotstring Shared Defaults
--- DESCRIPTION:
--- Reads the defaults every hotstring category falls back to out of
--- _shared/hotstrings/data/catalogue/defaults.toml once it is parsed: the
--- colours, the glyph bounds and the default glyphs, plus the expansion
--- delay of the feature manifest.
---
--- FEATURES & RATIONALE:
--- 1. One reading on both Lua drivers: the macOS and Linux catalogue
---    configurations each named every key and checked every glyph. Each driver
---    still reads the file through its own reader and keeps the values in its
---    own module state.
--- 2. Fail fast: a missing key, an invalid glyph or a non-numeric delay
---    raises, naming the file, instead of letting a category fall back to nil.
--- ==============================================================================

local CategoryGlyph = require("hotstrings.engine.category_glyph")

local M = {}

--- Builds the defaults from the parsed file.
--- @param sections table The parsed defaults.toml sections.
--- @param path string The file, named in the errors.
--- @param delay_text any The manifest's hotstrings.expansion_delay default.
--- @return table defaults { delay, global_color, neutral_color, personal_color,
---   glyph_max_codepoints, glyph, glyph_name_key, personal_glyph = { glyph, name_key } }.
function M.read(sections, path, delay_text)
	local function require_key(section, key)
		local s = sections[section]
		if type(s) ~= "table" or s[key] == nil then
			error(string.format("[hotstrings_config] missing key [%s].%s in %s", section, key, path))
		end
		return s[key]
	end

	local defaults = {
		delay                = tonumber(delay_text),
		global_color         = require_key("colors", "global_default"),
		neutral_color        = require_key("colors", "neutral"),
		personal_color       = require_key("colors", "personal"),
		glyph_max_codepoints = tonumber(require_key("glyphs", "max_codepoints")),
		glyph                = require_key("glyphs", "global_default"),
		glyph_name_key       = require_key("glyphs", "global_default_name_key"),
		personal_glyph       = {
			glyph = require_key("glyphs", "personal"), name_key = require_key("glyphs", "personal_name_key") },
	}
	for _, entry in ipairs({ { glyph = defaults.glyph, name_key = defaults.glyph_name_key }, defaults.personal_glyph }) do
		if not CategoryGlyph.is_glyph(entry.glyph, defaults.glyph_max_codepoints)
			or not CategoryGlyph.is_name_key(entry.name_key) then
			error(string.format("[hotstrings_config] [glyphs] in %s holds an invalid glyph or name key: '%s', '%s'",
				path, tostring(entry.glyph), tostring(entry.name_key)))
		end
	end

	if type(defaults.delay) ~= "number" then
		error("[hotstrings_config] hotstrings.expansion_delay must be a number in the feature manifest")
	end
	return defaults
end

return M
