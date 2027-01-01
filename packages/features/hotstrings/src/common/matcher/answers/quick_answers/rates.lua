--- common/hotstrings/engine/matcher/answers/quick_answers/rates.lua

--- ==============================================================================
--- MODULE: Exchange Rates (shared)
--- DESCRIPTION:
--- The rates the currencies are converted at: those that ship with the program, or
--- newer ones read from the public daily file of the European Central Bank
--- (rates_refresh.lua asks for it when the user wants it).
---
--- FEATURES & RATIONALE:
--- 1. A file is taken whole or not at all: one that is too long, names no day, or
---    holds a rate that is no number leaves the last good rates.
--- 2. What was kept is checked again when it is read back, as a file of the bank is.
--- ==============================================================================

local M = {}

local DAY = "^%d%d%d%d%-[01]%d%-[0-3]%d$"
local CODE = "^%u%u%u$"

-- The bank counts everything in euros, and does not list it.
local EURO = "EUR"

-- The rates read after those of the program, nil while there are none.
local _kept = nil
-- Grows when the rates change: what was prepared with the former ones is prepared again.
local _revision = 0

local function is_rate(value)
	return type(value) == "number" and value > 0 and value < math.huge
end

--- Checks rates read from a file, the bank's or the one kept on this computer.
--- @param rates any { source, day, rates = { code -> number } }.
--- @param rule table rates_refresh.json.
--- @return table|nil rates, string|nil problem
function M.admit(rates, rule)
	if type(rates) ~= "table" or type(rates.rates) ~= "table" then return nil, "no_rates" end
	if type(rates.day) ~= "string" or not rates.day:find(DAY) then return nil, "no_day" end
	if rates.source ~= rule.source then return nil, "other_source" end
	local count = 0
	for code, rate in pairs(rates.rates) do
		if type(code) ~= "string" or not code:find(CODE) or not is_rate(rate) then return nil, "bad_rate" end
		count = count + 1
	end
	if count < rule.fewest_rates then return nil, "too_few" end
	return rates, nil
end

--- Reads the daily file of the bank.
--- @param xml any The body of its answer.
--- @param rule table rates_refresh.json.
--- @return table|nil rates As rates.json, string|nil problem
function M.read(xml, rule)
	if type(xml) ~= "string" then return nil, "no_file" end
	if #xml > rule.most_bytes then return nil, "too_long" end
	local rates = { [EURO] = 1 }
	for attributes in xml:gmatch("<Cube%s+(currency[^<>]*)>") do
		local code, rate = attributes:match("^currency=['\"](%u%u%u)['\"]%s+rate=['\"](%d+%.?%d*)['\"]%s*/?$")
		if code == nil or rates[code] ~= nil then return nil, "bad_rate" end
		rates[code] = tonumber(rate)
	end
	return M.admit({ source = rule.source, day = xml:match("<Cube%s+time=['\"]([%d%-]+)['\"]"), rates = rates }, rule)
end

--- Whether the bank is to be asked now.
--- @param record table { asked_at, is_unsent } of the last question, empty before the first.
--- @param now number Seconds since 1970.
--- @param rule table rates_refresh.json.
--- @return boolean
function M.is_due(record, now, rule)
	local asked_at = record.asked_at
	-- A clock set back would otherwise wait for its former hour.
	if type(asked_at) ~= "number" or asked_at > now then return true end
	return now - asked_at >= (record.is_unsent == true and rule.retry_sec or rule.every_sec)
end

--- Converts at these rates from now on, those of the program again with nil.
--- @param rates table|nil Of M.admit.
function M.keep(rates)
	_kept, _revision = rates, _revision + 1
end

--- The rates to convert at: the ones kept when their day is later than that of the program.
--- @param shipped table rates.json.
--- @return table
function M.latest(shipped)
	return _kept ~= nil and _kept.day > shipped.day and _kept or shipped
end

--- A number that changes with the rates.
function M.revision() return _revision end

return M
