--- _shared/metrics/engine/journal/ledger_check.lua

--- ==============================================================================
--- MODULE: Ledger Check (Shared)
--- DESCRIPTION:
--- Reads a finished stage of a ledger rewrite back from its first byte and
--- compares it with the ledger it was made from, before it may replace it. The
--- ledger is the only copy of the statistics on macOS and Windows: a block a full
--- or failing disk lost between two writes would be lost for good by the move.
---
--- FEATURES & RATIONALE:
--- 1. Both files are read again, statement by statement. A statement must be the
---    same bytes, or what the caller's `same` accepts as the converted form.
--- 2. Resumable in bounded steps, and it goes on where it stood when the ledger
---    grew meanwhile. It is never persisted: after a restart the whole stage is
---    read again, since a power cut is what it guards against.
--- 3. The bytes after the last statement are written here, once per size: a write
---    undoes the flush the owner made of the finished stage.
--- 4. Pure: the files and the clock are ports.
--- ==============================================================================

local M = {}

--- One file read forward, one statement at a time.
--- @param read function (offset, count) -> string|nil
--- @param statement_end function (sql, at) -> integer|nil
--- @param block integer Bytes read at once.
local function reader(read, statement_end, block)
	-- `at` is where the next statement starts in `text`, `offset` in the file
	local cursor = { offset = 0, text = "", at = 1 }
	--- The next statement, not consumed yet.
	--- @param limit integer Bytes of the file that are statements.
	--- @return string|nil statement nil when the file does not hold a whole one below the limit.
	function cursor.peek(limit)
		while true do
			local finish = statement_end(cursor.text, cursor.at)
			if finish then return cursor.text:sub(cursor.at, finish) end
			local from = cursor.offset + #cursor.text - cursor.at + 1
			local more = from < limit and read(from, math.min(block, limit - from)) or nil
			if type(more) ~= "string" or more == "" then return nil end
			cursor.text, cursor.at = cursor.text:sub(cursor.at) .. more, 1
		end
	end
	function cursor.consume(statement)
		cursor.offset, cursor.at = cursor.offset + #statement, cursor.at + #statement
	end
	return cursor
end

--- Starts the check of one stage.
--- @param options table {
---   files = the ports `read`, `read_stage` and `write` of ledger_rewrite.lua,
---   statement_end = function(sql, at) -> integer|nil, block_bytes = integer,
---   same = function(source, staged) -> boolean: whether a staged statement that
---     is not the same bytes holds everything the source one does }
--- @return table check { finish }
function M.new(options)
	local files = options.files
	local source = reader(files.read, options.statement_end, options.block_bytes)
	local stage = reader(files.read_stage, options.statement_end, options.block_bytes)
	-- The trailing bytes last written, and where
	local trailer = { at = nil, text = nil }

	--- Compares statements up to these sizes, until the deadline.
	--- @param source_size integer Bytes of the ledger the stage was made from.
	--- @param stage_size integer Bytes of the stage made from them.
	--- @param late function () -> boolean
	--- @return string status "done", "more" or "failed"
	local function compare(source_size, stage_size, late)
		while source.offset < source_size do
			local original, staged = source.peek(source_size), stage.peek(stage_size)
			if not original or not staged then return "failed" end
			if original ~= staged and options.same(original, staged) ~= true then return "failed" end
			source.consume(original)
			stage.consume(staged)
			if late() and source.offset < source_size then return "more" end
		end
		return stage.offset == stage_size and "done" or "failed"
	end

	--- Whether the stage ends with these bytes, written there once.
	local function write_trailer(at, rest)
		if trailer.at == at and trailer.text == rest then return true end
		if rest ~= "" and files.write(at, rest) ~= true then return false end
		trailer = { at = at, text = rest }
		return true
	end

	--- Ends the stage with the ledger's trailing bytes, then reads it all back.
	--- @param source_size integer Bytes of the ledger the stage was made from.
	--- @param stage_size integer Bytes of the stage made from them.
	--- @param rest string What follows the ledger's last statement.
	--- @param late function () -> boolean: the step's time is over.
	--- @return string status "done", "more" or "failed"
	--- @return string|nil reason
	local function finish(source_size, stage_size, rest, late)
		if not write_trailer(stage_size, rest) then return "failed", "the stage could not be written" end
		local status = compare(source_size, stage_size, late)
		if status == "done" and rest ~= "" and files.read_stage(stage_size, #rest) ~= rest then status = "failed" end
		return status, status == "failed" and "the new ledger does not hold what the old one does" or nil
	end

	return { finish = finish }
end

return M
