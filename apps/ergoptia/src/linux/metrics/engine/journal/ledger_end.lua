--- metrics/engine/journal/ledger_end.lua

--- ==============================================================================
--- MODULE: The End Of A Ledger File (Linux)
--- DESCRIPTION:
--- Reads what the end of a data.sql says without reading the file: whether it was
--- copied whole, and the number of its last row.
--- ==============================================================================

local M = {}

--- Reads the end of a file, more of it each time, until `judge` has an answer.
--- @param size integer Bytes of the file.
--- @param read fun(offset:integer, length:integer):string|nil
--- @param step integer Bytes read first.
--- @param judge fun(tail:string):any Nil when it needs more of the file.
--- @return any answer Nil too when the file cannot be read.
local function from_the_end(size, read, step, judge)
	local length, answer = 0, nil
	repeat
		length = math.min(size, math.max(step, 2 * length))
		local tail = read(size - length, length)
		if type(tail) ~= "string" or #tail ~= length then return nil end
		answer = judge(tail)
	until answer ~= nil or length == size
	return answer
end

--- Whether a ledger ends after a complete batch: only day markers and blank lines may
--- follow it. A tool that copies the file can leave it cut in a statement.
--- @return boolean whole False too when the file cannot be read.
function M.is_whole(size, read, step)
	return from_the_end(size, read, step, function(tail)
		local rest = tail:match("^.*\nCOMMIT;\n(.*)$")
		local statement = (rest or tail):gsub("%-%-[^\n]*\n", ""):find("%S")
		if rest or statement then return not statement end
		return nil
	end) == true
end

--- The highest row number of a Linux ledger, which the header of its last batch states.
--- @return integer|nil id
function M.last_row_id(size, read, step)
	return from_the_end(size, read, step, function(tail)
		local last = nil
		for id in tail:gmatch("\n%-%- === ingest batch [^\n]* %-> (%d+), %d+ entry%(ies%)%) ===\nBEGIN TRANSACTION;\n") do
			last = tonumber(id)
		end
		return last
	end)
end

return M
