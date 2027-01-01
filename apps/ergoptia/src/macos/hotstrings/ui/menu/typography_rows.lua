--- hotstrings/ui/menu/typography_rows.lua

--- ==============================================================================
--- MODULE: Typography Menu Rows (macOS)
--- DESCRIPTION:
--- The hotstrings menu's « Typographie à la frappe » group
--- (catalog/common/menu/menu.toml hotstrings_typography_group), whose rows
--- common/hotstrings/engine/dynamic/typography/rows.lua builds. A change is saved, then
--- published to the layer through the keymap, which applies it at once.
--- ==============================================================================

local Languages = require("hotstrings.engine.languages")
local LocaleTable = require("_generated.locale_table")
local LocaleVariants = require("_generated.locale_variants")
local Rows = require("hotstrings.engine.dynamic.typography.rows")
local Settings = require("hotstrings.engine.dynamic.typography.typography_settings")
local Logger = require("core.logger.engine.logger")
local i18n = require("core.i18n.engine.i18n")

local M = {}

local LOG = "hotstrings.typography_rows"

--- Saves one setting and publishes the section to the layer.
--- @param ctx table Menu context (state, save_prefs, keymap, updateMenu).
--- @param name string A leaf of the section.
--- @param value any Its new value.
--- @return boolean committed
local function commit(ctx, name, value)
	local field = Settings.field(name)
	local previous = ctx.state[field]
	ctx.state[field] = value
	if ctx.save_prefs() ~= true then
		ctx.state[field] = previous
		Logger.error(LOG, "hotstrings.typography.%s was not saved.", name)
		return false
	end
	local applied = ctx.keymap.set_typography_settings(Settings.of_state(ctx.state)) == true
	if not applied then Logger.error(LOG, "hotstrings.typography.%s was saved but not applied.", name) end
	ctx.updateMenu()
	return applied
end

--- The `items` of the hotstrings_typography group, rendered from its manifest.
--- @param ctx table Menu context.
--- @param ManifestMenu table The shared renderer.
--- @return table|nil { items }
function M.group(ctx, ManifestMenu)
	local ports = {
		t = i18n.get, settings = Settings.current(), languages = Settings.languages(),
		label = function(code) return Languages.label(code, LocaleTable, LocaleVariants) end,
		name = function(code) return Languages.name(code, LocaleTable, LocaleVariants) end,
		set = function(name, value) return commit(ctx, name, value) end,
	}
	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	render_ctx.feature_rows = Rows.feature_rows(ports)
	local rendered = ManifestMenu.build("hotstrings_typography_group", "Hotstrings", nil, nil, render_ctx, {
		["hotstring_typography_language"] = function() return Rows.language_rows(ports) end,
	})
	local items = ManifestMenu.native_child_rows(rendered)
	if items == nil then
		Logger.error(LOG, "The typography rows could not be converted — their submenu is left out.")
		return nil
	end
	return { items = items }
end

return M
