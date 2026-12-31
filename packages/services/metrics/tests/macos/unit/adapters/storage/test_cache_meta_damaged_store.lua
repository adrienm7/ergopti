--- tests/unit/metrics/adapters/storage/test_cache_meta_damaged_store.lua

--- ==============================================================================
--- MODULE: Meta Row Of A Cache Whose File Is Damaged (macOS)
--- DESCRIPTION:
--- A purge first sends the cache's position back. When the damage covers that very
--- row, no later start can read it: the purge must go on, or a broken cache file
--- would keep the words the user asked to erase. SQLite itself, through its
--- command line tool, judges every statement; a host without the tool runs nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local AVAILABLE = os.execute("command -v sqlite3 >/dev/null 2>&1") == true
local CODES = { OK = 0, ERROR = 1, CORRUPT = 11, NOTADB = 26 }
local PAGE_BYTES = 512

--- Runs one script and returns the result code SQLite printed, OK when it printed none.
local function exec(path, sql)
	local script = os.tmpname()
	local handle = assert(io.open(script, "wb"))
	handle:write(".bail on\n", sql, "\n")
	handle:close()
	local pipe = assert(io.popen("sqlite3 '" .. path .. "' < '" .. script .. "' 2>&1"))
	local said = pipe:read("a")
	pipe:close()
	os.remove(script)
	if not said:find("rror") then return CODES.OK end
	return tonumber(said:match("%((%d+)%)")) or CODES.ERROR
end

--- @param damage string Bytes written over the start of the pages that hold the long value.
local function with_cache(damage, body)
	local path = os.tmpname()
	assert(exec(path, "PRAGMA page_size=" .. PAGE_BYTES .. ";CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);"
		.. "INSERT INTO meta VALUES ('cursor', '" .. ("x"):rep(PAGE_BYTES * 8) .. "');") == CODES.OK)
	local file = assert(io.open(path, "r+b"))
	local pages = assert(file:seek("end")) // PAGE_BYTES
	for page = 4, pages do
		file:seek("set", (page - 1) * PAGE_BYTES)
		file:write(damage)
	end
	file:close()
	helpers.with_fresh_modules({ "metrics.adapters.cache_meta", "hs.sqlite3" }, function()
		package.loaded["hs.sqlite3"] = CODES
		local ok, failure = pcall(body, require("metrics.adapters.cache_meta"),
			{ exec = function(_, sql) return exec(path, sql) end })
		os.remove(path)
		if not ok then error(failure, 0) end
	end)
end

helpers.describe("a position kept in a damaged cache", function()
	if not AVAILABLE then return end

	helpers.it("is gone when no start can read it any more", function()
		with_cache(("\255"):rep(PAGE_BYTES), function(CacheMeta, db)
			helpers.assert_eq(CacheMeta.replace(db, "cursor", "0"), true)
		end)
	end)

	helpers.it("is changed when the file is whole", function()
		with_cache("", function(CacheMeta, db)
			helpers.assert_eq(CacheMeta.replace(db, "cursor", "0"), true)
			helpers.assert_eq(db:exec("SELECT CASE value WHEN '0' THEN 0 ELSE abs(-9223372036854775808) END FROM meta;"),
				CODES.OK)
		end)
	end)
end)
