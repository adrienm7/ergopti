--- metrics/adapters/kept_ledger.lua

--- ==============================================================================
--- MODULE: Former Ledger Kept During A Repair (Hammerspoon)
--- DESCRIPTION:
--- Gives data.sql a second name before a repaired copy replaces it, so the former
--- file is still whole until the new one was read back from the disk.
---
--- FEATURES & RATIONALE:
--- 1. A link and not a copy: it takes no space and no time, whatever the size.
--- 2. It holds typed text: a purge removes it with the other stages
---    (purge_sources.lua).
--- ==============================================================================

local M = {}

local Scrub = require("core.fs.adapters.ledger_scrub")

--- Suffix of the former ledger's name.
M.SUFFIX = ".before-repair"

--- Keeps the ledger under its second name, in place of an older one.
--- @param path string Absolute path of data.sql.
--- @return boolean kept
function M.keep(path)
	if not M.release(path) then return false end
	return hs.fs.link(path, path .. M.SUFFIX) == true
end

--- Removes the second name; the file goes with it once it was replaced.
--- @param path string Absolute path of data.sql.
--- @return boolean released True also when there was none.
function M.release(path) return Scrub.remove(path .. M.SUFFIX) == true end

--- Removes the second name while both still name the same file: no replacement came,
--- and the vault would later seal the file under its first name only.
--- @param path string Absolute path of data.sql.
function M.release_unused(path)
	local identity = require("core.fs.adapters.ledger_rewrite_files").identity
	local kept = identity(path .. M.SUFFIX)
	if kept and kept == identity(path) then M.release(path) end
end

--- Retires the cache files built from a ledger that was replaced since.
--- @param path string Absolute path of db.sqlite, which no writer has open.
--- @return boolean retired
function M.retire_cache(path)
	local retired = true
	-- The journal first: left alone beside a new cache, it would be replayed into it
	for _, suffix in ipairs({ "-wal", "-shm", "" }) do retired = Scrub.remove(path .. suffix) == true and retired end
	return retired
end

return M
