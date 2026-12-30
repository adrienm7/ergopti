--- metrics/engine/journal/ledger_statements.lua

--- ==============================================================================
--- MODULE: Statements Of data.sql (macOS)
--- DESCRIPTION:
--- Reads this device's ledger statement by statement, in bounded slices, for the
--- passes that write it again: the purge (purge_rewrite.lua) and the repair of
--- row numbers that restarted (id_restarts.lua).
--- ==============================================================================

local M = {}

local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")

local STATEMENT_BLOCK_BYTES = require("core.timing.engine.timings").count("limits", "ledger_rewrite_block_bytes")

--- @param statement string One statement, with the blanks and comments before it.
--- @return string comments The blanks and comments before the statement.
--- @return string code The statement from its first word.
function M.split(statement)
	local at = 1
	while true do
		at = statement:find("%S", at) or #statement + 1
		if statement:sub(at, at + 1) ~= "--" then break end
		at = (statement:find("\n", at, true) or #statement) + 1
	end
	return statement:sub(1, at - 1), statement:sub(at)
end

--- Hands the statements between the pass's position and `limit` to it.
--- @param job table { files = { read }, now_ms = function, deadline = number }
--- @param pass table { offset, rest, each = fn(pass, statement): with its comments }
--- @param limit integer|nil Nothing is read past this byte.
--- @return string status "more", "end" (nothing left but pass.rest) or "failed".
function M.read(job, pass, limit)
	while true do
		local from = pass.offset + #pass.rest
		local wanted = limit and math.min(STATEMENT_BLOCK_BYTES, limit - from) or STATEMENT_BLOCK_BYTES
		-- A refused read answers nil: it is not the end of the file
		local block = ""
		if wanted > 0 then block = job.files.read(from, wanted) end
		if type(block) ~= "string" then return "failed" end
		local text, at = pass.rest .. block, 0
		while true do
			local finish = LedgerRewrite.statement_end(text, at + 1)
			if not finish then break end
			pass:each(text:sub(at + 1, finish))
			at = finish
			if job.now_ms() >= job.deadline then break end
		end
		pass.offset, pass.rest = pass.offset + at, text:sub(at + 1)
		if block == "" and at == 0 then return "end" end
		if job.now_ms() >= job.deadline then return "more" end
	end
end

return M
