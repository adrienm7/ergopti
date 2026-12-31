--- common/hotstrings/engine/dynamic/typography/rows.lua

--- ==============================================================================
--- MODULE: Typography Menu Rows (shared)
--- DESCRIPTION:
--- The row data macOS and Linux draw for the `hotstrings_typography_group` of
--- catalog/common/menu/menu.toml: the switches, then the `hotstring_typography_language`
--- list row, « Règles typographiques » with one row per language. Windows builds
--- the same rows in windows/hotstrings/engine/dynamic/typography/layer.ahk.
--- Pure data: the drivers' renderers materialise the rows and own the writes.
--- ==============================================================================

local LabelValue = require("core.i18n.engine.label_value")
local Layer = require("hotstrings.engine.dynamic.typography.layer")
local KEY = require("settings._generated.keys").KEY

local M = {}

local PREFIX = KEY.HOTSTRINGS_TYPOGRAPHY .. "."

--- The switches as the renderer's feature rows, by setting path.
--- @param opts table { t = function(key) -> text, settings = table, set = function(name, value) -> boolean }
--- @return table path -> function returning one row
function M.feature_rows(opts)
	local rows = {}
	for _, name in ipairs(Layer.SWITCHES) do
		rows[PREFIX .. name] = function()
			local checked = opts.settings[name] == true
			return { label = opts.t("menu." .. PREFIX .. name), checked = checked,
				action = function() return opts.set(name, not checked) end }
		end
	end
	return rows
end

--- « Règles typographiques »: one row per language, the one in force checked.
--- @param opts table feature_rows' options, plus languages = codes in order,
---   label = function(code) -> row label, name = function(code) -> name in the summary
--- @return table rows
function M.language_rows(opts)
	local items = {}
	for _, code in ipairs(opts.languages) do
		items[#items + 1] = { label = opts.label(code), checked = opts.settings.language == code,
			action = function() return opts.set("language", code) end }
	end
	return { { label = LabelValue.compose(opts.t, opts.t("menu." .. PREFIX .. "language"),
		opts.name(opts.settings.language)), items = items } }
end

return M
