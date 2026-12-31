--- metrics/adapters/cache_meta.lua

--- ==============================================================================
--- MODULE: Meta Rows Of The Metrics Cache (Hammerspoon)
--- DESCRIPTION:
--- Changes a value the metrics cache keeps about another file, and says whether the
--- old value could still be read later.
---
--- FEATURES & RATIONALE:
--- 1. The SQLite result code and sqlite_master decide, never the text of an error:
---    it could quote what was stored.
--- ==============================================================================

local M = {}

local Literal = require("core.fs.engine.sqlite.literal")
local Queries = require("metrics.engine.queries")
local sqlite3 = require("hs.sqlite3")

--- @return integer count Tables named meta.
local function meta_tables(db)
	local count
	for row in db:nrows("SELECT COUNT(*) AS tables FROM sqlite_master WHERE type='table' AND name='meta'") do
		count = row.tables
	end
	return count
end

--- Whether a cache that refused a change holds no value a later start could read:
--- it is no database, a start was stopped before its meta table, or its damage
--- covers the row itself. A busy, full or read-only database holds it still.
--- @param code integer What the refused change answered.
--- @return boolean
local function holds_nothing(db, code, key)
	if code == sqlite3.NOTADB then return true end
	if code == sqlite3.CORRUPT then
		-- The length asks for the whole value, wherever its pages are
		return db:exec("SELECT length(value) FROM meta WHERE key='" .. Literal.escape(key) .. "';") == sqlite3.CORRUPT
	end
	return code == sqlite3.ERROR and meta_tables(db) == 0
end

--- Writes a meta row, created when it is absent.
--- @param db table An open cache.
--- @param key string
--- @param value string
--- @return boolean stored
function M.set(db, key, value)
	return db:exec(Queries.render("meta.set", "native", { key = key, value = value })) == sqlite3.OK
end

--- Changes a meta row. An absent row is not created.
--- @param db table An open cache.
--- @param key string
--- @param value string
--- @return boolean gone False when the old value may still be read later.
function M.replace(db, key, value)
	local code = db:exec("UPDATE meta SET value='" .. Literal.escape(value) .. "' WHERE key='" .. Literal.escape(key) .. "';")
	return code == sqlite3.OK or holds_nothing(db, code, key)
end

return M
