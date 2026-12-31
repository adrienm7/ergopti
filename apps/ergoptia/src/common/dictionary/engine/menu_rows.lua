--- common/dictionary/engine/menu_rows.lua

--- ==============================================================================
--- MODULE: Dictionary Menu Rows (Shared)
--- DESCRIPTION:
--- The row data macOS and Linux draw for the `hotstring_dictionary_languages`
--- list row of common/menu/data/menu.toml: « Langues du dictionnaire » with a
--- checkbox per shipped dictionary, « Modèle du mot suivant » with a checkbox
--- per language written that has one, its size said before it is downloaded,
--- then « Désactiver dans <application> » for the window in front. Windows builds the same rows in
--- windows/dictionary/menu_rows.ahk.
--- Pure data: the drivers' renderers materialise the rows and own the writes.
--- ==============================================================================

local LabelValue = require("core.i18n.engine.label_value")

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
--- @param value string
--- @return table
function M.toggled(list, value)
	local out = {}
	for _, item in ipairs(list) do
		if item ~= value then out[#out + 1] = item end
	end
	if not holds(list, value) then out[#out + 1] = value end
	table.sort(out)
	return out
end

--- The group's two switches as the renderer's feature rows (ctx.feature_rows
--- of common/menu/engine/renderer.lua): the manifest decides that each row
--- exists and where it hangs, this only supplies its data.
--- @param opts table { t, paths = { autocorrect = path, completion = path },
---   checked = function(key) -> boolean, toggle = function(key, value) -> boolean }
--- @return table path -> function returning one row
function M.feature_rows(opts)
	if type(opts.checked) ~= "function" or type(opts.toggle) ~= "function" then
		error("The dictionary switches need their checked and toggle ports.")
	end
	local rows = {}
	for _, key in ipairs({ "autocorrect", "completion" }) do
		local path = opts.paths[key]
		if type(path) ~= "string" then error("The dictionary switch " .. key .. " has no setting path.") end
		rows[path] = function()
			local checked = opts.checked(key) == true
			return { label = opts.t("menu.hotstrings.dictionary." .. key), checked = checked,
				action = function() return opts.toggle(key, not checked) end }
		end
	end
	return rows
end

--- A size in megabytes, as the menu says it before a download: whole, rounded up, so that no locale needs its decimal
--- separator and a small file never reads as none.
local MEGABYTE = 1000 * 1000

--- The rows of the `hotstring_dictionary_next_word` list: one row whose checkboxes are the languages written that have
--- a next-word model, each with its size; none while no such language is written. Windows grays the list row instead
--- (menu.toml), since its word engine reads no model.
--- @param opts table { t, available = sorted language codes, languages = selected codes,
---   label = function(code) -> row label, name = function(code) -> name in a summary,
---   next_word = codes whose next-word model is kept, model_bytes = function(code) -> its size or nil when none,
---   set_next_word = function(list) }
--- @return table rows
function M.model_rows(opts)
	for _, port in ipairs({ "set_next_word", "model_bytes" }) do
		if type(opts[port]) ~= "function" then error("The next-word rows need their " .. port .. " port.") end
	end
	if type(opts.next_word) ~= "table" then error("The next-word rows need the next-word models kept.") end
	local t = opts.t
	local items, names = {}, {}
	for _, code in ipairs(opts.available) do
		local bytes = holds(opts.languages, code) and opts.model_bytes(code) or nil
		if bytes ~= nil then
			local checked = holds(opts.next_word, code)
			if checked then names[#names + 1] = opts.name(code) end
			local size = ("%d"):format(math.ceil(bytes / MEGABYTE))
			items[#items + 1] = {
				label = (fill(t("menu.hotstrings.dictionary.next_word_item"), opts.label(code)):gsub("{2}", size)),
				checked = checked,
				action = function() return opts.set_next_word(M.toggled(opts.next_word, code)) end,
			}
		end
	end
	if #items == 0 then return {} end
	local summary = #names > 0 and table.concat(names, ", ") or t("menu.hotstrings.typed_languages_none")
	return { { label = LabelValue.compose(t, t("menu.hotstrings.dictionary.next_word"), summary), items = items } }
end

--- The rows of the dictionary list.
--- @param opts table { t, available = sorted language codes, languages = selected codes,
---   label = function(code) -> row label, name = function(code) -> name in a summary,
---   app = front application identity or nil, app_name = its shown name,
---   disabled_apps = list, set_languages = function(list), set_disabled_apps = function(list) }
--- @return table rows
function M.rows(opts)
	for _, port in ipairs({ "set_languages", "set_disabled_apps" }) do
		if type(opts[port]) ~= "function" then error("The dictionary rows need their " .. port .. " port.") end
	end
	local t = opts.t
	local items, names = {}, {}
	for _, code in ipairs(opts.available) do
		local checked = holds(opts.languages, code)
		if checked then names[#names + 1] = opts.name(code) end
		items[#items + 1] = { label = opts.label(code), checked = checked,
			action = function() return opts.set_languages(M.toggled(opts.languages, code)) end }
	end
	local summary = #names > 0 and table.concat(names, ", ") or t("menu.hotstrings.typed_languages_none")
	local rows = { { label = LabelValue.compose(t, t("menu.hotstrings.dictionary.languages"), summary), items = items } }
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
