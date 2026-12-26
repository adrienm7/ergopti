--- metrics/engine/journal/open_probe.lua

--- ==============================================================================
--- MODULE: What An Open Reads Before It Writes
--- DESCRIPTION:
--- Answers, in one sqlite3 process for a finished store, the three facts the
--- writer checks before it writes: whether the schema ran to its end, the raw
--- tables that lack utc_offset_min and the device registry's DDL.
---
--- FEATURES & RATIONALE:
--- 1. One process: each sqlite3 query is a shell and a process (about 4 ms of
---    boot), and no read here depends on another's upgrade.
--- 2. An unfinished first start is recognized narrowly: the schema creates meta
---    first and seeds its version last, so it left a meta without the seed, or
---    no table and an empty file, which bootstraps as new. Anything else is left
---    to the writer to refuse, untouched.
--- ==============================================================================

local M = {}

local UtcOffsetColumn = require("metrics.engine.utc_offset_column")

-- Prints nothing for a finished store; fails the whole query without meta.
local SEED_QUESTION = "SELECT 'unfinished' WHERE NOT EXISTS(SELECT 1 FROM meta WHERE key='schema_version');\n"

--- Reads the missing columns and the registry. The missing tables come first,
--- one known name per line, so the DDL is the exact remainder (multiline, as
--- sqlite_master keeps it) and can never be mistaken for one of them.
--- @param query function The writer's one-process query, nil on failure.
--- @param question string Text of a question asked in front, "" for none.
--- @return table|nil missing Raw table names without the column, nil when the read failed.
--- @return string|nil devices_sql The registry DDL as the CLI prints it, "" when absent.
--- @return boolean|nil unfinished True when the question answered that meta has no seed.
local function read_columns(query, question)
	local output = query(question .. UtcOffsetColumn.missing_query()
		.. "\nSELECT sql FROM sqlite_master WHERE type='table' AND name='devices';")
	if output == nil then return nil, nil, nil end
	local known = {}
	for _, name in ipairs(UtcOffsetColumn.TABLES) do known[name] = true end
	local after_flag = output:match("^unfinished\n()")
	local missing, position = {}, after_flag or 1
	while true do
		local line, after = output:match("^([^\n]*)\n()", position)
		if not line or not known[line] then break end
		missing[#missing + 1] = line
		position = after
	end
	return missing, output:sub(position), after_flag ~= nil
end

--- Probes the store an open is about to write.
--- @param query function The writer's one-process query, nil on failure.
--- @param existed boolean True when the file already held something.
--- @return table|nil missing Raw table names without the column, nil when the read failed.
--- @return string|nil devices_sql The registry DDL, "" when absent.
--- @return boolean|nil unfinished True when a first start stopped inside the schema.
function M.read(query, existed)
	if not existed then return read_columns(query, "") end
	local missing, devices_sql, unfinished = read_columns(query, SEED_QUESTION)
	if missing ~= nil then return missing, devices_sql, unfinished end
	return read_columns(query, "")
end

return M
