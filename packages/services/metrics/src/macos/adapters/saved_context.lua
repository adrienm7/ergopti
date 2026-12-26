--- metrics/adapters/saved_context.lua

--- ==============================================================================
--- MODULE: Saved Walking Context (macOS)
--- DESCRIPTION:
--- What of the per-application walking context is written to db.sqlite: the
--- times and counts a burst or a session needs, never a typed character. The
--- words and the last characters stay in memory.
---
--- FEATURES & RATIONALE:
--- 1. A word open at a restart is marked cut, so what is typed after it is not
---    counted as a word of its own.
--- 2. A row an older version wrote holds words: it is rewritten without them at
---    the first open, with collection off too.
--- ==============================================================================

local M = {}

local hs = hs
local AggHelper = require("metrics.engine.aggregator.helpers")
local Dir = require("core.fs.engine.dir")
local Literal = require("core.fs.engine.sqlite.literal")

-- Stands for the unsaved start of a word: no typed character is a NUL, and it is
-- long enough that backspaces do not erase it
local CUT = string.rep("\0", 64)

-- What the walker keeps of typed characters; everything else is times and counts
local TYPED = { "cur_word", "word_err", "prev_word", "p1", "p2", "p3", "p4", "p5", "p6", "hist", "last_char",
	"prev_sc" }

local READ_SQL = "SELECT value FROM meta WHERE key='ngram_ctx_json'"

--- @param entry table One application's context, live or as stored.
--- @return table saved Without any typed character; `cut` says whether a word was open.
local function _strip(entry)
	local kept = {}
	for name, value in pairs(entry) do kept[name] = value end
	for _, name in ipairs(TYPED) do kept[name] = nil end
	if entry.cur_word ~= nil then kept.cut = entry.cur_word ~= "" end
	return kept
end

--- @param ctx table Per-application contexts.
--- @return table saved What of them may be written.
local function _saved(ctx)
	local saved = {}
	for app, entry in pairs(ctx) do saved[app] = type(entry) == "table" and _strip(entry) or entry end
	return saved
end

--- @param ctx table|nil The live context.
--- @return string json The value db.sqlite may hold.
function M.encode(ctx) return require("hs.json").encode(_saved(ctx or {})) end

--- @param saved table A decoded stored value, of this or an older version.
--- @return table ctx A walking context without any word.
function M.restore(saved)
	local ctx = {}
	for app, entry in pairs(saved) do
		if type(entry) ~= "table" then
			ctx[app] = entry
		else
			local kept = _strip(entry)
			local cut = kept.cut
			if cut ~= nil then
				kept.cut = nil
				local restored = AggHelper.get_app_ctx(ctx, app)
				for name, value in pairs(kept) do restored[name] = value end
				if cut then restored.cur_word = CUT end
			else
				ctx[app] = kept
			end
		end
	end
	return ctx
end

--- @param token string A word or a pair about to be counted.
--- @return boolean cut True when part of it was typed before a restart.
function M.is_cut(token) return token:find("\0", 1, true) ~= nil end

--- @param saved table A decoded stored value.
--- @return boolean holds True when it keeps something that may not be written.
local function _holds_text(saved)
	for _, entry in pairs(saved) do
		if type(entry) == "table" then
			for _, name in ipairs(TYPED) do
				if entry[name] ~= nil then return true end
			end
		end
	end
	return false
end

--- Rewrites the stored context of an open database when it holds text.
--- @param db userdata
--- @return boolean clean False when the row could not be rewritten.
local function _scrub(db)
	local stored
	for row in db:nrows(READ_SQL) do stored = row.value end
	if type(stored) ~= "string" then return true end
	local decoded_ok, saved = pcall(require("hs.json").decode, stored)
	if decoded_ok and type(saved) == "table" and not _holds_text(saved) then return true end
	local value = M.encode(decoded_ok and type(saved) == "table" and saved or {})
	-- The replaced words are overwritten in the file, not only unlinked
	db:exec(require("metrics.engine.privacy.text_migration_core").SECURE_DELETE_SQL)
	return db:exec("UPDATE meta SET value='" .. Literal.escape(value) .. "' WHERE key='ngram_ctx_json';")
		== hs.sqlite3.OK
end

--- Rewrites the stored context of a database nothing else has open.
--- @param path string
--- @return boolean clean True also when there is no such file.
local function _scrub_file(path)
	if not path or hs.fs.attributes(path, "mode") ~= "file" then return true end
	local db = hs.sqlite3.open(path)
	if not db then return false end
	local ok, clean = pcall(_scrub, db)
	db:close()
	return ok and clean == true
end

--- Rewrites the opened store and the copies kept beside it.
--- @param db userdata The opened store.
--- @param copies table Paths of the kept copies.
--- @return boolean clean
function M.scrub_all(db, copies)
	local clean = _scrub(db)
	for _, copy in pairs(copies) do clean = _scrub_file(copy) and clean end
	return clean
end

--- Rewrites the store of every device under the cache folder, and the copies kept
--- beside it, for a start that opens none of them.
--- @param cache_dir string The metrics cache root.
--- @return boolean clean
function M.scrub_stores(cache_dir)
	local clean = true
	for _, device in ipairs(Dir.try_entries_quiet(cache_dir) or {}) do
		if device ~= "." and device ~= ".." then
			local folder = cache_dir:gsub("/$", "") .. "/" .. device
			for _, name in ipairs(Dir.try_entries_quiet(folder) or {}) do
				if name:sub(1, 9) == "db.sqlite" and not name:find("-journal", 1, true)
					and not name:find("-wal", 1, true) and not name:find("-shm", 1, true) then
					clean = _scrub_file(folder .. "/" .. name) and clean
				end
			end
		end
	end
	return clean
end

return M
