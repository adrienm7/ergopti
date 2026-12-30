--- tests/unit/metrics/engine/reader/test_rebuild_snapshot_sqlite.lua

--- ==============================================================================
--- MODULE: Rebuild Snapshot On A Real SQLite
--- DESCRIPTION:
--- What the private rebuild copy answers and publishes, run over a real SQLite
--- held by a Python parent: the days it replaces, the lease it returns and what
--- it says when it refuses.
--- ==============================================================================

local TABLE = "CREATE TABLE ngram_chars(device_id TEXT, date BLOB, c INTEGER, PRIMARY KEY(device_id, date))"

local function child()
	local temporary = assert(arg[2])
	local driver = assert(arg[1])
	local shared = driver .. "/../_shared"
	package.path = driver .. "/?.lua;" .. driver .. "/?/init.lua;" .. shared .. "/?.lua;" .. shared
		.. "/?/init.lua;" .. package.path
	require("tests.lua.core_lifecycle.driver_tests").install(driver)
	local json = require("core.text.engine.json")
	local sqlite = require("tests.support.metrics.python_fixture").sqlite_over_stdio()
	local Snapshot = require("metrics.engine.reader.rebuild_snapshot")
	local count = 0

	--- A canonical store holding `rows`, its lease counted.
	local function store(rows)
		count = count + 1
		local owner = assert(sqlite.open(temporary .. "/canonical" .. count .. ".sqlite"))
		assert(owner:exec(TABLE .. ";" .. rows) == sqlite.OK, owner:errmsg())
		return owner
	end

	local function open(owner, tables)
		local lease = { releases = 0 }
		lease.acquire = function() return true end
		lease.release = function() lease.releases = lease.releases + 1; return true end
		local ticks = 0
		local snapshot, failure = Snapshot.open(owner, sqlite, tables or { "ngram_chars" },
			function() return owner end, nil, function() ticks = ticks + 1; return ticks end, nil, lease)
		return snapshot, failure, lease
	end

	local result = { kind = "done" }
	local function values(owner)
		local found = {}
		for row in owner:nrows("SELECT date, c FROM ngram_chars ORDER BY date") do
			found[#found + 1] = tostring(row.date) .. ":" .. row.c
		end
		return table.concat(found, " ")
	end

	local owner = store("INSERT INTO ngram_chars VALUES('m','2026-01-01',1),('m','2026-01-02',2);")
	local snapshot, failure, lease = open(owner)
	result.open_failure = failure or ""
	if snapshot then
		assert(snapshot.db:exec("INSERT INTO temp.ngram_chars VALUES('m','2026-01-01',7),('m','2026-01-03',9)")
			== sqlite.OK, snapshot.db:errmsg())
		local published, _, _, detail = Snapshot.publish(snapshot, "'m'", nil)
		result.published, result.days = published, published and detail.days or detail
		result.values = values(owner)
		result.closed = Snapshot.close(snapshot)
		result.releases = lease.releases
	end
	assert(owner:close() == sqlite.OK)

	local untyped = store("INSERT INTO ngram_chars VALUES('m',5,1);")
	local second = assert(open(untyped))
	local published, _, _, detail = Snapshot.publish(second, "'m'", nil)
	result.bad_day = { published, detail }
	assert(Snapshot.close(second))
	assert(untyped:close() == sqlite.OK)

	local other = store("")
	local refused, why = open(other, { "ngram chars" })
	result.bad_table = { refused == nil, why }
	assert(other:close() == sqlite.OK)

	print(json.encode(result))
end
if arg and arg[0] and arg[0]:match("test_rebuild_snapshot_sqlite%.lua$") then child(); os.exit(true, true) end

local helpers = require("tests.helpers")

helpers.describe("a rebuild snapshot over a real SQLite", function()
	helpers.it("publishes each day, returns its lease once and names what it refuses", function()
		local script = [[
import importlib.util,sys,tempfile
from pathlib import Path
root=Path(sys.argv[1]).resolve()
spec=importlib.util.spec_from_file_location('rebuild_bridge',root/'tests/support/keystats/rebuild_sqlite_bridge.py')
bridge=importlib.util.module_from_spec(spec);spec.loader.exec_module(bridge)
with tempfile.TemporaryDirectory(prefix='rebuild-snapshot-') as tmp:
 r=bridge.run_fixture(sys.argv[2],Path(sys.argv[3]).resolve(),root,tmp)
 assert r['open_failure']=='',r
 assert r['published'] is True and r['days']==3,('the day with no rebuilt row is emptied',r)
 assert r['values']=='2026-01-01:7 2026-01-03:9',r
 assert r['closed'] is True and r['releases']==1,('the source lease is returned once',r)
 assert r['bad_day'][0] is False,r
 assert r['bad_day'][1].startswith('derived date is not text after 0 published day(s)'),r
 assert r['bad_day'][1].endswith('(find the next day)'),r
 assert r['bad_table'][0] is True and r['bad_table'][1]=='snapshot refused: invalid derived table',r
print('PASS')
]]
		require("tests.support.metrics.python_fixture").assert_script(script,
			{ helpers.driver_root(), os.getenv("LUA") or arg[-1] }, "PASS\n")
	end)
end)
