--- common/hotstrings/engine/language_menu.lua

--- ==============================================================================
--- MODULE: Hotstring Language Menu Rows (Shared)
--- DESCRIPTION:
--- The row data macOS and Linux draw for the hotstrings menu's two list rows
--- (catalog/common/menu/menu.toml hotstring_typed_languages and
--- hotstring_disabled_entries): « Je tape aussi en » with its per-application
--- part, then « Ne plus jamais corriger « … » » acting on the last correction
--- and « Mots jamais corrigés », the entries to turn back on. Windows builds the
--- same rows in menu/ui/builder/language_rows.ahk.
--- Pure data: the drivers' renderers materialise the rows and own the writes.
--- ==============================================================================

local Conflicts = require("hotstrings.engine.language_conflicts")
local LabelValue = require("core.i18n.engine.label_value")

local M = {}

--- Replaces the « {1} » slot of a translated label; a function replacement, so a
--- « % » in a trigger is never read as a pattern.
local function fill(template, value)
	return (template:gsub("{1}", function() return value end))
end

--- Whether a sorted list holds a code.
local function holds(list, code)
	for _, value in ipairs(list) do
		if value == code then return true end
	end
	return false
end

--- The value a summary row shows: the language names, or « aucune autre langue ».
local function shown(t, name, list)
	if #list == 0 then return t("menu.hotstrings.typed_languages_none") end
	local names = {}
	for _, code in ipairs(list) do names[#names + 1] = name(code) end
	return table.concat(names, ", ")
end

--- « Je tape aussi en »: one submenu holding a checkbox per language for every
--- application, then the application in front and its own list, which can
--- follow the global one (« Comme les autres applications ») or name its own.
--- @param opts table { t, settings = language_conflicts.resolve result, platform,
---   label = function(code) -> row label, name = function(code) -> name in a summary,
---   app = the front application's identity or nil, app_name = the name shown for it,
---   set_languages = function(list), set_app_languages = function(list|nil) }
--- @return table rows One row holding the choices.
function M.typed_languages_rows(opts)
	if type(opts.set_languages) ~= "function" or type(opts.set_app_languages) ~= "function" then
		error("The typed languages need their set_languages and set_app_languages ports.")
	end
	if type(opts.label) ~= "function" or type(opts.name) ~= "function" then
		error("The typed languages need their label and name ports.")
	end
	local t, settings = opts.t, opts.settings
	local items = {}
	for _, code in ipairs(Conflicts.LANGUAGES) do
		items[#items + 1] = { label = opts.label(code), checked = holds(settings.languages, code),
			action = function() return opts.set_languages(Conflicts.toggled(settings.languages, code)) end }
	end
	-- No fixed-label row of its own (the manifest owns those): the application's
	-- part appears once one is known, named by its own row.
	if opts.app ~= nil then
		local own, overridden = Conflicts.languages_for(settings, opts.platform, opts.app)
		local app_items = { { label = t("menu.hotstrings.typed_languages_app_default"), checked = not overridden,
			radio = true, action = function() return opts.set_app_languages(nil) end } }
		for _, code in ipairs(Conflicts.LANGUAGES) do
			-- From « like the other applications », the first click starts from the global list.
			app_items[#app_items + 1] = { label = opts.label(code), checked = overridden and holds(own, code),
				action = function() return opts.set_app_languages(Conflicts.toggled(own, code)) end }
		end
		local app_value = overridden and shown(t, opts.name, own) or t("menu.hotstrings.typed_languages_app_default")
		items[#items + 1] = {
			label = LabelValue.compose(t, fill(t("menu.hotstrings.typed_languages_app"), opts.app_name or opts.app), app_value),
			items = app_items,
		}
	end
	return { { label = LabelValue.compose(t, t("menu.hotstrings.typed_languages"), shown(t, opts.name, settings.languages)),
		items = items } }
end

--- The label of each disabled entry: its trigger, with its category and section
--- when another disabled entry has the same trigger.
--- @param keys table Sorted disabled-entry keys.
--- @return table key -> shown text
function M.disabled_labels(keys)
	local count = {}
	for _, key in ipairs(keys) do
		local _, _, trigger = Conflicts.parse_entry_key(key)
		count[trigger] = (count[trigger] or 0) + 1
	end
	local labels = {}
	for _, key in ipairs(keys) do
		local group, section, trigger = Conflicts.parse_entry_key(key)
		labels[key] = count[trigger] > 1 and (trigger .. " (" .. group .. "/" .. section .. ")") or trigger
	end
	return labels
end

--- « Ne plus jamais corriger « … » » on the last correction, then « Mots jamais
--- corrigés », each entry turned off with the row that turns it back on.
--- @param opts table { t, settings = language_conflicts.resolve result,
---   last = { key, trigger } of the last bundled entry fired or nil,
---   set_disabled = function(key, disabled) }
--- Each row appears only when it has something to act on: the command once a
--- bundled correction fired that is not already off, the list once an entry is
--- off. A row with nothing to say would be a fixed-label row, which the
--- manifest owns.
--- @return table rows Zero to two rows.
function M.disabled_entries_rows(opts)
	if type(opts.set_disabled) ~= "function" then error("The disabled entries need their set_disabled port.") end
	local t, settings, last = opts.t, opts.settings, opts.last
	local rows = {}
	if type(last) == "table" and not settings.disabled_set[last.key] then
		rows[#rows + 1] = { label = fill(t("menu.hotstrings.disable_last_entry"), last.trigger),
			action = function() return opts.set_disabled(last.key, true) end }
	end
	if #settings.disabled > 0 then
		local items = {}
		local labels = M.disabled_labels(settings.disabled)
		for _, key in ipairs(settings.disabled) do
			items[#items + 1] = { label = fill(t("menu.hotstrings.disabled_entry_enable"), labels[key]),
				action = function() return opts.set_disabled(key, false) end }
		end
		rows[#rows + 1] = { label = string.format("%s (%d)", t("menu.hotstrings.disabled_entries"), #settings.disabled),
			items = items }
	end
	return rows
end

--- « Mots jamais corrigés » for the hotstring settings window (its
--- disabled_entries state field): the page draws it without translating.
--- @param t function Translation lookup.
--- @param settings table language_conflicts.resolve result.
--- @return table { title, none, entries = { { key, label } } }
function M.disabled_entries_view(t, settings)
	local labels = M.disabled_labels(settings.disabled)
	local entries = {}
	for _, key in ipairs(settings.disabled) do
		entries[#entries + 1] = { key = key, label = fill(t("menu.hotstrings.disabled_entry_enable"), labels[key]) }
	end
	return { title = t("menu.hotstrings.disabled_entries"), none = t("menu.hotstrings.disabled_entries_none"),
		entries = entries }
end

return M
