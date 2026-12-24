--- tests/unit/metrics/engine/privacy/test_network_name_cleanup.lua

--- ==============================================================================
--- MODULE: One-Time Cleanup Of Stored Wi-Fi Names (macOS)
--- DESCRIPTION:
--- Drives the cleanup with the real SQLite writer over real databases, through
--- the Python bridge, and an in-memory ledger: names become hashes in the
--- ledger, the cache and the kept copy, other events stay, a second start does
--- nothing, and a refusal anywhere leaves that file as it was for a next start.
--- ==============================================================================

--- The process that owns the scenario; the parent owns SQLite.
local function child()
	local driver = arg[0]:match("^(.*)/tests/unit/")
	local shared = driver .. "/../_shared"
	package.path = table.concat({ driver .. "/?.lua", driver .. "/?/init.lua", shared .. "/?.lua",
		shared .. "/?/init.lua", package.path }, ";")
	local json = require("core.text.engine.json")
	local world = require("tests.support.keystats.network_name_world").new(
		require("tests.helpers"), arg[2], shared .. "/metrics/data/db/")
	local result = { kind = "done", before = world.snapshot() }

	world.hash_refused = true
	world.start()
	world.run()
	result.unhashed = world.snapshot()
	world.hash_refused = false

	-- The cache refuses the second row: its transaction must leave the first as it was.
	world.exec("CREATE TRIGGER refuse BEFORE UPDATE ON events_system WHEN OLD.id = 2 "
		.. "BEGIN SELECT RAISE(ABORT, 'refused'); END;")
	world.start()
	world.run()
	result.refused = world.snapshot()
	world.exec("DROP TRIGGER refuse;")

	world.restore_ledger()
	world.vault = true
	world.start()
	world.run(3)
	result.beside_vault, result.waits = world.snapshot(), world.queue[1] and world.queue[1].delay

	-- The vault pass ends, a copy starts, and a sync tool replaces the ledger under it.
	world.vault, world.flushing = false, true
	world.run(1)
	result.copying = world.stage ~= ""
	world.file, world.flushing, world.first_read = "1:2", false, nil
	world.run()
	result.after, result.first_read = world.snapshot(), world.first_read

	world.reads = 0
	result.started_again = world.start()
	world.run()
	result.reads_again = world.reads
	result.log = table.concat(world.log, "\n")
	world.close()
	print(json.encode(result))
end

if arg and arg[0] and arg[0]:match("test_network_name_cleanup%.lua$") then
	child()
	return
end

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote
local source = assert(debug.getinfo(1, "S").source):gsub("^@", "")

local PARENT = [=[
import importlib.util, json, sys, tempfile
from pathlib import Path
driver = Path(sys.argv[1]).resolve()
path = driver / 'tests' / 'support' / 'keystats' / 'rebuild_sqlite_bridge.py'
spec = importlib.util.spec_from_file_location('rebuild_bridge', path)
bridge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bridge)
with tempfile.TemporaryDirectory(prefix='network-names-') as folder:
    print(json.dumps(bridge.run_fixture(sys.argv[2], Path(sys.argv[3]).resolve(), driver, folder)))
]=]

helpers.describe("cleanup of the stored Wi-Fi names (network-names)", function()
	helpers.it("(network-names) hashes them once, everywhere, and leaves a refused file as it was", function()
		local lua = os.getenv("LUA") or arg[-1]
		local pipe = assert(io.popen(table.concat({ "python3 -c", quote(PARENT), quote(helpers.driver_root()), quote(lua), quote(source),
			"2>&1" }, " "), "r"))
		local output = pipe:read("*a")
		helpers.assert_true(pipe:close() == true, output)
		local result = require("core.text.engine.json").decode(output)
		local before, names = result.before, require("tests.support.keystats.network_name_world").NAMES
		helpers.assert_true(before.ledger and before.cache:find(names[1], 1, true) ~= nil and before.cache == before.copy)

		-- Nothing changes, and nothing is recorded, when a name cannot be hashed.
		helpers.assert_eq(result.unhashed, before)

		local clean = table.concat({ 'wifi_change{"ssid_hash":"h' .. #names[1] .. '"}',
			'wifi_change{"ssid_hash":"h' .. #names[2] .. '"}', "wifi_change{}", 'space_change{"space_id":5}', "lock{}" }, "\n")
		helpers.assert_eq(result.refused.cache, before.cache, "the whole transaction is undone")
		helpers.assert_nil(result.refused.done, "an unfinished cleanup is not recorded")
		helpers.assert_eq(result.refused.copy, clean, "the kept copy was already done")

		helpers.assert_true(result.beside_vault.ledger, "the ledger is not touched beside a vault pass")
		helpers.assert_eq(result.waits, 5)
		helpers.assert_true(result.copying, "a copy was in flight")
		helpers.assert_eq(result.first_read, 0, "the replaced ledger is copied from its beginning")

		helpers.assert_eq(result.after.cache, clean)
		helpers.assert_eq(result.after.copy, clean)
		helpers.assert_eq(result.after.ledger, false)
		helpers.assert_eq(result.after.done, "1")

		helpers.assert_eq(result.started_again, false, "a recorded cleanup never starts again")
		helpers.assert_eq(result.reads_again, 0)
		for _, name in ipairs(names) do
			helpers.assert_nil(result.log:find(name, 1, true), "no message names a network")
		end
		helpers.assert_true(result.log:find("3 in the ledger, 3 in the cache, 0 in kept copies", 1, true) ~= nil, result.log)
	end)
end)
