--- metrics/engine/reader/word_reader.lua

--- ==============================================================================
--- MODULE: Words Of The Completions (Linux)
--- DESCRIPTION:
--- Reads how often each word was typed, one day at a time, for the completions of
--- the dictionary (dictionary/engine/statistics_words.lua).
--- ==============================================================================

local M = {}

local Queries = require("metrics.engine.queries")
local Reader = require("metrics.engine.reader.sqlite_reader")

--- The days that hold words from one on.
--- @param sqlite_path string Database path.
--- @param since string Inclusive first day.
--- @return table|nil days The newest first, or nil when the read was refused.
function M.days(sqlite_path, since)
	local rows, accepted = Reader.read_rows(sqlite_path, Queries.render("words.days", "cli_json", { since = since }))
	if not accepted then return nil end
	local days = {}
	for index, row in ipairs(rows) do days[index] = row.date end
	return days
end

--- How often each word was typed in one day.
--- @param sqlite_path string Database path.
--- @param date string The day.
--- @return table|nil words { { token, count }, … }, or nil when the read was refused.
function M.of_day(sqlite_path, date)
	local rows, accepted = Reader.read_rows(sqlite_path, Queries.render("words.of_day", "cli_json", { date = date }))
	if not accepted then return nil end
	local words = {}
	for _, row in ipairs(rows) do
		local token = Reader.decode_token(row)
		if token ~= nil then words[#words + 1] = { token, row.c } end
	end
	return words
end

return M
