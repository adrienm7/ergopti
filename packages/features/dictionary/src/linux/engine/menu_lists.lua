--- dictionary/engine/menu_lists.lua

--- ==============================================================================
--- MODULE: Dictionary Lists Of The Menu (Linux)
--- DESCRIPTION:
--- The two list rows of the dictionary group the Linux menu draws
--- (common/menu/data/menu.toml): « Langues du dictionnaire » with
--- « Désactiver dans <application> », and « Modèle du mot suivant ». The rows
--- are common/dictionary/engine/menu_rows.lua's; this module gives them the
--- settings (dictionary_settings.lua), the shared data and the words owner.
--- ==============================================================================

local M = {}

local LEAF = require("settings.engine.keys").LEAF

--- What both lists read, then what `own` adds to it.
--- @param menu table See M.languages.
--- @param own function(settings, changed(name, list), data_dir, read) -> the options of the list
local function rows(menu, builder, own)
	local Settings, Dictionary = require("dictionary.engine.dictionary_settings"), require("dictionary.engine")
	local data_dir, read = require("core.fs.engine.paths").shared("dictionary/data"), require("core.fs.adapters.file_system").read
	local settings = Settings.current()
	local opts = own(settings, function(name, list) return menu.changed(Settings.set(name, list)) end, data_dir, read)
	opts.t, opts.label, opts.name = menu.t, menu.label, menu.name
	opts.available, opts.languages = Dictionary.available_languages(data_dir, read), settings.languages
	opts.locales = require("core.i18n.engine.i18n").system_locales()
	return require("dictionary.engine.menu_rows")[builder](opts)
end

--- « Langues du dictionnaire » and « Désactiver dans <application> ».
--- @param menu table { t, label(code) -> row label, name(code) -> name in a summary, front = the application in front
---   or nil, changed(committed) -> what the menu answers once a setting was written }
--- @return table rows
function M.languages(menu)
	return rows(menu, "rows", function(settings, changed)
		return {
			app = require("layouts.engine.emulation.game_keys").app_key("linux", menu.front),
			app_name = menu.front, disabled_apps = settings.disabled_apps,
			waiting = require("dictionary.engine.word_owner").waiting(),
			set_languages = function(list) return changed("languages", list) end,
			set_disabled_apps = function(list) return changed(LEAF.DISABLED_APPS, list) end,
		}
	end)
end

--- « Modèle du mot suivant »: a checkbox per language written that has a model, its size said until it is here.
--- @param menu table See M.languages.
--- @return table rows
function M.next_word(menu)
	return rows(menu, "model_rows", function(settings, changed, data_dir, read)
		local sizes = require("dictionary.engine").model_sizes(data_dir, read)
		return {
			next_word = settings.next_word, model_bytes = function(code) return sizes[code] end,
			model_present = require("dictionary.engine.word_owner").model_stored,
			set_next_word = function(list) return changed(LEAF.NEXT_WORD, list) end,
		}
	end)
end

return M
