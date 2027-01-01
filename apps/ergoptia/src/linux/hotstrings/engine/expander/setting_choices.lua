--- hotstrings/engine/expander/setting_choices.lua

--- ==============================================================================
--- MODULE: Setting Choices (Linux)
--- DESCRIPTION:
--- The leaves of [hotstrings] that name one answer among several, with the words
--- each accepts. hotstrings/engine/word_reset.lua owns their values, their file
--- and their scope.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Manifest = require("menu.engine.manifest_reader")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Reminder = require("hotstrings.engine.matcher.reminder")
local Answers = require("hotstrings.engine.matcher.answers.door")
local ConfigKeys = require("settings.engine.keys")
local KEY, LEAF = ConfigKeys.KEY, ConfigKeys.LEAF

local LOG = "hotstrings.word_reset"

-- Each is a runtime field of the name of its leaf.
local CHOICES = {
	{ key = LEAF.REMINDER_MODE, path = KEY.HOTSTRINGS_REMINDER_MODE, accepts = Reminder.is_mode },
	{ key = LEAF.TYPED_SUMS, path = KEY.HOTSTRINGS_TYPED_SUMS, accepts = Answers.is_mode },
	{ key = LEAF.QUICK_UNITS, path = KEY.HOTSTRINGS_QUICK_UNITS, accepts = Answers.is_mode },
	{ key = LEAF.QUICK_CURRENCIES, path = KEY.HOTSTRINGS_QUICK_CURRENCIES, accepts = Answers.is_mode },
	{ key = LEAF.QUICK_TIMES, path = KEY.HOTSTRINGS_QUICK_TIMES, accepts = Answers.is_mode },
	{ key = LEAF.QUICK_DATES, path = KEY.HOTSTRINGS_QUICK_DATES, accepts = Answers.is_mode },
	{ key = LEAF.QUICK_NUMBERS, path = KEY.HOTSTRINGS_QUICK_NUMBERS, accepts = Answers.is_mode },
}

--- Resolves the choices into `settings`. A value of another shape is an outdated
--- entry: warned once, read as the manifest default and left unmarked.
--- @param section table|nil [hotstrings]; nil for the defaults.
--- @param settings table Filled in place.
--- @param mark function|nil Cleanup ownership visitor.
--- @return table settings
function M.resolve(section, settings, mark)
	for _, choice in ipairs(CHOICES) do
		local value = section and section[choice.key]
		if value ~= nil and not choice.accepts(value) then
			ConfigOutdated.report(choice.path, "the value is none of its choices", Logger)
			value = nil
		end
		if value == nil then value = Manifest.default_for(choice.path)
		elseif mark then mark(KEY.HOTSTRINGS, choice.key) end
		assert(choice.accepts(value), "the manifest default of " .. choice.key .. " must be one of its choices")
		settings[choice.key] = value
	end
	return settings
end

--- Copies the choices from one settings table to another.
--- @param from table
--- @param to table Filled in place.
--- @return table to
function M.copy(from, to)
	for _, choice in ipairs(CHOICES) do to[choice.key] = from[choice.key] end
	return to
end

--- @param settings table
--- @return boolean valid Whether every choice holds one of its answers.
function M.valid(settings)
	for _, choice in ipairs(CHOICES) do
		if not choice.accepts(settings[choice.key]) then return false end
	end
	return true
end

--- The full path of a choice that takes a value; a refusal is logged.
--- @param key string A leaf of CHOICES; another raises.
--- @param value any
--- @return string|nil path
function M.admitted(key, value)
	for _, choice in ipairs(CHOICES) do
		if choice.key == key then
			if choice.accepts(value) then return choice.path end
			Logger.warn(LOG, "%s refused: '%s' is none of its choices.", choice.path, tostring(value))
			return nil
		end
	end
	error("setting_choices: no choice is called " .. tostring(key), 2)
end

return M
