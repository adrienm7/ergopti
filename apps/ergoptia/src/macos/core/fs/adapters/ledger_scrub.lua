--- core/fs/adapters/ledger_scrub.lua

--- ==============================================================================
--- MODULE: Erasing Purged Bytes (Hammerspoon)
--- DESCRIPTION:
--- The file operations a purge needs beside the ledger's own owners: blank
--- lines of a journal in place, and remove a stage.
---
--- FEATURES & RATIONALE:
--- 1. Blanked in place, a journal keeps its size, its inode and therefore its
---    open writer and every recorded offset. No copy of the old bytes exists.
--- 2. A stop in the middle leaves a line that reads as nothing; the next pass
---    blanks the rest of it.
--- ==============================================================================

local M = {}

--- Missing file: the errno os.remove reports for it.
local ENOENT_ERROR_CODE = 2

--- Appended to a ledger's path for the append journal kept beside it
--- (ledger_append.lua), which a purge must know too.
M.JOURNAL_SUFFIX = ".append-journal.json"

--- Overwrites each range with spaces.
--- @param path string
--- @param ranges table { { at = 0-based offset, length } }
--- @return boolean blanked
function M.blank(path, ranges)
	local handle = io.open(path, "r+b")
	if not handle then return false end
	local ok = true
	for _, range in ipairs(ranges) do
		ok = handle:seek("set", range.at) == range.at
			and handle:write(string.rep(" ", range.length)) == handle
		if not ok then break end
	end
	ok = ok and handle:flush() ~= nil
	return handle:close() == true and ok == true
end

--- @param path string
--- @return boolean exists
function M.exists(path) return hs.fs.attributes(path) ~= nil end

--- What changes when a file is replaced or written.
--- @param path string
--- @return string|nil signature Nil without such a file.
function M.signature(path)
	local attributes = hs.fs.attributes(path)
	if type(attributes) ~= "table" then return nil end
	return string.format("%s:%s:%s", tostring(attributes.ino), tostring(attributes.size),
		tostring(attributes.modification))
end

--- Runs a change over a database nothing else has open.
--- @param path string
--- @param change function fn(db)
--- @return boolean done True also when there is no such file.
function M.with_database(path, change)
	if not M.exists(path) then return true end
	local db = hs.sqlite3.open(path)
	if not db then return false end
	local ok = pcall(change, db)
	db:close()
	return ok
end

--- @param path string
--- @return boolean removed True also when there is no such file.
function M.remove(path)
	if not M.exists(path) then return true end
	local removed, _, code = os.remove(path)
	return removed == true or code == ENOENT_ERROR_CODE
end

return M
