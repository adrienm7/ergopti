--- metrics/ui/menu/stored_minutes.lua

--- ==============================================================================
--- MODULE: Statistics Choices In Minutes (macOS)
--- DESCRIPTION:
--- Stores the pause after which nobody is there and the daily goal, for the menu
--- and for the page of the applications, in the preferences the menu holds.
--- ==============================================================================

local M = {}

local Keystats = require("metrics.engine")
local Logger = require("core.logger.engine.logger")

local LOG = "metrics.stored_minutes"

local _preferences = nil

--- Gives the menu's preferences to the pages, which have none.
--- @param state table
--- @param save_prefs function
function M.bind(state, save_prefs) _preferences = { state = state, save_prefs = save_prefs } end

--- Stores one choice, then uses it.
--- @param preferences table|nil { state, save_prefs }, or those given to M.bind.
--- @param leaf string LEAF.IDLE_MINUTES or LEAF.GOAL_MINUTES.
--- @param minutes any A page may ask for anything.
--- @return boolean stored
function M.store(preferences, leaf, minutes)
	local ValueCheck = require("settings.engine.value_check")
	if not ValueCheck.check_value(ValueCheck.declaration("metrics." .. leaf), minutes).ok then
		Logger.warn(LOG, "Setting metrics.%s refused a value.", leaf)
		return false
	end
	local owner = assert(preferences or _preferences, "the statistics choices need the menu's preferences")
	local key = "keystats_" .. leaf
	local previous = owner.state[key]
	owner.state[key] = minutes
	if owner.save_prefs() ~= true then
		owner.state[key] = previous
		return false
	end
	Keystats.set_minutes(leaf, minutes)
	return true
end

return M
