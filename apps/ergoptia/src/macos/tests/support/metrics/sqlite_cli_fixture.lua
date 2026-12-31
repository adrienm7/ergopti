--- tests/support/metrics/sqlite_cli_fixture.lua

--- ==============================================================================
--- MODULE: Metrics Reader Over A Real SQLite
--- DESCRIPTION:
--- Loads the metrics reader over a temporary database holding the shared schema,
--- so every statement is judged by SQLite itself (its command line tool). A host
--- without the tool has no store to offer and the body is not run.
--- ==============================================================================

local helpers = require("tests.helpers")

local AVAILABLE = os.execute("command -v sqlite3 >/dev/null 2>&1") == true

--- Runs one script against the store and returns what SQLite printed.
local function run(path, sql, json_rows)
	local script = os.tmpname()
	local handle = assert(io.open(script, "wb"))
	handle:write(sql, "\n")
	handle:close()
	local pipe = assert(io.popen("sqlite3 -bail " .. (json_rows and "-json " or "") .. "'" .. path
		.. "' < '" .. script .. "' 2>&1"))
	local output = pipe:read("a")
	local ok = pipe:close()
	os.remove(script)
	if ok ~= true then error("sqlite refused: " .. output, 0) end
	return output
end

local function rows_of(path, sql)
	local output = run(path, sql .. ";", true)
	if output == "" then return {} end
	local Json = require("core.text.engine.json")
	local rows = assert(Json.decode_lossless(output))
	for _, row in ipairs(rows) do
		for key, value in pairs(row) do
			if Json.is_null(value) then row[key] = nil end
		end
	end
	return rows
end

--- @param body function Receives the reader and the world { path, write, rows, errors }.
return function(body)
	if not AVAILABLE then return end
	helpers.with_fresh_modules({ "metrics.engine.reader.sqlite_reader", "core.logger.engine.logger" }, function()
		local world = { path = os.tmpname(), errors = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		for _, name in ipairs({ "schema.sql", "media_schema.sql" }) do
			local file = assert(io.open(require("core.fs.engine.paths").shared("metrics/data/db/" .. name), "rb"))
			run(world.path, file:read("a"))
			file:close()
		end
		world.write = function(sql) run(world.path, sql) end
		world.rows = function(sql) return rows_of(world.path, (sql:gsub(";%s*$", ""))) end
		local reader = helpers.load_with_stubs("metrics.engine.reader.sqlite_reader", { sqlite3 = {
			OPEN_READONLY = 1,
			open = function()
				return {
					exec = function() return 0 end,
					close = function() end,
					nrows = function(_, sql)
						local rows, index = rows_of(world.path, sql), 0
						return function() index = index + 1; return rows[index] end
					end,
				}
			end,
		} })
		local ok, failure = xpcall(body, debug.traceback, reader, world)
		os.remove(world.path)
		if not ok then error(failure, 0) end
	end)
end
