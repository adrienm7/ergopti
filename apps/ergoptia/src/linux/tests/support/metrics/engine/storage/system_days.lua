--- tests/support/metrics/engine/storage/system_days.lua

--- ==============================================================================
--- MODULE: The Computer's Own Days
--- DESCRIPTION:
--- The state of the computer itself for each day of a range, taken from the
--- manifest every dashboard reads. It loads no test framework, so the native
--- scripts use it too.
--- ==============================================================================

--- @param reader table metrics.engine.reader.sqlite_reader
--- @param path string The store.
--- @param first string|nil
--- @param last string|nil
--- @return table days date -> row
return function(reader, path, first, last)
	local out = {}
	for date, day in pairs((reader.read_manifest(path, first, last, nil))) do out[date] = day._system end
	return out
end
