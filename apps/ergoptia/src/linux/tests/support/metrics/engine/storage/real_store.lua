--- tests/support/metrics/engine/storage/real_store.lua

--- ==============================================================================
--- MODULE: Real Metrics Store Fixture
--- DESCRIPTION:
--- Opens the metrics writer on a real database in a private folder, reads the
--- result back through a separate sqlite3 process, records what the writer
--- logged, and removes everything afterwards.
---
--- FEATURES & RATIONALE:
--- 1. A second sqlite3 reads the file: what these tests assert is what another
---    program finds on disk, not what the writer believes it wrote.
--- 2. Both transports are run: the daemon keeps one persistent child, while a
---    runtime without FFI starts one process per statement.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.ledger_store")

local M = {}

M.WRITER = "metrics.engine.journal.sqlite_writer"
M.DEVICE = "linux-real-store"

--- The transports this runtime can host.
M.MODES = rawget(_G, "jit") and { "process", "child" } or { "process" }

local LEVELS = { "debug", "info", "warn", "error", "success", "start" }

--- A fresh private folder.
function M.temp_dir()
	return Store.temp_dir()
end

--- Removes a folder this fixture made.
function M.remove(dir)
	assert(dir:find("%-ledger%-"), "refusing to remove a folder this fixture did not make: " .. dir)
	os.execute("chmod -R u+rwx '" .. dir .. "' && rm -rf '" .. dir .. "'")
end

--- Runs a script on the store with a separate sqlite3 and returns its output.
function M.sql(db, script)
	local output, failure = Store.sqlite(db, script)
	assert(output ~= nil, "fixture statement refused: " .. tostring(failure))
	return output
end

--- The first column of the first row, or "" when the query selects nothing.
function M.value(db, query)
	return (M.sql(db, query):match("^([^\n]*)"))
end

--- Holds the store's lock in another sqlite3 until the returned pipe is closed.
--- @param db string The store.
--- @param kind string "EXCLUSIVE" (no reader) or "IMMEDIATE" (no second writer).
--- @return table holder
function M.hold_lock(db, kind)
	local probe = assert(io.popen("command -v sqlite3"))
	assert(probe:read("*l"), "sqlite3 is needed to hold the lock")
	probe:close()
	local marker = db .. ".locked"
	os.remove(marker)
	local holder = assert(io.popen("sqlite3 '" .. db .. "' >/dev/null", "w"))
	assert(holder:write("BEGIN " .. kind .. ";\n.system touch '" .. marker .. "'\n") and holder:flush())
	local uv = require("luv")
	for _ = 1, 500 do
		if uv.fs_stat(marker) then return holder end
		uv.sleep(10)
	end
	holder:close()
	error("sqlite3 did not take the lock")
end

--- Records every line the shared logger receives while the body runs.
--- @param body function Receives the list of "level message" lines.
--- @return table lines
function M.logged(body)
	local Logger = require("core.logger.engine.shim")
	local lines, saved = {}, {}
	for _, level in ipairs(LEVELS) do
		saved[level] = Logger[level]
		Logger[level] = function(tag, message, ...)
			local ok, text = pcall(string.format, message, ...)
			lines[#lines + 1] = level .. " " .. (ok and text or tostring(message)) .. " [" .. tostring(tag) .. "]"
		end
	end
	local ok, reason = xpcall(function() body(lines) end, debug.traceback)
	for level, original in pairs(saved) do Logger[level] = original end
	if not ok then error(reason, 0) end
	return lines
end

--- The lines at one level that hold a text.
function M.count(lines, level, text)
	local found = 0
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " and line:find(text or "", #level + 2, true) then found = found + 1 end
	end
	return found
end

--- A writer of its own on a new store in a new folder.
--- @param options table|nil { mode = "process"|"child", db = path, prepare = function(db),
---   open = false to leave the store closed }.
--- @param body function (writer, db, dir)
function M.with(options, body)
	options = options or {}
	local dir = M.temp_dir()
	local db = options.db or (dir .. "/metrics.sqlite")
	local writer = require("tests.support.metrics.engine.storage.writer_rows").over(helpers.fresh_module(M.WRITER))
	local ok, reason = xpcall(function()
		if options.prepare then options.prepare(db) end
		if options.open ~= false then
			local opened, failure = writer.open_db(db, { persistent_child = options.mode == "child" })
			assert(opened, "the store did not open: " .. tostring(failure))
		end
		body(writer, db, dir)
	end, debug.traceback)
	writer.close_db()
	M.remove(dir)
	if not ok then error(reason, 0) end
end

--- Registers one case per transport.
function M.it_each_mode(name, body)
	for _, mode in ipairs(M.MODES) do
		helpers.it(name .. " [" .. mode .. "]", function() body(mode) end)
	end
end

--- The schema.sql text, as another driver's or an older store's creator ran it.
function M.schema()
	return Store.schema_sql()
end

return M
