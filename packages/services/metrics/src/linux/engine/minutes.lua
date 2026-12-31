--- metrics/engine/minutes.lua

--- ==============================================================================
--- MODULE: Metrics Choices In Minutes (Linux)
--- DESCRIPTION:
--- Holds the two choices of the statistics that are numbers: the pause after which
--- the time of an application stops, and the daily goal of the page of
--- applications. Their bounds are the shared value schema's.
--- ==============================================================================

local M = {}

local Keys = require("settings.engine.keys")
local Preferences = require("metrics.engine.preferences")
local ValueCheck = require("settings.engine.value_check")

local PATHS = {
	[Keys.LEAF.IDLE_MINUTES] = Keys.KEY.METRICS_IDLE_MINUTES,
	[Keys.LEAF.GOAL_MINUTES] = Keys.KEY.METRICS_GOAL_MINUTES,
}

local _values = {}

local function valid(path, minutes)
	return ValueCheck.check_value(ValueCheck.declaration(path), minutes).ok
end

--- Takes the values of a read configuration.
--- @param preferences table Canonical path to value, as Preferences.resolve gives them.
function M.load(preferences)
	for leaf, path in pairs(PATHS) do _values[leaf] = preferences[path] end
end

--- One choice; the file is read when nothing has loaded it yet.
--- @param leaf string LEAF.IDLE_MINUTES or LEAF.GOAL_MINUTES.
--- @return integer minutes
function M.get(leaf)
	assert(PATHS[leaf], "unknown metrics choice in minutes: " .. tostring(leaf))
	if _values[leaf] == nil then M.load((Preferences.snapshot())) end
	return _values[leaf]
end

--- Stores one choice, then uses it.
--- @param leaf string
--- @param minutes integer
--- @return boolean stored
function M.set(leaf, minutes)
	local path = assert(PATHS[leaf], "unknown metrics choice in minutes: " .. tostring(leaf))
	if not valid(path, minutes) or not Preferences.set(path, minutes) then return false end
	_values[leaf] = minutes
	return true
end

--- Adds the choices to a configuration posture.
--- @param posture table
--- @return table posture
function M.capture(posture)
	for leaf in pairs(PATHS) do posture[leaf] = M.get(leaf) end
	return posture
end

--- Whether a posture holds both choices.
--- @param posture table
--- @return boolean
function M.accepts(posture)
	for leaf, path in pairs(PATHS) do
		if not valid(path, posture[leaf]) then return false end
	end
	return true
end

--- Uses the choices of a posture that M.accepts, without storing them.
--- @param posture table
function M.apply(posture)
	for leaf in pairs(PATHS) do _values[leaf] = posture[leaf] end
end

return M
