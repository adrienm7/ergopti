--- _shared/hotstrings/engine/language_conflicts.lua

--- ==============================================================================
--- MODULE: Hotstring Language Conflicts (Shared)
--- DESCRIPTION:
--- « Je tape aussi en » and « Ne plus jamais corriger ce mot » (maintainer
--- decisions of 2026-12-04). A bundled entry carries `conflicts = ["en", …]`,
--- the languages in which a word fires it (tools/build/generators/tag-hotstring-conflicts.cjs).
--- The user lists the languages they also type (hotstrings.typed_languages),
--- globally and per application (hotstrings.typed_languages_apps), and an entry
--- whose tag meets the list in force never fires nor previews, unless the words
--- before it show another language (matcher/sentence_language.lua). Single entries
--- the user turned off (hotstrings.disabled_entries, "<group>/<section>/<trigger>")
--- are not loaded at all.
--- macOS and Linux run this module; Windows runs its twin in
--- hotstrings/engine/catalogue/language_conflicts.ahk, and both replay
--- _shared/tests/corpus/hotstrings/language_conflicts_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. Match time, not load time, for the languages: the list follows the
---    application in front, so every tagged entry stays registered and the
---    matcher asks M.blocked(mapping.conflicts, blocked) of each candidate. An
---    untagged entry (all but about 200) costs one nil test; `blocked` is nil
---    whenever no language is typed, so the default costs nothing more.
--- 2. Load time for disabled entries: a choice is rare and lasting, so the
---    loader skips the entry and every variant it would register.
--- 3. One rule for application identities: the game keys' (exact bundle
---    identifier on macOS, case-insensitive executable or WM class elsewhere).
--- ==============================================================================

local ManifestData = require("settings.engine.features.manifest_data")
local ConfigKeys = require("settings.engine.keys")
local GameKeys = require("layouts.engine.emulation.game_keys")
local TableUtil = require("core.text.engine.table_util")

local M = {}

local KEY = ConfigKeys.KEY
local LEAF = ConfigKeys.LEAF

-- The languages a tag can name, in the manifest's order: its enum is the one source.
local LANGUAGES = nil
for _, entry in ipairs(ManifestData.features) do
	if entry.path == KEY.HOTSTRINGS_TYPED_LANGUAGES then LANGUAGES = entry.enum_values end
end
if type(LANGUAGES) ~= "table" or #LANGUAGES == 0 then error("The manifest declares no hotstrings.typed_languages languages.") end
M.LANGUAGES = LANGUAGES

local KNOWN = {}
for _, code in ipairs(LANGUAGES) do KNOWN[code] = true end

-- The separator of a disabled entry's key; a group or section id never holds it.
local SEP = "/"





-- ===============================
-- ===============================
-- ======= 1/ Value checks =======
-- ===============================
-- ===============================

--- Whether a value is a language code a tag can name.
--- @param value any
--- @return boolean
function M.is_language(value)
	return type(value) == "string" and KNOWN[value] == true
end

--- Whether a value is a list of distinct language codes.
--- @param value any
--- @return boolean valid
--- @return string|nil detail Why it is refused.
function M.valid_languages(value)
	if type(value) ~= "table" then return false, "the value is not a list" end
	local seen = {}
	if TableUtil.count(value) ~= #value then return false, "the value is not a list" end
	for _, code in ipairs(value) do
		if not M.is_language(code) then return false, "the list holds something other than a language code" end
		if seen[code] then return false, "the list names a language twice" end
		seen[code] = true
	end
	return true
end

--- A sorted copy of a valid language list.
--- @param list table
--- @return table
function M.sorted(list)
	local copy = {}
	for _, code in ipairs(list) do copy[#copy + 1] = code end
	table.sort(copy)
	return copy
end

--- Splits a bundled entry's tag into its known codes and the unknown ones.
--- The CI gate refuses an unknown code, so one here is a hand edit: the loader
--- logs it and keeps the known codes.
--- @param conflicts any The entry's `conflicts` value.
--- @return table|nil known Codes to keep, nil when none.
--- @return table unknown Codes refused.
function M.check_tag(conflicts)
	local unknown = {}
	if conflicts == nil then return nil, unknown end
	if type(conflicts) ~= "table" then return nil, { tostring(conflicts) } end
	local known = {}
	for _, code in ipairs(conflicts) do
		if M.is_language(code) then known[#known + 1] = code else unknown[#unknown + 1] = tostring(code) end
	end
	if #known == 0 then return nil, unknown end
	return known, unknown
end

--- The key of one bundled entry in hotstrings.disabled_entries.
--- @param group string The group id (french_autocorrection).
--- @param section string The section id (accents).
--- @param trigger string The trigger as written in the catalogue.
--- @return string
function M.entry_key(group, section, trigger)
	if type(group) ~= "string" or group == "" or group:find(SEP, 1, true) then error("A disabled entry needs a group id.") end
	if type(section) ~= "string" or section == "" or section:find(SEP, 1, true) then error("A disabled entry needs a section id.") end
	if type(trigger) ~= "string" or trigger == "" then error("A disabled entry needs a trigger.") end
	return group .. SEP .. section .. SEP .. trigger
end

--- The last correction the menu offers to turn off: a fired bundled entry, by
--- the ids its key is made of. A personal or extension-pack group, whose id the
--- key cannot hold, is never offered: the user edits their own file.
--- @param group any The fired mapping's group id.
--- @param section any Its section id.
--- @param trigger any Its trigger as written in the catalogue.
--- @return table|nil { key, trigger }
function M.fired_entry(group, section, trigger)
	if type(group) ~= "string" or not group:match("^[a-z0-9_]+$") then return nil end
	if type(section) ~= "string" or not section:match("^[a-z0-9_]+$") then return nil end
	if type(trigger) ~= "string" or trigger == "" then return nil end
	return { key = group .. SEP .. section .. SEP .. trigger, trigger = trigger }
end

--- Reads an entry key back.
--- @param key any
--- @return string|nil group nil for a malformed key.
--- @return string|nil section
--- @return string|nil trigger
function M.parse_entry_key(key)
	if type(key) ~= "string" then return nil end
	local group, section, trigger = key:match("^([a-z0-9_]+)/([a-z0-9_]+)/(.+)$")
	return group, section, trigger
end





-- ===========================
-- ===========================
-- ======= 2/ Settings =======
-- ===========================
-- ===========================

--- Resolves the three settings of one parsed configuration, without effects.
--- @param config table Parsed config.toml.
--- @param default_for function (path) -> the manifest default.
--- @param report function|nil (segments, detail) Called for an outdated leaf.
--- @return table settings { languages = list, apps = key -> list, disabled = list, disabled_set = key -> true }
function M.resolve(config, default_for, report)
	if type(config) ~= "table" then error("The typed languages need a parsed configuration.") end
	if type(default_for) ~= "function" then error("The typed languages need the manifest defaults.") end
	local section = type(config.hotstrings) == "table" and config.hotstrings or {}

	local languages = section[LEAF.TYPED_LANGUAGES]
	if languages ~= nil then
		local valid, detail = M.valid_languages(languages)
		if not valid then
			if report then report({ "hotstrings", LEAF.TYPED_LANGUAGES }, detail) end
			languages = nil
		end
	end
	languages = M.sorted(languages or default_for(KEY.HOTSTRINGS_TYPED_LANGUAGES))

	local apps = section[LEAF.TYPED_LANGUAGES_APPS]
	if apps ~= nil then
		local valid, unquoted = type(apps) == "table", false
		if valid then
			for app, list in pairs(apps) do
				if type(app) ~= "string" or app == "" or not M.valid_languages(list) then
					valid = false
					-- macOS 1.1.3 and earlier wrote each bundle identifier bare: `com.apple.Safari = ["en"]` is a
					-- dotted key, read back as nested tables (fixed in 1.1.4, field log 2026-12-16 on 1.2.0).
					if type(list) == "table" and #list == 0 and next(list) ~= nil then unquoted = true end
				end
			end
		end
		if not valid then
			if report then
				report({ "hotstrings", LEAF.TYPED_LANGUAGES_APPS }, unquoted
					and ("an application identifier was saved without quotes by version 1.1.3 or earlier, so it reads as"
						.. " nested tables; accept the cleanup, then choose each application's languages again in the"
						.. " Hotstrings menu")
					or "the table holds something other than an application and its languages")
			end
			apps = nil
		end
	end
	local apps_copy = {}
	for app, list in pairs(apps or default_for(KEY.HOTSTRINGS_TYPED_LANGUAGES_APPS)) do apps_copy[app] = M.sorted(list) end

	local disabled = section[LEAF.DISABLED_ENTRIES]
	if disabled ~= nil then
		local valid = type(disabled) == "table"
		if valid then
			for _, key in ipairs(disabled) do
				if M.parse_entry_key(key) == nil then valid = false end
			end
		end
		if not valid then
			if report then report({ "hotstrings", LEAF.DISABLED_ENTRIES }, "the list holds something other than group/section/trigger") end
			disabled = nil
		end
	end
	local disabled_list, disabled_set = {}, {}
	for _, key in ipairs(disabled or default_for(KEY.HOTSTRINGS_DISABLED_ENTRIES)) do
		if not disabled_set[key] then
			disabled_set[key] = true
			disabled_list[#disabled_list + 1] = key
		end
	end
	table.sort(disabled_list)
	return { languages = languages, apps = apps_copy, disabled = disabled_list, disabled_set = disabled_set }
end

--- The stored entry of an application, whatever case it was written in on an
--- OS whose identities ignore case.
local function stored_entry(settings, platform, key)
	if settings.apps[key] ~= nil then return key, settings.apps[key] end
	if platform == "macos" then return nil, nil end
	for app, list in pairs(settings.apps) do
		if app:lower() == key then return app, list end
	end
	return nil, nil
end

--- The languages in force for an application.
--- @param settings table M.resolve's result.
--- @param platform string "windows", "macos" or "linux".
--- @param app string|nil The application's identity.
--- @return table languages Sorted codes.
--- @return boolean overridden True when the application has its own list.
function M.languages_for(settings, platform, app)
	local key = GameKeys.app_key(platform, app)
	if key ~= nil then
		local _, list = stored_entry(settings, platform, key)
		if list ~= nil then return list, true end
	end
	return settings.languages, false
end

--- The set a matcher tests tags against; nil when no language is typed.
--- @param languages table Codes.
--- @return table|nil
function M.blocked_set(languages)
	if type(languages) ~= "table" or #languages == 0 then return nil end
	local set = {}
	for _, code in ipairs(languages) do set[code] = true end
	return set
end

--- Whether an entry is out for the languages in force. This is the hot-path
--- test: an untagged entry or an empty list answers on the first comparison.
--- @param conflicts table|nil The entry's checked tag.
--- @param blocked table|nil M.blocked_set's result.
--- @return boolean
function M.blocked(conflicts, blocked)
	if conflicts == nil or blocked == nil then return false end
	for i = 1, #conflicts do
		if blocked[conflicts[i]] then return true end
	end
	return false
end

--- Whether a bundled entry is turned off.
--- @param settings table M.resolve's result.
--- @param group string
--- @param section string
--- @param trigger string
--- @return boolean
function M.is_disabled(settings, group, section, trigger)
	if next(settings.disabled_set) == nil then return false end
	return settings.disabled_set[group .. SEP .. section .. SEP .. trigger] == true
end





-- =================================
-- =================================
-- ======= 3/ Menu decisions =======
-- =================================
-- =================================

--- A language list with one code switched.
--- @param list table Sorted codes.
--- @param code string The code clicked.
--- @return table A new sorted list.
function M.toggled(list, code)
	if not M.is_language(code) then error("Not a typed language: " .. tostring(code)) end
	local result, found = {}, false
	for _, value in ipairs(list) do
		if value == code then found = true else result[#result + 1] = value end
	end
	if not found then result[#result + 1] = code end
	table.sort(result)
	return result
end

--- The application table after an application's list changes.
--- @param settings table M.resolve's result.
--- @param platform string
--- @param app string The application's identity.
--- @param list table|nil Its own languages; nil to follow the global list again.
--- @return table apps A new table.
function M.apps_with(settings, platform, app, list)
	local key = GameKeys.app_key(platform, app)
	if key == nil then error("An application identity is required to set its typed languages.") end
	if list ~= nil and not M.valid_languages(list) then error("Not a list of typed languages.") end
	local stored = stored_entry(settings, platform, key)
	local apps = {}
	for name, value in pairs(settings.apps) do
		if name ~= stored then apps[name] = value end
	end
	if list ~= nil then apps[key] = M.sorted(list) end
	return apps
end

--- The disabled list after one entry is turned off or back on.
--- @param settings table M.resolve's result.
--- @param key string M.entry_key's result.
--- @param disabled boolean True to turn it off.
--- @return table A new sorted list.
function M.disabled_with(settings, key, disabled)
	if M.parse_entry_key(key) == nil then error("Not a disabled-entry key: " .. tostring(key)) end
	local result = {}
	for _, value in ipairs(settings.disabled) do
		if value ~= key then result[#result + 1] = value end
	end
	if disabled then result[#result + 1] = key end
	table.sort(result)
	return result
end

return M
