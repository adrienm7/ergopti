--- common/hotstrings/engine/matcher/automatic_space.lua

--- ==============================================================================
--- MODULE: Magic Key Space Rule (shared)
--- DESCRIPTION:
--- Decides whether a space follows a hotstring the magic key expanded, and what
--- the next typed character does to that space (hotstrings.magic_key_space_enabled).
--- The macOS expander and the Linux daemon call it; the AutoHotkey port replays
--- the same vectors (common/tests/corpus/hotstrings/automatic_space.cases.json), as
--- the phone keyboard does.
---
--- FEATURES & RATIONALE:
--- 1. Decided from the text alone: an expansion that ends with a space, a line
---    break, an opening sign, an apostrophe, a hyphen or a sign of an address or a
---    code gets none, because the word goes on.
--- 2. The space is the driver's, so a sign that sticks to the word takes it back,
---    and Space typed next does not add a second one.
--- 3. French leaves a space before ! ? ; : and », in Canada before : and » alone:
---    there it stays. The typography of each language says so.
--- 4. Terminals and code editors get none: the dictionary's list names them, and an
---    unknown application is taken for one of them.
--- 5. The characters are data, read once by the driver that turns the setting on.
--- ==============================================================================

local SecureApps = require("apps.engine.secure_apps")

local M = {}

--- What the next typed character does to the space.
M.KEEP      = "keep"
M.TAKE_BACK = "take_back"
M.SWALLOW   = "swallow"

local DATA_PATH = "hotstrings/data/magic_key_space.json"
local TYPOGRAPHY_PATH = "hotstrings/data/typography.json"
local CODE_APPS_PATH = "dictionary/data/excluded_apps.json"

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"
local FIRST_CODEPOINT, LAST_CODEPOINT = "^" .. CODEPOINT, CODEPOINT .. "$"

-- The lists of characters the data holds.
local SETS = { "blanks", "word_goes_on", "sticks", "no_break", "spaced_signs" }





-- ===========================
-- ===========================
-- ======= 1/ The data =======
-- ===========================
-- ===========================

--- The signs each language parts from the word before them, as its typography says.
--- @param profiles table The `languages` of the decoded typography.json.
--- @return table parted Language code -> set of signs.
local function parted_signs(profiles)
	if type(profiles) ~= "table" or next(profiles) == nil then
		error("automatic_space: the typography of the languages is missing", 3)
	end
	local parted = {}
	for language, profile in pairs(profiles) do
		if type(profile) ~= "table" or type(profile.sign_spaces) ~= "table" or type(profile.quote_space) ~= "string"
			or type(profile.quote_close) ~= "string" then
			error("automatic_space: the typography of " .. tostring(language) .. " is malformed", 3)
		end
		parted[language] = {}
		for sign in pairs(profile.sign_spaces) do parted[language][sign] = true end
		if profile.quote_space ~= "" then parted[language][profile.quote_close] = true end
	end
	return parted
end

--- Validates the decoded magic_key_space.json and indexes its characters.
--- @param data table Decoded common/hotstrings/data/magic_key_space.json.
--- @param profiles table The `languages` of the decoded common/hotstrings/data/typography.json.
--- @param is_code_app function (identity) -> boolean: a terminal or a code editor.
--- @return table rules
function M.new(data, profiles, is_code_app)
	if type(data) ~= "table" then error("automatic_space: the shared data is missing", 2) end
	if type(is_code_app) ~= "function" then error("automatic_space: the code applications are missing", 2) end
	local rules = { is_code_app = is_code_app, parted = parted_signs(profiles) }
	for _, name in ipairs({ "space", "quote" }) do
		if type(data[name]) ~= "string" or data[name]:match(FIRST_CODEPOINT .. "$") == nil then
			error("automatic_space: " .. name .. " must be one character", 2)
		end
		rules[name] = data[name]
	end
	for _, name in ipairs(SETS) do
		if type(data[name]) ~= "string" or data[name] == "" then
			error("automatic_space: " .. name .. " must list characters", 2)
		end
		rules[name] = {}
		for char in data[name]:gmatch(CODEPOINT) do rules[name][char] = true end
	end
	return setmetatable(rules, { __index = M })
end

--- Reads the shipped characters and applications.
--- @param read_json function (path below common/) -> decoded document.
--- @param platform string "macos" or "linux".
--- @return table rules
function M.open(read_json, platform)
	return M.new(read_json(DATA_PATH), read_json(TYPOGRAPHY_PATH).languages, SecureApps.matcher(read_json(CODE_APPS_PATH), platform))
end





-- ===========================
-- ===========================
-- ======= 2/ The rule =======
-- ===========================
-- ===========================

--- Whether a space follows this expansion.
--- @param text string What the expansion typed.
--- @param application string|nil The application in front, nil when unknown.
--- @return boolean
function M:follows(text, application)
	if type(text) ~= "string" then error("automatic_space: the expansion must be a string", 2) end
	local last = text:match(LAST_CODEPOINT)
	if last == nil or self.blanks[last] or self.word_goes_on[last] then return false end
	return type(application) == "string" and application ~= "" and not self.is_code_app(application)
end

--- What the character typed right after the space does to it.
--- @param char string What the key typed, more than one character for a sign that
---   brings its no-break space.
--- @param before string The line up to the space, as far as it is known.
--- @param language string hotstrings.typography.language.
--- @return string effect KEEP, TAKE_BACK or SWALLOW.
function M:next(char, before, language)
	if type(char) ~= "string" then error("automatic_space: the typed character must be a string", 2) end
	if char == self.space then return M.SWALLOW end
	if char == self.quote then
		local _, quotes = before:gsub(self.quote, "")
		return quotes % 2 == 1 and M.TAKE_BACK or M.KEEP
	end
	local first = char:match(FIRST_CODEPOINT)
	if first ~= nil and self.no_break[first] then return M.TAKE_BACK end
	if self.sticks[char] or (self.spaced_signs[char] and not self.parted[language][char]) then return M.TAKE_BACK end
	return M.KEEP
end

return M
