--- common/dictionary/engine/menu_rows.lua

--- ==============================================================================
--- MODULE: Dictionary Menu Rows (Shared)
--- DESCRIPTION:
--- The switches and the choices of the dictionary group, and the row data macOS and
--- Linux draw for the `hotstring_dictionary_languages` list row of
--- common/menu/data/menu.toml: « Langues du dictionnaire », with « Langues de l’ordinateur »
--- and a checkbox per language with words, then « Désactiver dans <application> » for
--- the window in front, and between them the languages that wait for their words; and
--- for the `hotstring_dictionary_next_word` list row: « Modèle du mot suivant », a
--- checkbox per language written that has a model, its size said until it is on the
--- device. Windows builds the same rows in
--- windows/dictionary/menu_rows.ahk.
--- Pure data: the drivers' renderers materialise the rows and own the writes.
--- ==============================================================================

local ConfigKeys = require("settings.engine.keys")
local COMMAND = require("settings.engine.keys").COMMAND
local LabelValue = require("core.i18n.engine.label_value")
local SystemLanguages = require("dictionary.engine.system_languages")

local M = {}

--- Replaces the « {1} » slot of a translated label; a function replacement, so a
--- « % » in an application name is never read as a pattern.
local function fill(template, value)
	return (template:gsub("{1}", function() return value end))
end

--- Whether a list holds a value.
local function holds(list, value)
	for _, item in ipairs(list) do
		if item == value then return true end
	end
	return false
end

--- A list with `value` added or removed, sorted.
--- @param list table
--- @param value string|nil nil for the list as it is, sorted.
--- @return table
function M.toggled(list, value)
	local out = {}
	for _, item in ipairs(list) do
		if item ~= value then out[#out + 1] = item end
	end
	if value ~= nil and not holds(list, value) then out[#out + 1] = value end
	table.sort(out)
	return out
end

--- Copies into the group's own context the parts `build` adds rows to, so that no other menu sees them.
--- @param own table The context of the group, filled in place.
--- @param menu table The context of the whole menu.
function M.own_parts(own, menu)
	for _, part in ipairs({ "feature_rows", "commands", "state_getters" }) do
		own[part] = {}
		for key, value in pairs(menu[part] or {}) do own[part][key] = value end
	end
end

--- The switches of the group, each a `feature` row of the manifest.
M.SWITCHES = { "correct_send", "grammar", "completion", "learn", "learn_next", "words_mild" }
--- Its choices, each a `choice` row whose command is the row's id, with the setting it writes and the
--- path under which the renderer asks for the value in force.
M.WIRING = {
	{ id = COMMAND.DICTIONARY_CORRECT, setting = "correct", path = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT },
	{ id = COMMAND.DICTIONARY_LEARN_TIMES, setting = "learn_times",
		path = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_TIMES },
	{ id = COMMAND.DICTIONARY_WORDS_BOLD, setting = "words_bold", path = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_BOLD },
}

--- Gives the group's rows their data (ctx of common/menu/engine/renderer.lua): the manifest decides that each row
--- exists and where it hangs, this only says what it shows and what it does.
--- @param ctx table { feature_rows, commands, state_getters }, filled in place.
--- @param opts table { t, paths = switch name -> path, value = function(name) -> the value in force,
---   set = function(name, value) -> boolean committed }
function M.build(ctx, opts)
	if type(opts.value) ~= "function" or type(opts.set) ~= "function" then
		error("The dictionary rows need their value and set ports.")
	end
	local function path_of(name)
		local path = opts.paths[name]
		if type(path) ~= "string" then error("The dictionary setting " .. name .. " has no path.") end
		return path
	end
	for _, name in ipairs(M.SWITCHES) do
		ctx.feature_rows[path_of(name)] = function()
			local checked = opts.value(name) == true
			return { label = opts.t("menu.hotstrings.dictionary." .. name), checked = checked,
				action = function() return opts.set(name, not checked) end }
		end
	end
	for _, row in ipairs(M.WIRING) do
		local name = row.setting
		ctx.commands[row.id] = function(value) return opts.set(name, value) end
		ctx.state_getters[row.path] = function() return opts.value(name) end
	end
end

--- The rows that say which languages do not answer yet, for want of their words.
local function waiting_rows(opts)
	local out = {}
	for _, state in ipairs({ "coming", "failed", "missing" }) do
		local names = {}
		for _, code in ipairs(opts.waiting[state]) do names[#names + 1] = opts.name(code) end
		if #names > 0 then
			out[#out + 1] = { label = fill(opts.t("menu.hotstrings.dictionary.words_" .. state), table.concat(names, ", ")),
				disabled = true }
		end
	end
	return out
end

--- A size in megabytes, as the menu says it before a download: whole, rounded up, so that no locale needs its decimal
--- separator and a small file never reads as none.
local MEGABYTE = 1000 * 1000

--- The rows of the `hotstring_dictionary_next_word` list: one row whose checkboxes are the languages written that have
--- a next-word model, each with the size to download until its model is on the device, then by its name alone; none
--- while no such language is written. Windows grays the list row instead
--- (menu.toml), since its word engine reads no model.
--- @param opts table { t, available = sorted language codes, languages = the setting, locales = the locale names
---   this computer is set to, label = function(code) -> row label, name = function(code) -> name in a summary,
---   next_word = codes whose next-word model is kept, model_bytes = function(code) -> its size or nil when none,
---   model_present = function(code) -> whether its model is on the device, set_next_word = function(list) }
--- @return table rows
function M.model_rows(opts)
	for _, port in ipairs({ "set_next_word", "model_bytes", "model_present" }) do
		if type(opts[port]) ~= "function" then error("The next-word rows need their " .. port .. " port.") end
	end
	if type(opts.next_word) ~= "table" then error("The next-word rows need the next-word models kept.") end
	local t = opts.t
	-- The languages written, those of the computer included, as the language list shows them.
	local written = SystemLanguages.resolved(opts.languages, opts.locales, opts.available)
	local items, names = {}, {}
	for _, code in ipairs(opts.available) do
		local bytes = holds(written, code) and opts.model_bytes(code) or nil
		if bytes ~= nil then
			local checked = holds(opts.next_word, code)
			if checked then names[#names + 1] = opts.name(code) end
			local size = ("%d"):format(math.ceil(bytes / MEGABYTE))
			-- Once the model is on the device, nothing is left to download: the row names the language alone.
			local label = opts.model_present(code) and opts.label(code)
				or (fill(t("menu.hotstrings.dictionary.next_word_item"), opts.label(code)):gsub("{2}", size))
			items[#items + 1] = {
				label = label,
				checked = checked,
				action = function() return opts.set_next_word(M.toggled(opts.next_word, code)) end,
			}
		end
	end
	if #items == 0 then return {} end
	local summary = #names > 0 and table.concat(names, ", ") or t("menu.hotstrings.dictionary.languages_none")
	return { { label = LabelValue.compose(t, t("menu.hotstrings.dictionary.next_word"), summary), items = items } }
end

--- The rows of the dictionary list.
--- @param opts table { t, available = sorted language codes, languages = the setting, locales = the locale names
---   this computer is set to,
---   label = function(code) -> row label, name = function(code) -> name in a summary,
---   app = front application identity or nil, app_name = its shown name,
---   waiting = { coming = codes, failed = codes, missing = codes } (word_owner.lua waiting),
---   disabled_apps = list, set_languages = function(list), set_disabled_apps = function(list) }
--- @return table rows
function M.rows(opts)
	for _, port in ipairs({ "set_languages", "set_disabled_apps" }) do
		if type(opts[port]) ~= "function" then error("The dictionary rows need their " .. port .. " port.") end
	end
	local t = opts.t
	local function named(codes)
		local names = {}
		for _, code in ipairs(opts.available) do
			if holds(codes, code) then names[#names + 1] = opts.name(code) end
		end
		return #names > 0 and table.concat(names, ", ") or t("menu.hotstrings.dictionary.languages_none")
	end
	local of_the_system, follows = SystemLanguages.of_the_system(), SystemLanguages.follows(opts.languages)
	-- The languages in force: what a language checked or unchecked by hand starts from.
	local chosen = SystemLanguages.resolved(opts.languages, opts.locales, opts.available)
	local own = SystemLanguages.resolved(of_the_system, opts.locales, opts.available)
	local items = { { label = fill(t("menu.hotstrings.dictionary.languages_system"), named(own)), checked = follows,
		action = function() return opts.set_languages(follows and M.toggled(chosen) or of_the_system) end } }
	for _, code in ipairs(opts.available) do
		items[#items + 1] = { label = opts.label(code), checked = holds(chosen, code),
			action = function() return opts.set_languages(M.toggled(chosen, code)) end }
	end
	local summary = named(chosen)
	local rows = { { label = LabelValue.compose(t, t("menu.hotstrings.dictionary.languages"), summary), items = items } }
	for _, row in ipairs(waiting_rows(opts)) do rows[#rows + 1] = row end
	if opts.app ~= nil then
		rows[#rows + 1] = {
			label = fill(t("menu.hotstrings.dictionary.app_disable"), opts.app_name or opts.app),
			checked = holds(opts.disabled_apps, opts.app),
			action = function() return opts.set_disabled_apps(M.toggled(opts.disabled_apps, opts.app)) end,
		}
	end
	return rows
end

return M
