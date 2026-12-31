--- common/hotstrings/engine/languages.lua

--- ==============================================================================
--- MODULE: Hotstring Language Packs (Shared)
--- DESCRIPTION:
--- The rules that turn common/hotstrings/data/catalogue/_index.toml [languages] into
--- the language packs both Lua drivers load and draw, and the default each
--- bundled section ships with.
---
--- WHY THIS IS SHARED AND PURE:
--- Hotstrings written for one natural language live in a sub-folder named after
--- it (french/autocorrection.toml) and load as their own group, "<folder>_<stem>".
--- That id is what config.toml, the feature manifest and the menu key on, so the
--- two Lua drivers must derive it identically. Parsing is left to each driver's
--- TOML reader; this module only interprets the already-decoded table, so it has
--- no I/O and no Hammerspoon dependency.
---
--- WHY DEFAULTS COME FROM THE MANIFEST:
--- Every bundled section ships disabled and the user opts in. The feature
--- manifest is the one place that says so; a driver that answered "enabled" for
--- a section it had never seen persisted would silently turn on the whole corpus.
--- ==============================================================================

local M = {}




-- ==================================
-- ==================================
-- ======= 1/ Language packs ========
-- ==================================
-- ==================================

--- The group id of one language pack's category file.
--- @param language string Folder name, e.g. "french".
--- @param stem string File stem, e.g. "autocorrection".
--- @return string
function M.group_id(language, stem)
	return language .. "_" .. stem
end

--- Interprets a decoded _index.toml into ordered language packs.
---
--- A declared language with no locale or no categories is a broken index and
--- raises: silently dropping it would hide a whole language from the menu.
--- @param index table The decoded index (root table with an optional `languages`).
--- @return table Array of { id, locale, categories = { stem, … } }.
function M.packs(index)
	if type(index) ~= "table" then
		error("[hotstrings.engine.languages] the hotstring index is not a table")
	end
	local languages = index.languages
	if languages == nil then return {} end
	if type(languages) ~= "table" or type(languages.order) ~= "table" then
		error("[hotstrings.engine.languages] [languages] must declare an `order` array")
	end
	local result = {}
	for _, id in ipairs(languages.order) do
		local pack = languages[id]
		if type(pack) ~= "table" or type(pack.locale) ~= "string" or pack.locale == ""
			or type(pack.categories_order) ~= "table" or #pack.categories_order == 0
		then
			error(string.format(
				"[hotstrings.engine.languages] language '%s' needs a locale and a categories_order", tostring(id)))
		end
		local categories = {}
		for _, stem in ipairs(pack.categories_order) do categories[#categories + 1] = stem end
		result[#result + 1] = { id = id, locale = pack.locale, categories = categories }
	end
	return result
end

--- Every language group id, as a set.
--- @param packs table Result of M.packs().
--- @return table<string, table> group id → { language, stem, locale }.
function M.groups(packs)
	local set = {}
	for _, pack in ipairs(packs or {}) do
		for _, stem in ipairs(pack.categories) do
			set[M.group_id(pack.id, stem)] = { language = pack.id, stem = stem, locale = pack.locale }
		end
	end
	return set
end

--- The menu label of one language pack: its locale's flag, then its native name.
---
--- Both come from the generated locale table (itself built from
--- common/core/i18n/data/locale_names.json), so the language submenus and the language
--- selector cannot show two different flags for one locale. A locale the table
--- lacks is a broken index and raises rather than rendering a raw code.
--- @param locale string Locale code, e.g. "fr".
--- @param locale_table table The driver's _generated.locale_table rows.
--- @param variants table|nil Its _generated.locale_variants rows, as M.name.
--- @return string E.g. "🇫🇷 Français".
function M.label(locale, locale_table, variants)
	for _, rows in ipairs({ locale_table or {}, variants or {} }) do
		for _, row in ipairs(rows) do
			if row.code == locale then
				if type(row.flag) ~= "string" or row.flag == "" or type(row.name) ~= "string" then
					error(string.format("[hotstrings.engine.languages] locale '%s' has no flag or name", tostring(locale)))
				end
				return row.flag .. " " .. row.name
			end
		end
	end
	error(string.format("[hotstrings.engine.languages] language pack names unknown locale '%s'", tostring(locale)))
end

--- The native name of one language, without its flag (« Je tape aussi en »
--- names it inside a sentence).
--- @param locale string Locale code, e.g. "en".
--- @param locale_table table The driver's _generated.locale_table rows.
--- @param variants table|nil Its _generated.locale_variants rows, where the user says how
---   they write (« Français (Canada) »).
--- @return string E.g. "English".
function M.name(locale, locale_table, variants)
	for _, rows in ipairs({ locale_table or {}, variants or {} }) do
		for _, row in ipairs(rows) do
			if row.code == locale then
				if type(row.name) ~= "string" or row.name == "" then
					error(string.format("[hotstrings.engine.languages] locale '%s' has no name", tostring(locale)))
				end
				return row.name
			end
		end
	end
	error(string.format("[hotstrings.engine.languages] the locale table names no language '%s'", tostring(locale)))
end





-- ===================================
-- ===================================
-- ======= 2/ Section defaults =======
-- ===================================
-- ===================================

--- Removes underscores so the file-stem and manifest spellings of one category
--- compare equal ("distancesreduction" and "distances_reduction").
--- @param id string
--- @return string
local function flatten(id)
	return (tostring(id):gsub("_", ""))
end

--- The manifest feature row declaring one bundled section.
---
--- The one matcher between a runtime group and the manifest's category
--- spelling. Answers nil when the manifest has no row for it: personal and
--- extension packs are user-owned and carry none.
--- @param features table The generated manifest's `features` array.
--- @param group string Hotstring group (file stem or language group id).
--- @param section string Section name.
--- @return table|nil entry The generated feature row, never copied.
function M.section_feature(features, group, section)
	local wanted = flatten(group)
	for _, entry in ipairs(features or {}) do
		local category = type(entry.section) == "string" and entry.section:match("^hotstrings%.(.+)$") or nil
		if category and entry.id == section and flatten(category) == wanted and type(entry.default) == "table" then
			return entry
		end
	end
	return nil
end

--- The manifest's shipped `enabled` for one bundled section.
---
--- Answers nil when the manifest has no row for it — personal and extension
--- packs are user-owned and carry no manifest row, so the caller decides what an
--- undeclared section means rather than this module guessing.
--- @param features table The generated manifest's `features` array.
--- @param group string Hotstring group (file stem or language group id).
--- @param section string Section name.
--- @return boolean|nil
function M.section_default(features, group, section)
	local entry = M.section_feature(features, group, section)
	if entry and type(entry.default.enabled) == "boolean" then return entry.default.enabled end
	return nil
end

--- The manifest group whose rows describe the user's own files, not a
--- built-in section: they carry no built-in delay.
M.PERSONAL_GROUP = "personal"

--- The delay one built-in section declares: its manifest row's default
--- `time_activation_seconds`, which every driver waits when the user set none
--- (the maintainer's decision of 3 November 2026). Answers nil for a section
--- whose row declares no delay, for a section with no row and for the personal
--- rows, so the caller falls through to the category file and the base.
--- The AutoHotkey twin is HotstringsSectionDefaultDelay
--- (common/hotstrings/data/catalogue/scope_overrides.ahk); both replay
--- common/tests/corpus/hotstrings/section_default_delay.cases.json.
--- @param features table The generated manifest's `features` array.
--- @param group string Hotstring group (file stem or language group id).
--- @param section string|nil Section name; nil asks for the category, which declares none.
--- @return number|nil seconds
function M.section_default_delay(features, group, section)
	if type(group) ~= "string" or type(section) ~= "string" or section == "" then return nil end
	if flatten(group) == M.PERSONAL_GROUP then return nil end
	local entry = M.section_feature(features, group, section)
	local seconds = entry and entry.default.time_activation_seconds
	if seconds == nil then return nil end
	assert(type(seconds) == "number" and seconds == seconds and seconds >= 0 and seconds < math.huge,
		"the manifest declares an invalid delay for " .. tostring(entry.path))
	return seconds
end

--- Whether a section carries a persisted choice rather than an inert module marker.
--- A module placeholder is owned by its module: no section of a catalogue is a
--- native feature of its own since the magic-key remap left (2026-11-22).
--- @param section table Reader section descriptor.
--- @return boolean
function M.section_actionable(section)
	if type(section) ~= "table" or type(section.name) ~= "string" or section.name == "-" then return false end
	return not section.is_module_placeholder
end

return M
