--- hotstrings/engine/expander/language_filter.lua

--- ==============================================================================
--- MODULE: Hotstring Language Filter (macOS)
--- DESCRIPTION:
--- The macOS owner of « Je tape aussi en » and « Ne plus jamais corriger ce
--- mot » (common/hotstrings/engine/language_conflicts.lua holds the rules).
--- It keeps the published settings, the bundle identifier in front (kept by an
--- application watcher, never read from NSWorkspace on a keystroke) and the set
--- of blocked languages for it, which M.blocks reads on every candidate through
--- expander.would_fire, the one gate firing, the preview and the cascade share.
--- It also owns « Applications sans hotstrings » (hotstrings.disabled_apps): no
--- hotstring fires while a listed application is in front (M.runs,
--- the shared rule of game_chat.lua app_listed); a game in game mode is gated
--- earlier, by the keymap tap (hotstrings/engine/expander/game_chat_mode.lua).
--- In hotstrings.personal_only_apps only the user's own hotstrings fire
--- (common/hotstrings/engine/catalogue/app_scope.lua). Mappings ask M.silences; the sources
--- that are no mapping (dates, @-tags, repeat key, typography) ask M.runs.
---
--- FEATURES & RATIONALE:
--- 1. No language typed and no application list: the blocked set is nil and the
---    watcher is not running, so the default costs one nil test per candidate.
--- 2. The set and the per-application switch are recomputed on an activation
---    and on a settings change only.
--- 3. Disabled entries are read by the TOML loader (registry_groups.load_toml);
---    a change reloads the hotstring groups through the menu's commit.
--- ==============================================================================

local Conflicts = require("hotstrings.engine.language_conflicts")
local AppScope = require("hotstrings.engine.catalogue.app_scope")
local SentenceLanguage = require("hotstrings.engine.matcher.sentence_language")
local KEY = require("settings._generated.keys").KEY
local LEAF = require("settings._generated.keys").LEAF
local Manifest = require("menu.engine.manifest_reader")
local Logger = require("core.logger.engine.logger")
local PrivateLabel = require("diagnostics.engine.private_label")

local M = {}

local LOG = "hotstrings.language_filter"

-- Resolved on first use, not at require: a module that only loads the
-- expander must not read the features manifest as a side effect.
local _settings = nil
local _front = nil
local _blocked = nil
local _watcher = nil
-- hotstrings.disabled_apps, hotstrings.personal_only_apps, and what the
-- application in front runs of them.
local _disabled_apps = {}
local _personal_only_apps = {}
local _scope = AppScope.ALL
-- The last bundled entry fired ({ key, trigger }), which the menu offers to turn off.
local _last = nil

--- The settings in force: the manifest defaults until the menu state is published.
--- @return table
local function current()
	if _settings == nil then _settings = Conflicts.resolve({}, Manifest.default_for) end
	return _settings
end

--- Recomputes the blocked set for the application in front.
local function refresh()
	_blocked = Conflicts.blocked_set((Conflicts.languages_for(current(), "macos", _front)))
	_scope = AppScope.scope(_disabled_apps, _personal_only_apps, "macos", _front)
end

--- Records the application now in front (watcher callback and test seam).
--- @param bundle_id string|nil
function M.set_front(bundle_id)
	_front = bundle_id
	refresh()
end

--- The bundle identifier in front, from NSWorkspace once, then from activations.
local function start_watcher()
	if _watcher then return end
	local FrontApplication = require("hotstrings.adapters.front_application")
	local ok, front = FrontApplication.frontmost_bundle_id()
	if ok then _front = front end
	_watcher = FrontApplication.watch(M.set_front)
end

local function stop_watcher()
	if _watcher then _watcher:stop() end
	_watcher = nil
end

--- Reads one list of applications of the published settings.
--- @param hotstrings table|nil The [hotstrings] leaves.
--- @param leaf string
--- @param key string The manifest path, for the default.
--- @return table list
local function app_list(hotstrings, leaf, key)
	local apps = type(hotstrings) == "table" and hotstrings[leaf] or nil
	if apps == nil then apps = Manifest.default_for(key) end
	if type(apps) ~= "table" then
		require("settings.engine.migration.outdated").report({ "hotstrings", leaf }, "the value is not a list of applications")
		apps = {}
	end
	local list = {}
	for _, app in ipairs(apps) do
		if type(app) == "string" and app ~= "" then list[#list + 1] = app end
	end
	return list
end

--- Publishes the settings of the menu state (keymap setters call it).
--- @param hotstrings table The [hotstrings] leaves (typed_languages, typed_languages_apps,
---   disabled_entries, disabled_apps, personal_only_apps).
function M.publish(hotstrings)
	_settings = Conflicts.resolve({ hotstrings = hotstrings or {} }, Manifest.default_for, function(segments, detail)
		require("settings.engine.migration.outdated").report(segments, detail)
	end)
	_disabled_apps = app_list(hotstrings, LEAF.DISABLED_APPS, KEY.HOTSTRINGS_DISABLED_APPS)
	_personal_only_apps = app_list(hotstrings, LEAF.PERSONAL_ONLY_APPS, KEY.HOTSTRINGS_PERSONAL_ONLY_APPS)
	if next(_settings.apps) ~= nil or #_disabled_apps > 0 or #_personal_only_apps > 0 then
		start_watcher()
	else
		stop_watcher()
	end
	refresh()
	Logger.debug(LOG, "Typed languages: %d, applications with their own: %s, disabled entries: %d, "
		.. "applications without hotstrings: %d, with personal ones only: %d.",
		#_settings.languages, next(_settings.apps) and "yes" or "no", #_settings.disabled,
		#_disabled_apps, #_personal_only_apps)
end

--- The settings in force.
--- @return table
function M.settings()
	return current()
end

--- Whether a mapping's tag is out for the application in front (hot path).
--- @param conflicts table|nil The mapping's checked tag.
--- @return boolean
function M.blocks(conflicts)
	if _blocked == nil or conflicts == nil then return false end
	return Conflicts.blocked(conflicts, _blocked)
end

--- Whether a mapping that matched is out for its languages: they are in force, and
--- the sentence before it is not in another one (matcher/sentence_language.lua).
--- @param conflicts table|nil The mapping's checked tag.
--- @param buffer string The text that ends with the trigger.
--- @param before_bytes number How many bytes of it stand before the trigger.
--- @return boolean
function M.refuses(conflicts, buffer, before_bytes)
	return M.blocks(conflicts) and not SentenceLanguage.releases(buffer:sub(1, before_bytes), conflicts)
end

--- Whether a mapping stays quiet in the application in front (hot path).
--- @param mapping table
--- @return boolean
function M.silences(mapping)
	if _scope == AppScope.ALL then return false end
	return _scope == AppScope.NONE or not AppScope.is_personal(mapping)
end

--- Whether a source that is no mapping runs in the application in front.
--- @param personal boolean Whether it types what the user wrote.
--- @return boolean
function M.runs(personal)
	return AppScope.runs(_scope, personal)
end

--- The applications of one list, a copy.
--- @param list table
--- @return table
local function copy_of(list)
	local copy = {}
	for index, app in ipairs(list) do copy[index] = app end
	return copy
end

--- The applications without hotstrings (hotstrings.disabled_apps).
--- @return table
function M.disabled_apps()
	return copy_of(_disabled_apps)
end

--- The applications with the user's own hotstrings only (hotstrings.personal_only_apps).
--- @return table
function M.personal_only_apps()
	return copy_of(_personal_only_apps)
end

--- Whether a bundled entry is turned off.
--- @return boolean
function M.is_disabled(group, section, trigger)
	return Conflicts.is_disabled(current(), group, section, trigger)
end

--- Notes a fired mapping: the tray's « Ne plus jamais corriger « … » » acts on
--- the last bundled entry. The user's own groups are never offered.
--- @param m table The mapping that fired (group, section, source_trigger).
function M.note_fired(m)
	if m.source_trigger == nil then return end
	if AppScope.is_personal_group(m.group) then return end
	local entry = Conflicts.fired_entry(m.group, m.section, m.source_trigger)
	if entry ~= nil then _last = entry end
end

--- The last bundled entry fired, or nil.
--- @return table|nil { key, trigger }
function M.last_entry()
	return _last
end

--- Forgets the last entry fired (test seam).
function M._reset_last_for_tests()
	_last = nil
end

--- An entry's tag checked against the shipped languages; an unknown code is logged.
--- @return table|nil
function M.checked_tag(conflicts, group, section)
	local known, unknown = Conflicts.check_tag(conflicts)
	if #unknown > 0 then
		Logger.error(LOG, "A hotstring of '%s/%s' names unknown conflict languages: %s.",
			PrivateLabel.mask(group), tostring(section), table.concat(unknown, ", "))
	end
	return known
end

return M
