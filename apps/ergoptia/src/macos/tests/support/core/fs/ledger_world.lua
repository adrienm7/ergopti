--- tests/support/core/fs/ledger_world.lua

--- ==============================================================================
--- MODULE: In-Memory Ledger World
--- DESCRIPTION:
--- The real ledger append owner and the real FileSystem adapter over the
--- in-memory tree, with one ledger holding "BASE" and its journal. The JSON port
--- keeps each encoded value behind a token, so a test can put any receipt in the
--- journal, even one no JSON text would carry, and read back the exact one.
--- ==============================================================================

local World = require("tests.support.core.fs.memory_world")
local TableUtil = require("core.text.engine.table_util")

local M = {}

M.LEDGER, M.TODAY, M.STAGE = "/w/l/data.sql", "/w/l/today.log", "/w/l/data.sql.stage"
M.JOURNAL = M.LEDGER .. ".append-journal.json"
-- Bytes of a published stage the settled journal keeps (shared limit), made small.
M.TAIL_BYTES = 4

--- Runs one scenario with a fresh LedgerAppend.
--- @param scenario function Receives the world, LedgerAppend and FileSystem.
--- @param options table|nil Options of the in-memory world, `modules` added to its own.
function M.with(scenario, options)
	options = options or {}
	local modules = { "core.fs.adapters.ledger_append", "core.timing.engine.timings", "hs.json", "hs.fs" }
	for _, name in ipairs(options.modules or {}) do modules[#modules + 1] = name end
	local values = {}
	local json = {
		encode = function(value)
			values[#values + 1] = TableUtil.deep_copy(value)
			return "json:" .. #values
		end,
		decode = function(text)
			local index = tonumber(text:match("^json:(%d+)$"))
			if not index then error("not a journal token", 0) end
			return values[index]
		end,
	}
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		world.file(M.LEDGER, "BASE")
		package.loaded["core.timing.engine.timings"] = { count = function(section, name)
			assert(section == "limits" and name == "ledger_rewrite_tail_bytes", "unexpected limit")
			return M.TAIL_BYTES
		end }

		--- Puts a value in the journal as it is, without a copy.
		function world.put_journal(value)
			values[#values + 1] = value
			world.file(M.JOURNAL, "json:" .. #values)
		end
		--- The journal's current value, nil without a journal.
		function world.journal()
			local text = world.bytes(M.JOURNAL)
			return text and json.decode(text)
		end
		--- A valid version 1 receipt of the present ledger, with fields replaced.
		function world.receipt(fields)
			local value = { version = 1, path = M.LEDGER, resolved = M.LEDGER, dev = 7, ino = world.nodes[M.LEDGER].ino,
				offset = 4, batch = "BATCH", phase = "settled" }
			for name, field in pairs(fields or {}) do value[name] = field end
			return value
		end
		function world.ledger() return world.bytes(M.LEDGER) end
		scenario(world, require("core.fs.adapters.ledger_append"), fs)
	end, { modules = modules, hs = { json = json }, held = options.held })
end

return M
