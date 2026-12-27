--- tests/support/metrics/writer_disk_fixture.lua

--- ==============================================================================
--- MODULE: SQLite Writer Over A Cache File
--- DESCRIPTION:
--- Runs the real writer over a database file judged by SQLite itself (its command
--- line tool), so a test reads back what is on disk. One process runs per call:
--- a transaction left open is kept aside and replayed, so it reaches the file only
--- once committed and is lost on close, as with a native connection. A host
--- without the tool has no file to offer and the body is not run.
--- ==============================================================================

local Writer = require("tests.support.metrics.writer_fixture")

local M = {}

local STATUS = os.execute("command -v sqlite3 >/dev/null 2>&1")
local AVAILABLE = STATUS == true or STATUS == 0

--- Runs one script against a file.
--- @return boolean ok
--- @return string output What SQLite printed, or its refusal.
local function run(path, sql, flags)
	local script = os.tmpname()
	local handle = assert(io.open(script, "wb"))
	handle:write(sql, "\n")
	handle:close()
	local pipe = assert(io.popen("sqlite3 -bail " .. (flags or "") .. " '" .. path .. "' < '" .. script .. "' 2>&1"))
	local output = pipe:read("a")
	local ok = pipe:close()
	os.remove(script)
	return ok == true, output
end

--- Runs a script that must succeed, to prepare a file or to read it.
function M.sql(path, script)
	local ok, output = run(path, script)
	if not ok then error("sqlite refused: " .. output, 0) end
	return (output:gsub("%s+$", ""))
end

--- The rows of one query.
function M.rows(path, query)
	local ok, output = run(path, query:gsub(";%s*$", "") .. ";", "-json")
	if not ok then error("sqlite refused: " .. output, 0) end
	if output == "" then return {} end
	return require("hs.json").decode(output)
end

--- A connection with the answers of hs.sqlite3.
local function connection(path, world)
	local db, pending, message = { open = true }, nil, "not an error"
	function db:exec(sql)
		world.sql[#world.sql + 1] = sql
		for _, opening in ipairs(world.refuse) do
			if sql:sub(1, #opening) == opening then message = "refused"; return 1 end
		end
		if pending and sql:find("^%s*ROLLBACK") then pending = nil; return 0 end
		local script = (pending and pending .. "\n" or "") .. sql
		local keeps_open = (pending ~= nil or sql:find("^%s*BEGIN") ~= nil) and not sql:find("COMMIT;%s*$")
		local ok, output = run(path, keeps_open and script .. "\nROLLBACK;" or script)
		if not ok then message = output; return 1 end
		pending = keeps_open and script or nil
		return 0
	end
	function db:nrows(query)
		local found, index = M.rows(path, query), 0
		return function() index = index + 1; return found[index] end
	end
	function db:errmsg() return message end
	function db:isopen() return self.open end
	function db:close() self.open, pending = false, nil; return 0 end
	return db
end

--- The canonical shared schema, as text.
function M.schema(name)
	local file = assert(io.open(require("core.fs.engine.paths").shared("metrics/data/db/" .. (name or "schema.sql")), "rb"))
	local text = file:read("a")
	file:close()
	return text
end

--- Runs body over a cache file.
--- @param options table writer_fixture options, plus `before = function(path)` preparing the
---   file; without it no file exists when the writer first opens.
--- @param body function Receives the writer and the world (its `path` is the file).
function M.run(options, body)
	if not AVAILABLE then return end
	local path = os.tmpname()
	os.remove(path)
	if options.before then options.before(path) end
	local with = { path = path, database = connection, attributes = function(file)
		local handle = io.open(file, "rb")
		if handle then handle:close(); return { mode = "file" } end
	end }
	for key, value in pairs(options) do with[key] = value end
	local ok, failure = pcall(Writer.run, with, body)
	os.remove(path)
	if not ok then error(failure, 0) end
end

return M
