--- tests/support/metrics/writer_fixture.lua

--- ==============================================================================
--- MODULE: SQLite Writer Fixture
--- DESCRIPTION:
--- Runs the real writer over a scripted database: it records every statement,
--- answers the queries a test names, refuses the statements a test chooses, and
--- holds SQLite's one rule the startup depends on, that a COMMIT needs a BEGIN.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.DEVICE = "00000000-0000-4000-8000-000000000001"

local SLOTS = { "metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.text_cipher",
	"core.logger.engine.logger" }

--- A scripted database.
--- @param world table { refuse = opening texts of the statements refused, rows = { needle = rows } }
local function database(world)
	local db = { open = true }
	function db:exec(sql)
		assert(self.open, "a closed database takes no statement")
		world.sql[#world.sql + 1] = sql
		for _, opening in ipairs(world.refuse) do
			if sql:sub(1, #opening) == opening then return 1 end
		end
		if sql:find("COMMIT;%s*$") and not sql:find("^%s*BEGIN") and not world.in_transaction then return 1 end
		if sql:find("^%s*BEGIN") then world.in_transaction = true end
		if sql:find("COMMIT;%s*$") or sql:find("^%s*ROLLBACK") then world.in_transaction = false end
		return 0
	end
	function db:nrows(sql)
		local found = {}
		for needle, rows in pairs(world.rows) do
			if sql:find(needle, 1, true) then found = rows end
		end
		local index = 0
		return function() index = index + 1; return found[index] end
	end
	function db:errmsg() return "refused" end
	function db:isopen() return self.open end
	function db:close()
		assert(self.open, "a consumed database cannot be closed again")
		self.open = false
		return 0
	end
	return db
end

--- @param options table { refuse, rows, deps = false to skip init,
---   database = function(path, world) replacing the scripted one, configure = function(db),
---   attributes = function(path), device = the device object }
--- @param body function Receives the writer and the world { sql, logs, cipher, opened, path }.
function M.run(options, body)
	helpers.with_stub_scope(SLOTS, function()
		local world = { sql = {}, logs = {}, opened = {}, refuse = options.refuse or {}, rows = options.rows or {},
			cipher = {}, path = options.path or "/virtual/db.sqlite" }
		helpers.load_with_stubs("core.logger.engine.logger")
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
			logger[level] = function(tag, message, ...)
				world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		world.cipher.is_enabled = function() return false end
		world.cipher.is_sealing = function() return false end
		world.cipher.encrypt = function(_, _, text) return text end
		package.loaded["metrics.engine.privacy.text_cipher"] = world.cipher
		local writer = helpers.load_with_stubs("metrics.engine.journal.sqlite_writer", {
			fs = { attributes = options.attributes or function() return { mode = "file" } end },
			sqlite3 = { OK = 0, open = function(path)
				if options.database then return options.database(path, world) end
				local db = database(world)
				if options.configure then options.configure(db) end
				world.opened[#world.opened + 1] = db
				return db
			end },
		})
		if options.deps ~= false then
			writer.init({ paths = { sqlite_path = world.path },
				device_obj = options.device or { device_id = M.DEVICE, name = "n", os = "darwin",
					os_version = "14", host_signature = "s", created_at = "c" },
				device_id = M.DEVICE })
		end
		body(writer, world)
	end)
end

--- The logged lines of one level.
function M.lines(world, level)
	local out = {}
	for _, line in ipairs(world.logs) do
		if line.level == level then out[#out + 1] = line.text end
	end
	return out
end

return M
