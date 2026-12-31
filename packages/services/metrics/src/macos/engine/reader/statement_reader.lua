--- metrics/engine/reader/statement_reader.lua

--- ==============================================================================
--- MODULE: Statements That Answer One Text (macOS)
--- DESCRIPTION:
--- Reads from the history of the statistics what a statement of the shared queries
--- answers as one JSON text, as the desktop widgets ask it.
---
--- FEATURES & RATIONALE:
--- 1. The connection is the reader's own: read-only, and patient with the writer.
--- 2. All or nothing: a statement that fails leaves no partial answer to draw.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Reader = require("metrics.engine.reader.sqlite_reader")

local LOG = "metrics.statement_reader"

--- What statements that each give one row of one text answer.
--- @param sqlite_path string Path to db.sqlite.
--- @param statements table
--- @return table|nil answers Nil when one of them could not be read.
function M.answers(sqlite_path, statements)
	local db = Reader.open(sqlite_path)
	if not db then return nil end
	local answers = {}
	local is_read, failure = pcall(function()
		for i, statement in ipairs(statements) do
			for row in db:nrows(statement) do answers[i] = row.answer end
		end
	end)
	db:close()
	if not is_read then
		Logger.error(LOG, "A statement could not be read: %s.", tostring(failure))
		return nil
	end
	return #answers == #statements and answers or nil
end

return M
