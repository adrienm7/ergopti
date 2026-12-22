--- hotstrings/engine/catalogue/language_settings.lua

--- ==============================================================================
--- MODULE: Hotstring Language Settings (Linux)
--- DESCRIPTION:
--- The Linux owner of « Je tape aussi en » and « Ne plus jamais corriger ce
--- mot » (_shared/hotstrings/engine/language_conflicts.lua holds the rules):
--- reads and writes hotstrings.typed_languages, typed_languages_apps and
--- disabled_entries in config.toml, and tells the shared matcher which
--- languages are blocked for the application in front (follow_focus, called by
--- the daemon's focus callback, so a switch costs no reload). Also owns
--- hotstrings.disabled_apps, the applications where no hotstring fires
--- (M.app_disabled, read by the daemon's character path with game mode), and
--- hotstrings.personal_only_apps, where only the user's own do (M.personal_only).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Manifest = require("menu.engine.manifest_reader")
local Paths = require("settings.engine.paths")
local Writer = require("core.text.engine.toml_codec.writer")
local Codec = require("core.text.engine.toml_codec")
local TableUtil = require("core.text.engine.table_util")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Conflicts = require("hotstrings.engine.language_conflicts")
local AppScope = require("hotstrings.engine.catalogue.app_scope")
local KEY = require("settings.engine.keys").KEY
local LEAF = require("settings.engine.keys").LEAF

local LOG = "hotstrings.language_settings"

local _settings = nil
local _front = nil
local _personal_only = false
-- The last bundled entry fired ({ key, trigger }), which the menu offers to turn off.
local _last = nil

--- Resolves the three leaves of a decoded configuration.
--- Whether a value is a list of application identities.
local function valid_apps(value)
	if type(value) ~= "table" then return false end
	if TableUtil.count(value) ~= #value then return false end
	for _, app in ipairs(value) do
		if type(app) ~= "string" or app == "" then return false end
	end
	return true
end

local function resolve_settings(document, mark)
	local section = ConfigOutdated.settings_table(document.hotstrings, { "hotstrings" }, Logger) or {}
	local reported = {}
	local settings = Conflicts.resolve({ hotstrings = section }, Manifest.default_for, function(segments, detail)
		reported[segments[2]] = true
		ConfigOutdated.report(segments, detail, Logger)
	end)
	-- The two application lists, beside the language leaves: one reader of the section.
	local function app_list(leaf, key)
		local apps = section[leaf]
		if apps ~= nil and not valid_apps(apps) then
			reported[leaf] = true
			ConfigOutdated.report({ "hotstrings", leaf }, "the value is not a list of applications", Logger)
			apps = nil
		end
		local copy = {}
		for index, app in ipairs(apps or Manifest.default_for(key)) do copy[index] = app end
		return copy
	end
	settings.disabled_apps = app_list(LEAF.DISABLED_APPS, KEY.HOTSTRINGS_DISABLED_APPS)
	settings.personal_only_apps = app_list(LEAF.PERSONAL_ONLY_APPS, KEY.HOTSTRINGS_PERSONAL_ONLY_APPS)
	if mark then
		for _, leaf in ipairs({ LEAF.TYPED_LANGUAGES, LEAF.TYPED_LANGUAGES_APPS, LEAF.DISABLED_ENTRIES, LEAF.DISABLED_APPS, LEAF.PERSONAL_ONLY_APPS }) do
			if section[leaf] ~= nil and not reported[leaf] then mark(KEY.HOTSTRINGS, leaf) end
		end
	end
	return settings
end

--- Reads config.toml once.
local function read_settings()
	local content, status, detail = Writer.read_classified(Paths.config("config.toml"))
	assert(status == "ok" or status == "absent", "hotstring language configuration is unreadable: " .. tostring(detail))
	local decoded = Codec.decode(content or "")
	assert(type(decoded) == "table", "hotstring language configuration is malformed")
	return resolve_settings(decoded), { status = status, content = content }
end

--- Marks the leaves this owner reads, for the unused-key cleanup.
function M.mark_config_reads(document, mark)
	resolve_settings(document, mark)
end

--- Tells the shared matcher what is blocked in the application in front.
local function publish_blocked()
	local settings = M.current()
	local Matcher = require("hotstrings.engine.matcher")
	Matcher.set_blocked_languages(Conflicts.blocked_set((Conflicts.languages_for(settings, "linux", _front))))
	_personal_only = AppScope.scope(settings.disabled_apps, settings.personal_only_apps, "linux", _front) == AppScope.PERSONAL
	Matcher.set_personal_only(_personal_only)
end

--- Reloads the settings from config.toml.
--- @return boolean acknowledged
function M.refresh()
	local called, value = pcall(read_settings)
	if not called then
		Logger.error(LOG, "Hotstring language configuration refresh refused: %s.", tostring(value))
		return false
	end
	_settings = value
	publish_blocked()
	return true
end

--- The settings, read once; the defaults when the file is unreadable.
--- @return table
function M.current()
	if _settings == nil and not M.refresh() then
		Logger.error(LOG, "Hotstring language configuration is unreadable; nothing is excluded until a refresh succeeds.")
		_settings = Conflicts.resolve({}, Manifest.default_for)
	end
	return _settings
end

--- Follows the application in front (WM class or app_id).
--- @param app string|nil
function M.follow_focus(app)
	_front = app
	publish_blocked()
end

--- The application last in front.
--- @return string|nil
function M.current_app()
	return _front
end

--- The applications where no hotstring fires (hotstrings.disabled_apps).
--- @return table list
function M.disabled_apps()
	return M.current().disabled_apps or {}
end

--- Whether the hotstrings are off in an application (hotstrings.disabled_apps).
--- @param app string|nil
--- @return boolean
function M.app_disabled(app)
	return require("layouts.engine.emulation.game_chat").app_listed(M.disabled_apps(), "linux", app)
end

--- The applications where only the user's own hotstrings fire (hotstrings.personal_only_apps).
--- @return table list
function M.personal_only_apps()
	return M.current().personal_only_apps or {}
end

--- Whether only the user's own hotstrings fire in the application in front.
--- @return boolean
function M.personal_only()
	return _personal_only
end

--- Whether a bundled entry is turned off.
function M.is_disabled(group, section, trigger)
	return Conflicts.is_disabled(M.current(), group, section, trigger)
end

--- Writes one leaf, then publishes the runtime settings.
local function persist(path, value)
	local called, committed, detail = pcall(function()
		local _, source = read_settings()
		return Writer.batch_write(Paths.config("config.toml"), { Manifest.sparse_operation(path, value) }, nil, source)
	end)
	if not called or committed ~= true then
		Logger.error(LOG, "%s was not persisted: %s.", path, tostring(called and detail or committed))
		return false
	end
	Logger.info(LOG, "%s updated.", path)
	return M.refresh()
end

--- Switches one language of the global list.
--- @param code string
--- @return boolean committed
function M.toggle_language(code)
	if not Conflicts.is_language(code) then
		Logger.warn(LOG, "Unknown typed language '%s' refused.", tostring(code))
		return false
	end
	return persist(KEY.HOTSTRINGS_TYPED_LANGUAGES, Conflicts.toggled(M.current().languages, code))
end

--- Sets the global list.
--- @param list table Language codes.
--- @return boolean committed
function M.set_languages(list)
	local valid, detail = Conflicts.valid_languages(list)
	if not valid then
		Logger.warn(LOG, "Typed languages refused: %s.", tostring(detail))
		return false
	end
	return persist(KEY.HOTSTRINGS_TYPED_LANGUAGES, Conflicts.sorted(list))
end

--- Notes a fired expansion: the menu offers to turn off the last bundled entry.
--- @param result table The shared matcher's result (group, section, source_trigger, personal_source_id).
function M.note_fired(result)
	if result.personal_source_id ~= nil then return end
	local entry = Conflicts.fired_entry(result.group, result.section, result.source_trigger)
	if entry ~= nil then _last = entry end
end

--- The last bundled entry fired, or nil.
--- @return table|nil { key, trigger }
function M.last_entry()
	return _last
end

--- Sets an application's own list; nil follows the global list again.
--- @param app string
--- @param list table|nil
--- @return boolean committed
function M.set_app_languages(app, list)
	local ok, apps = pcall(Conflicts.apps_with, M.current(), "linux", app, list)
	if not ok then
		Logger.warn(LOG, "Typed languages refused for an application: %s.", tostring(apps))
		return false
	end
	return persist(KEY.HOTSTRINGS_TYPED_LANGUAGES_APPS, apps)
end

--- Turns one bundled entry off or back on (the caller reloads the catalogue).
--- @param key string Conflicts.entry_key's result.
--- @param disabled boolean
--- @return boolean committed
function M.set_entry_disabled(key, disabled)
	local ok, list = pcall(Conflicts.disabled_with, M.current(), key, disabled)
	if not ok then
		Logger.warn(LOG, "Disabled entry refused: %s.", tostring(list))
		return false
	end
	return persist(KEY.HOTSTRINGS_DISABLED_ENTRIES, list)
end

--- Sets the applications where no hotstring fires.
--- @param list table Application identities.
--- @return boolean committed
function M.set_disabled_apps(list)
	if not valid_apps(list) then
		Logger.warn(LOG, "Applications without hotstrings refused: not a list of applications.")
		return false
	end
	return persist(KEY.HOTSTRINGS_DISABLED_APPS, list)
end

--- Sets the applications where only the user's own hotstrings fire.
--- @param list table Application identities.
--- @return boolean committed
function M.set_personal_only_apps(list)
	if not valid_apps(list) then
		Logger.warn(LOG, "Applications with personal hotstrings only refused: not a list of applications.")
		return false
	end
	return persist(KEY.HOTSTRINGS_PERSONAL_ONLY_APPS, list)
end

--- Adopts resolved settings without reading config.toml (test seam).
--- @param settings table Conflicts.resolve's result.
function M._adopt_for_tests(settings)
	_settings = settings
	publish_blocked()
end

--- Forgets the cached settings and focus (test seam).
function M._reset_for_tests()
	_settings, _front, _last, _personal_only = nil, nil, nil, false
	require("hotstrings.engine.matcher").set_blocked_languages(nil)
	require("hotstrings.engine.matcher").set_personal_only(false)
end

return M
