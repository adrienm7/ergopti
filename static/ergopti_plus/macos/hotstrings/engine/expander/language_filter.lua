--- hotstrings/engine/expander/language_filter.lua

--- ==============================================================================
--- MODULE: Hotstring Language Filter (macOS)
--- DESCRIPTION:
--- The macOS owner of « Je tape aussi en » and « Ne plus jamais corriger ce
--- mot » (_shared/hotstrings/engine/language_conflicts.lua holds the rules).
--- It keeps the published settings, the bundle identifier in front (kept by an
--- application watcher, never read from NSWorkspace on a keystroke) and the set
--- of blocked languages for it, which M.blocks reads on every candidate through
--- expander.would_fire, the one gate firing, the preview and the cascade share.
---
--- FEATURES & RATIONALE:
--- 1. No language typed and no application list: the blocked set is nil and the
---    watcher is not running, so the default costs one nil test per candidate.
--- 2. The set is recomputed on an activation and on a settings change only.
--- 3. Disabled entries are read by the TOML loader (registry_groups.load_toml);
---    a change reloads the hotstring groups through the menu's commit.
--- ==============================================================================

local Conflicts = require("hotstrings.engine.language_conflicts")
local Manifest = require("menu.engine.manifest_reader")
local Logger = require("core.logger.engine.logger")
local PrivateLabel = require("diagnostics.engine.private_label")

local M = {}

local LOG = "hotstrings.language_filter"

local _settings = Conflicts.resolve({}, Manifest.default_for)
local _front = nil
local _blocked = nil
local _watcher = nil
-- The last bundled entry fired ({ key, trigger }), which the menu offers to turn off.
local _last = nil

--- Recomputes the blocked set for the application in front.
local function refresh()
	_blocked = Conflicts.blocked_set((Conflicts.languages_for(_settings, "macos", _front)))
end

--- Records the application now in front (watcher callback and test seam).
--- @param bundle_id string|nil
function M.set_front(bundle_id)
	_front = bundle_id
	refresh()
end

--- The bundle identifier in front, from NSWorkspace once, then from activations.
local function start_watcher()
	if _watcher or not (hs and hs.application and hs.application.watcher) then return end
	local ok, front = pcall(function()
		local app = hs.application.frontmostApplication()
		return app and app:bundleID() or nil
	end)
	if ok then _front = front end
	_watcher = hs.application.watcher.new(function(_, event, app)
		if event ~= hs.application.watcher.activated then return end
		local read, bundle = pcall(function() return app and app:bundleID() or nil end)
		M.set_front(read and bundle or nil)
	end)
	_watcher:start()
end

local function stop_watcher()
	if _watcher then _watcher:stop() end
	_watcher = nil
end

--- Publishes the settings of the menu state (keymap setters call it).
--- @param hotstrings table The [hotstrings] leaves (typed_languages, typed_languages_apps, disabled_entries).
function M.publish(hotstrings)
	_settings = Conflicts.resolve({ hotstrings = hotstrings or {} }, Manifest.default_for, function(segments, detail)
		require("settings.engine.migration.outdated").report(segments, detail)
	end)
	if next(_settings.apps) ~= nil then start_watcher() else stop_watcher() end
	refresh()
	Logger.debug(LOG, "Typed languages: %d, applications with their own: %s, disabled entries: %d.",
		#_settings.languages, next(_settings.apps) and "yes" or "no", #_settings.disabled)
end

--- The settings in force.
--- @return table
function M.settings()
	return _settings
end

--- Whether a mapping's tag is out for the application in front (hot path).
--- @param conflicts table|nil The mapping's checked tag.
--- @return boolean
function M.blocks(conflicts)
	if _blocked == nil or conflicts == nil then return false end
	return Conflicts.blocked(conflicts, _blocked)
end

--- Whether a bundled entry is turned off.
--- @return boolean
function M.is_disabled(group, section, trigger)
	return Conflicts.is_disabled(_settings, group, section, trigger)
end

--- Notes a fired mapping: the tray's « Ne plus jamais corriger « … » » acts on
--- the last bundled entry. The user's own groups are never offered.
--- @param m table The mapping that fired (group, section, source_trigger).
function M.note_fired(m)
	if m.source_trigger == nil then return end
	if require("hotstrings.engine.catalogue.personal_hotstrings").is_personal_group(m.group) then return end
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
