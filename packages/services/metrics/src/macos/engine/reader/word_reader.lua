--- metrics/engine/reader/word_reader.lua

--- ==============================================================================
--- MODULE: Words Of The Completions (macOS)
--- DESCRIPTION:
--- Reads how often each word was typed, one day at a time, for the completions of
--- the dictionary (dictionary/engine/personal_words.lua). Each read has a handle
--- of its own, closed at once.
--- ==============================================================================

local M = {}

local Queries = require("metrics.engine.queries")
local Reader = require("metrics.engine.reader.sqlite_reader")

--- Runs one short read.
--- @param sqlite_path string Absolute path to db.sqlite.
--- @param sql string
--- @param of_row function Turns a row into what is kept of it.
--- @return table|nil kept Nil when the store did not answer.
local function read(sqlite_path, sql, of_row)
	local db = Reader.open(sqlite_path)
	if not db then return nil end
	local kept = {}
	local answered = Reader.safe_query("words", function()
		for row in db:nrows(sql) do kept[#kept + 1] = of_row(row) end
	end)
	db:close()
	return answered and kept or nil
end

--- The days that hold words from one on.
--- @param sqlite_path string Absolute path to db.sqlite.
--- @param since string Inclusive first day.
--- @return table|nil days The newest first.
function M.days(sqlite_path, since)
	return read(sqlite_path, Queries.render("words.days", "native", { since = since }),
		function(row) return row.date end)
end

--- How often each word was typed in one day.
--- @param sqlite_path string Absolute path to db.sqlite.
--- @param date string The day.
--- @return table|nil words { { token, count }, … }
function M.of_day(sqlite_path, date)
	return read(sqlite_path, Queries.render("words.of_day", "native", { date = date }),
		function(row) return { row.token, row.c } end)
end

return M
