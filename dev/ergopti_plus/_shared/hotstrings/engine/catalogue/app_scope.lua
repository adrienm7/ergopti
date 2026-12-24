--- _shared/hotstrings/engine/catalogue/app_scope.lua

--- ==============================================================================
--- MODULE: Hotstring Application Scope (Shared)
--- DESCRIPTION:
--- Which hotstrings run in the application in front. Two lists decide:
--- hotstrings.disabled_apps (nothing fires) and hotstrings.personal_only_apps
--- (the user's own hotstrings fire, everything the program ships or a pack brings
--- stays quiet), for a terminal, a code editor or a spreadsheet.
--- macOS and Linux run this module; Windows runs its twin in
--- hotstrings/engine/catalogue/app_scope.ahk, and the three replay
--- _shared/tests/corpus/hotstrings/app_scope_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. Personal means written by the user: their hotstring files, the values of
---    personal_info.toml (tags and prefixes, which are the only private entries)
---    and their own code rules. An extension or language pack, the built-in dates
---    and the repeat key are not, even when the user changed a pack's settings.
--- 2. Asked of each candidate, not of the winner: a silenced pack entry leaves its
---    place to a personal one with the same ending.
--- 3. An application in both lists runs nothing: the stricter list wins.
--- 4. The dictionary keeps its own list (hotstrings.dictionary.disabled_apps).
--- ==============================================================================

local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")
local NamedTags = require("hotstrings.engine.personal_info.tags")

local M = {}

--- Every hotstring runs.
M.ALL = "all"
--- Only the user's own hotstrings run.
M.PERSONAL = "personal"
--- No hotstring runs.
M.NONE = "none"

-- The groups the user's main hotstring file loads as: « personal » at boot,
-- « custom » after a save in the macOS editor, and the file's own stem on Linux.
local MAIN_GROUPS = { personal = true, custom = true, personal_hotstrings = true }
-- The group prefix of the additional files adopted before their identity existed.
local EXTRA_PREFIX = "personal_ext_"

--- The scope of an application.
--- @param disabled table|nil hotstrings.disabled_apps.
--- @param personal_only table|nil hotstrings.personal_only_apps.
--- @param platform string "windows", "macos" or "linux".
--- @param app string|nil The application in front.
--- @return string M.ALL, M.PERSONAL or M.NONE
function M.scope(disabled, personal_only, platform, app)
	local app_listed = require("layouts.engine.emulation.game_chat").app_listed
	if app_listed(disabled, platform, app) then return M.NONE end
	if app_listed(personal_only, platform, app) then return M.PERSONAL end
	return M.ALL
end

--- Whether a hotstring runs in a scope.
--- @param scope string
--- @param personal boolean Whether the hotstring is the user's own.
--- @return boolean
function M.runs(scope, personal)
	return scope == M.ALL or (scope == M.PERSONAL and personal == true)
end

--- Whether a group holds the user's own hotstrings.
--- @param group string|nil
--- @return boolean
function M.is_personal_group(group)
	if type(group) ~= "string" then return false end
	return MAIN_GROUPS[group] == true or group:sub(1, #EXTRA_PREFIX) == EXTRA_PREFIX
		or PersonalFiles.components(group) ~= nil
end

--- Whether a loaded entry is the user's own.
--- @param mapping table { group, personal_source, is_private }
--- @return boolean
function M.is_personal(mapping)
	return mapping.personal_source ~= nil or mapping.is_private == true or M.is_personal_group(mapping.group)
end

--- Whether a built-in dynamic rule types the user's own data. The dates do not.
--- @param section string|nil The rule's section.
--- @return boolean
function M.is_personal_rule(section)
	return section == NamedTags.SECTION
end

return M
