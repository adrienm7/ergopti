--- dictionary/menu_rows.lua

--- ==============================================================================
--- MODULE: Dictionary Menu Rows (macOS)
--- DESCRIPTION:
--- The data of the hotstrings menu's « Dictionnaire » group
--- (common/menu/data/menu.toml hotstrings_dictionary_group): the two feature
--- switches hotstrings.dictionary.autocorrect and .completion, and the list rows
--- hotstring_dictionary_languages and hotstring_dictionary_next_word, whose rows
--- common/dictionary/engine/menu_rows.lua builds. A change is saved, then published to the layer through the keymap
--- (dictionary/engine/dictionary_layer.lua), which loads or releases at once.
--- ==============================================================================

local Languages = require("hotstrings.engine.languages")
local LocaleTable = require("_generated.locale_table")
local SharedRows = require("dictionary.engine.menu_rows")
local DictionaryLayer = require("dictionary.engine.dictionary_layer")
local Logger = require("core.logger.engine.logger")
local i18n = require("core.i18n.engine.i18n")

local M = {}

local LOG = "dictionary.menu_rows"

-- Menu-state field of each setting (settings/engine/preferences/preferences.lua).
local FIELD = {
	autocorrect = "dictionary_autocorrect",
	completion = "dictionary_completion",
	languages = "dictionary_languages",
	disabled_apps = "dictionary_disabled_apps",
	next_word = "dictionary_next_word",
}

--- The five settings as the menu state holds them (nil: the manifest default).
local function published(state)
	return {
		autocorrect = state[FIELD.autocorrect], completion = state[FIELD.completion],
		languages = state[FIELD.languages], disabled_apps = state[FIELD.disabled_apps],
		next_word = state[FIELD.next_word],
	}
end

--- Saves one setting and publishes the five to the layer.
--- @param ctx table Menu context (state, save_prefs, keymap, updateMenu).
--- @param key string autocorrect, completion, languages, disabled_apps or next_word.
--- @param value any The new value.
--- @return boolean committed
local function commit(ctx, key, value)
	local field = FIELD[key]
	local previous = ctx.state[field]
	ctx.state[field] = value
	if ctx.save_prefs() ~= true then
		ctx.state[field] = previous
		Logger.error(LOG, "hotstrings.dictionary.%s was not saved.", key)
		return false
	end
	if ctx.keymap.set_dictionary_settings(published(ctx.state)) ~= true then
		Logger.error(LOG, "hotstrings.dictionary.%s was saved but not applied.", key)
		return false
	end
	Logger.info(LOG, "hotstrings.dictionary.%s updated.", key)
	ctx.updateMenu()
	return true
end

--- The renderer's feature rows of the group, by setting path.
--- @param ctx table Menu context.
--- @return table path -> function returning one row
function M.feature_rows(ctx)
	return SharedRows.feature_rows({
		t = i18n.get,
		paths = DictionaryLayer.SETTING,
		checked = function(key) return DictionaryLayer.settings()[key] end,
		toggle = function(key, value) return commit(ctx, key, value) end,
	})
end

--- « Langues du dictionnaire » and « Désactiver dans <application> ».
--- @param ctx table Menu context.
--- @return table rows
function M.languages(ctx)
	local WindowInfo = require("platform.focus.window_info")
	local front = WindowInfo.frontmost_application()
	local settings = DictionaryLayer.settings()
	return SharedRows.rows({
		t = i18n.get,
		available = DictionaryLayer.available_languages(),
		languages = settings.languages,
		label = function(code) return Languages.label(code, LocaleTable) end,
		name = function(code) return Languages.name(code, LocaleTable) end,
		app = front and front.bundle_id or nil,
		app_name = front and WindowInfo.frontmost_application_name() or nil,
		disabled_apps = settings.disabled_apps,
		set_languages = function(list) return commit(ctx, "languages", list) end,
		set_disabled_apps = function(list) return commit(ctx, require("settings.engine.keys").LEAF.DISABLED_APPS, list) end,
	})
end

--- « Modèle du mot suivant »: a checkbox per language written that has a model, its size said.
--- @param ctx table Menu context.
--- @return table rows
function M.next_word(ctx)
	local settings = DictionaryLayer.settings()
	local sizes = DictionaryLayer.model_sizes()
	return SharedRows.model_rows({
		t = i18n.get,
		available = DictionaryLayer.available_languages(),
		languages = settings.languages,
		label = function(code) return Languages.label(code, LocaleTable) end,
		name = function(code) return Languages.name(code, LocaleTable) end,
		next_word = settings.next_word,
		model_bytes = function(code) return sizes[code] end,
		set_next_word = function(list) return commit(ctx, require("settings.engine.keys").LEAF.NEXT_WORD, list) end,
	})
end

--- The `items` of the hotstrings_dictionary group, rendered from its manifest.
--- @param ctx table Menu context.
--- @param ManifestMenu table The shared renderer.
--- @return table|nil { items }
function M.group(ctx, ManifestMenu)
	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	render_ctx.feature_rows = M.feature_rows(ctx)
	local rendered = ManifestMenu.build("hotstrings_dictionary_group", "Hotstrings", nil, nil, render_ctx, {
		["hotstring_dictionary_languages"] = function() return M.languages(ctx) end,
		["hotstring_dictionary_next_word"] = function() return M.next_word(ctx) end,
	})
	local child_rows = ManifestMenu.native_child_rows(rendered)
	if child_rows == nil then
		Logger.error(LOG, "The dictionary rows could not be converted — their submenu is left out.")
		return nil
	end
	return { items = child_rows }
end

return M
