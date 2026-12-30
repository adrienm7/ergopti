--- tests/unit/metrics/engine/reader/test_rebuild_publication_sqlite.lua

--- ==============================================================================
--- MODULE: Every Rebuilt Day Is Published, On A Real SQLite
--- DESCRIPTION:
--- A rebuild replaces the statistics of one device, day by day, in every table.
--- No rebuilt day may be skipped, whichever side holds it, and no other device
--- may lose a row.
--- ==============================================================================

local function child()
	local driver, temporary = assert(arg[1]), assert(arg[2])
	local shared = driver .. "/../_shared"
	package.path = driver .. "/?.lua;" .. driver .. "/?/init.lua;" .. shared .. "/?.lua;" .. shared
		.. "/?/init.lua;" .. package.path
	require("tests.lua.core_lifecycle.driver_tests").install(driver)
	local json = require("core.text.engine.json")
	local sqlite = require("tests.support.metrics.python_fixture").sqlite_over_stdio()
	local Snapshot = require("metrics.engine.reader.rebuild_snapshot")

	local owner = assert(sqlite.open(temporary .. "/canonical.sqlite"))
	assert(owner:exec([[
CREATE TABLE days(device_id TEXT, date TEXT, c INTEGER, PRIMARY KEY(device_id, date));
CREATE TABLE words(device_id TEXT, date TEXT, token TEXT, c INTEGER, PRIMARY KEY(device_id, date, token));
CREATE TABLE progress(offset INTEGER);
INSERT INTO progress VALUES(0);
INSERT INTO days VALUES('m','2026-01-03',30),('m','2026-01-05',50),('w','2026-01-01',11),('w','2026-01-09',99);
INSERT INTO words VALUES('m','2026-01-05','old',5),('w','2026-01-05','kept',6);]]) == sqlite.OK, owner:errmsg())
	local function listed(sql)
		local found = {}
		for row in owner:nrows(sql) do found[#found + 1] = row.line end
		return table.concat(found, " ")
	end
	local lease = { acquire = function() return true end, release = function() return true end }
	local function open()
		return assert(Snapshot.open(owner, sqlite, { "days", "words" }, function() return owner end, nil,
			function() return 0 end, nil, lease))
	end

	local snapshot = open()
	assert(snapshot.db:exec([[
INSERT INTO temp.days VALUES('m','2026-01-01',1),('m','2026-01-02',2),('m','2026-01-05',5),('w','2026-01-02',77);
INSERT INTO temp.words VALUES('m','2026-01-04','it''s',4),('m','2026-01-04','to',3),('m','2026-01-07','late',7);]])
		== sqlite.OK, snapshot.db:errmsg())
	local published, witness, poisoned, detail = Snapshot.publish(snapshot, "'m'", "UPDATE progress SET offset=42;")
	local result = { kind = "done", published = published, poisoned = poisoned,
		days_published = published and detail.days or detail, longest = published and detail.longest_ns,
		witnessed = published and Snapshot.same(witness, Snapshot.witness(owner)),
		days = listed("SELECT device_id||substr(date,9)||'='||c AS line FROM days ORDER BY device_id,date"),
		words = listed("SELECT device_id||substr(date,9)||token||'='||c AS line FROM words ORDER BY device_id,date,token"),
		offset = listed("SELECT offset AS line FROM progress") }
	assert(Snapshot.close(snapshot))

	-- A cursor that cannot be stored: the days are in, the caller is told so.
	snapshot = open()
	assert(snapshot.db:exec("INSERT INTO temp.days VALUES('m','2026-02-01',8);") == sqlite.OK)
	local accepted, _, unsafe, refusal = Snapshot.publish(snapshot, "'m'", "UPDATE missing SET offset=43;")
	result.cursor = { accepted, unsafe, refusal }
	result.after_cursor = listed("SELECT device_id||substr(date,6)||'='||c AS line FROM days WHERE device_id='m'")
	assert(Snapshot.close(snapshot))
	assert(owner:close() == sqlite.OK)
	print(json.encode(result))
end
if arg and arg[0] and arg[0]:match("test_rebuild_publication_sqlite%.lua$") then child(); os.exit(true, true) end

local helpers = require("tests.helpers")

helpers.describe("a rebuilt partition over a real SQLite", function()
	helpers.it("publishes every day either side holds, and leaves the other device alone", function()
		local script = [[
import importlib.util,sys,tempfile
from pathlib import Path
root=Path(sys.argv[1]).resolve()
spec=importlib.util.spec_from_file_location('rebuild_bridge',root/'tests/support/keystats/rebuild_sqlite_bridge.py')
bridge=importlib.util.module_from_spec(spec);spec.loader.exec_module(bridge)
with tempfile.TemporaryDirectory(prefix='rebuild-publication-') as tmp:
 r=bridge.run_fixture(sys.argv[2],Path(sys.argv[3]).resolve(),root,tmp)
 assert r['published'] is True and r['poisoned'] is False,r
 assert r['days_published']==6,('days 1 to 5 and 7',r)
 assert r['longest']==0,('no time passed on this clock',r)
 assert r['days']=='m01=1 m02=2 m05=5 w01=11 w09=99',r
 assert r['words']=="m04it's=4 m04to=3 m07late=7 w05kept=6",r
 assert int(r['offset'])==42 and r['witnessed'] is True,r
 assert r['cursor'][:2]==[False,False],r
 assert r['cursor'][2].startswith('cursor publication refused: '),r
 assert r['cursor'][2].endswith(' published day(s) (publish the cursor)'),r
 assert r['after_cursor']=='m02-01=8',r
print('PASS')
]]
		require("tests.support.metrics.python_fixture").assert_script(script,
			{ helpers.driver_root(), os.getenv("LUA") or arg[-1] }, "PASS\n")
	end)
end)
