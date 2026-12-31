--- tests/unit/metrics/engine/journal/id_repair/test_repaired_file_readers.lua

--- ==============================================================================
--- MODULE: A Repaired History File Read By A Linux Computer
--- DESCRIPTION:
--- The other computers of a shared folder import this Mac's history file. Linux
--- refuses the whole file at the first statement outside the ledger's grammar, and
--- all of this Mac's statistics are then missing there.
--- ==============================================================================

local helpers = require("tests.helpers")
local Memory = require("tests.support.metrics.id_restarts_memory")

local LINUX = helpers.driver_root():gsub("/$", "") .. "/../linux/metrics/engine/"

--- The modules of the Linux driver the importer asks for by name; admission uses one.
local LINUX_PORTS = {
	["metrics.engine.ledger"] = {}, ["metrics.engine.journal.ledger_end"] = {},
	["metrics.engine.journal.ledger_proof"] = {}, ["metrics.engine.journal.own_ledger"] = {},
	["metrics.engine.journal.sqlite_command"] = { escape_literal = require("core.fs.engine.sqlite.literal").escape },
}

--- The importer's own admission, over the columns of the shared schema.
local function admit(ledger)
	local ports = setmetatable({ require = function(name) return LINUX_PORTS[name] or require(name) end }, { __index = _G })
	local Import = assert(loadfile(LINUX .. "ledger_import.lua", "t", ports))("metrics.engine.ledger_import")
	local file = assert(io.open(require("core.fs.engine.paths").shared("metrics/data/db/schema.sql"), "rb"))
	local columns = Import.raw_columns(file:read("a"))
	file:close()
	helpers.assert_eq(Import.last_complete_batch(ledger), #ledger, "the file ends with a whole batch")
	return Import.admit(ledger, Memory.DEVICE, columns)
end

helpers.describe("a repaired history file", function()
	helpers.it("is admitted whole by a Linux computer, its batches with it", function()
		local typed, batch = Memory.typed, Memory.batch
		local first = batch(typed(1, 1, "a"), Memory.switched(2, 2, "Mail"))
		local world = Memory.run(Memory.ledger(first, batch(typed(1, 1, "a")),
			batch(typed(1, 1, "a"), typed(2, 3, "it's; -- \r\n('x', 2)"), typed(3, 4, "c", { rich = "'<b>'", app = "'Éd, (1)'" }))))
		helpers.assert_eq(world.status, "done")
		local statements, reason = admit(world.published)
		helpers.assert_eq({ reason, statements and #statements }, { nil, 4 })
		local _, batches = world.published:gsub("\n%-%- === ingest batch [^\n]*\nBEGIN TRANSACTION;\n", "")
		helpers.assert_eq(batches, 3, "each batch keeps the heading the Windows reader looks for")
	end)
end)
