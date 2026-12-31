--- hotstrings/ui/menu/language_rows.lua

--- ==============================================================================
--- MODULE: Hotstring Language Menu Rows (macOS)
--- DESCRIPTION:
--- The data of the hotstrings menu's hotstring_typed_languages,
--- hotstring_disabled_entries (common/hotstrings/engine/language_menu.lua
--- draws them) and hotstring_disabled_apps rows (the application picker) and
--- their writes: the menu state is saved, then published to
--- the expander (hotstrings/engine/expander/language_filter.lua). A language
--- applies at once; a disabled entry reloads the one group that holds it.
--- ==============================================================================

local Conflicts = require("hotstrings.engine.language_conflicts")
local LEAF = require("settings._generated.keys").LEAF
local LanguageMenu = require("hotstrings.engine.language_menu")
local Languages = require("hotstrings.engine.languages")
local LocaleTable = require("_generated.locale_table")
local Logger = require("core.logger.engine.logger")
local i18n = require("core.i18n.engine.i18n")

local M = {}

local LOG = "hotstrings.language_rows"

--- The native name of a language, from the generated locale table.
local function name(code) return Languages.name(code, LocaleTable) end

--- Saves one menu-state field and publishes the three settings to the expander.
--- @param ctx table Menu context (state, save_prefs, keymap, updateMenu).
--- @param field string typed_languages, typed_languages_apps or disabled_entries.
--- @param value table The new value.
--- @param after function|nil Run once published; false refuses the change.
--- @return boolean committed
local function commit(ctx, field, value, after)
	local previous = ctx.state[field]
	ctx.state[field] = value
	if ctx.save_prefs() ~= true then
		ctx.state[field] = previous
		Logger.error(LOG, "hotstrings.%s was not saved.", field)
		return false
	end
	if ctx.keymap.set_language_settings({
		[LEAF.TYPED_LANGUAGES] = ctx.state[LEAF.TYPED_LANGUAGES],
		[LEAF.TYPED_LANGUAGES_APPS] = ctx.state[LEAF.TYPED_LANGUAGES_APPS],
		[LEAF.DISABLED_ENTRIES] = ctx.state[LEAF.DISABLED_ENTRIES],
		[LEAF.DISABLED_APPS] = ctx.state.hotstrings_disabled_apps,
	}) ~= true then
		Logger.error(LOG, "hotstrings.%s was saved but not applied.", field)
		return false
	end
	if after ~= nil and after() ~= true then return false end
	Logger.info(LOG, "hotstrings.%s updated.", field)
	ctx.updateMenu()
	return true
end

--- Loads again the group that holds a disabled entry, so the change applies now.
--- @param ctx table Menu context (keymap, hotfile_paths).
--- @param key string The entry's key.
--- @return boolean committed
local function reload_group(ctx, key)
	local group = Conflicts.parse_entry_key(key)
	local path = type(ctx.hotfile_paths) == "table" and ctx.hotfile_paths[group] or nil
	-- A group this session did not load holds no entry to drop: the list is
	-- already published, and the loader skips the entry whenever the group
	-- loads. Reloading Hammerspoon here changed nothing but cost ten seconds.
	if path == nil then
		Logger.info(LOG, "Group '%s' is not loaded; its entries follow the list when it loads.", tostring(group))
		return true
	end
	if not ctx.keymap.is_group_enabled(group) then return true end
	return ctx.keymap.reload_toml(group, path) == true
end

--- « Je tape aussi en » for the application in front.
--- @param ctx table Menu context.
--- @return table rows
function M.typed_languages(ctx)
	local WindowInfo = require("platform.focus.window_info")
	local front = WindowInfo.frontmost_application()
	local app = front and front.bundle_id or nil
	local settings = require("hotstrings.engine.expander.language_filter").settings()
	return LanguageMenu.typed_languages_rows({
		t = i18n.get, settings = settings, platform = "macos",
		label = function(code) return Languages.label(code, LocaleTable) end, name = name,
		app = app, app_name = front and WindowInfo.frontmost_application_name() or nil,
		set_languages = function(list) return commit(ctx, LEAF.TYPED_LANGUAGES, list) end,
		set_app_languages = function(list)
			return commit(ctx, LEAF.TYPED_LANGUAGES_APPS, Conflicts.apps_with(settings, "macos", app, list))
		end,
	})
end

-- The menu context the rows were last built with: the hotstring settings
-- window turns an entry back on through it, as the menu row does.
local _ctx = nil

--- Turns one entry off or back on: saved, published, its group reloaded.
--- @param ctx table Menu context.
--- @param key string The entry's key.
--- @param disabled boolean
--- @return boolean committed
local function set_disabled(ctx, key, disabled)
	local settings = require("hotstrings.engine.expander.language_filter").settings()
	return commit(ctx, LEAF.DISABLED_ENTRIES, Conflicts.disabled_with(settings, key, disabled),
		function() return reload_group(ctx, key) end)
end

--- « Ne plus jamais corriger « … » » and « Mots jamais corrigés ».
--- @param ctx table Menu context.
--- @return table rows
function M.disabled_entries(ctx)
	_ctx = ctx
	local Filter = require("hotstrings.engine.expander.language_filter")
	return LanguageMenu.disabled_entries_rows({
		t = i18n.get, settings = Filter.settings(), last = Filter.last_entry(),
		set_disabled = function(key, disabled) return set_disabled(ctx, key, disabled) end,
	})
end

--- One list of applications: the picker of the metrics exclusion, a bundle
--- identifier per application, the caption counting them.
--- @param ctx table Menu context.
--- @param list table { state_key, current, none, counted }: the menu-state key, the
---   identifiers saved, the locale keys of the empty and of the counted caption.
--- @return table rows One row holding the picker.
local function application_list(ctx, list)
	local count = #list.current
	local label = count > 0
		and string.format(i18n.get(list.counted), count, count > 1 and "s" or "")
		or i18n.get(list.none)
	local items = require("apps.engine.picker").build_menu(list.current, function(chosen)
		-- The picker hands back what it shows: an identifier kept, a chosen
		-- application as its record. The setting holds bundle identifiers.
		local ids, seen = {}, {}
		for _, entry in ipairs(type(chosen) == "table" and chosen or {}) do
			local id = type(entry) == "string" and entry or (type(entry) == "table" and entry.bundleID or nil)
			if type(id) ~= "string" or id == "" then
				Logger.warn(LOG, "An application without a bundle identifier cannot be listed: %s.",
					tostring(type(entry) == "table" and entry.name or entry))
			elseif not seen[id] then
				seen[id] = true
				ids[#ids + 1] = id
			end
		end
		return commit(ctx, list.state_key, ids)
	end, i18n.get(list.none))
	return { { label = label, items = items } }
end

--- « Applications sans hotstrings » (hotstrings.disabled_apps).
--- @param ctx table Menu context.
--- @return table rows
function M.disabled_apps(ctx)
	return application_list(ctx, { state_key = "hotstrings_disabled_apps",
		current = require("hotstrings.engine.expander.language_filter").disabled_apps(),
		none = "menu.hotstrings.disabled_apps", counted = "menu.metrics.disabled_in_label" })
end

--- « Applications limitées aux hotstrings personnels » (hotstrings.personal_only_apps).
--- @param ctx table Menu context.
--- @return table rows
function M.personal_only_apps(ctx)
	return application_list(ctx, { state_key = "hotstrings_personal_only_apps",
		current = require("hotstrings.engine.expander.language_filter").personal_only_apps(),
		none = "menu.hotstrings.personal_only_apps", counted = "menu.hotstrings.personal_only_in_label" })
end

--- « Mots jamais corrigés » for the hotstring settings window.
--- @return table { title, none, entries }
function M.disabled_entries_view()
	return LanguageMenu.disabled_entries_view(i18n.get,
		require("hotstrings.engine.expander.language_filter").settings())
end

--- Turns a disabled entry back on from the hotstring settings window. A key
--- outside the list (a stale page) changes nothing.
--- @param key any The page's key.
--- @return boolean committed
function M.enable_entry(key)
	if _ctx == nil then error("The hotstrings menu was never built: no context to save through.") end
	local settings = require("hotstrings.engine.expander.language_filter").settings()
	if type(key) ~= "string" or not settings.disabled_set[key] then
		Logger.warn(LOG, "Entry to turn back on not in the list: %s.", tostring(key))
		return false
	end
	return set_disabled(_ctx, key, false)
end

return M
