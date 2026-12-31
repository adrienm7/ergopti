--- tests/unit/metrics/engine/journal/id_repair/test_replaced_ledger_other_mac.lua

--- ==============================================================================
--- MODULE: Another Mac After A Purge And A Replaced History File
--- DESCRIPTION:
--- When the history file of one Mac is replaced, a second one reads it again from
--- its start. What the second Mac counted itself since the purge must stay.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

--- The characters the second Mac counted on its own.
local function counted(world)
	local pipe = assert(io.popen("python3 - '" .. world.temporary .. "' '" .. world.ids.b .. [[' <<'PY'
import glob,sqlite3,sys
db=sqlite3.connect(glob.glob(sys.argv[1]+'/cache-b/*/db.sqlite')[0])
print(db.execute('select coalesce(sum(chars),0) from agg_app_day where device_id=?',(sys.argv[2],)).fetchone()[0])
PY]]))
	local answer = pipe:read("a")
	pipe:close()
	return tonumber(answer)
end

--- What the second Mac holds of the first one's system rows.
local function actions(world)
	local pipe = assert(io.popen("python3 - '" .. world.temporary .. "' '" .. world.ids.a .. [[' <<'PY'
import glob,sqlite3,sys
db=sqlite3.connect(glob.glob(sys.argv[1]+'/cache-b/*/db.sqlite')[0])
for row in db.execute('select action from events_system where device_id=? order by action',(sys.argv[2],)): print(row[0])
PY]]))
	local found = {}
	for line in pipe:lines() do found[#found + 1] = line end
	pipe:close()
	return found
end

--- Writes the first Mac's file again.
local function replace(path, content)
	local file = assert(io.open(path, "wb"))
	file:write(content)
	file:close()
end

--- The first Mac purges, the second one reads that, then types on the same day.
--- @return integer counted The characters the second Mac counted since.
local function typed_after_a_purge(world)
	world.run({ steps = { { "type", rows = { World.row(World.BEFORE, "gone") } }, { "purge" } } })
	world.run({ steps = { { "type", rows = { World.row(World.LATER, "kept") } } } })
	world.run({ device = "b" })
	-- Typed on the second Mac on the day of the purge, after it: its last instant
	world.run({ device = "b", steps = { { "type", rows = { World.row(os.date("%Y-%m-%d 23:59:59.999"), "mine") } } } })
	local before = counted(world)
	helpers.assert_true(before > 0, "the row typed after the purge is counted")
	return before
end

helpers.describe("another Mac whose ledger is read again from its start", function()
	helpers.it("keeps the statistics this Mac counted since the purge", function()
		World.with(function(world)
			local before = typed_after_a_purge(world)
			-- The vault pass, a purge or the repair of the first Mac replaces its file
			local path = world.folder("a") .. "data.sql"
			local ledger = World.read(path)
			replace(path, (ledger:gsub("(%-%- === ingest batch %d+)%-", "%1 ", 1)))
			world.run({ device = "b" })
			helpers.assert_eq(counted(world), before)
		end)
	end)

	helpers.it("shows the row that takes the number of the purge, and applies the purge once", function()
		World.with(function(world)
			local before = typed_after_a_purge(world)
			-- The repaired file numbers the purge otherwise, and gives its number to another row
			local path = world.folder("a") .. "data.sql"
			local ledger = World.read(path)
			local purge = assert(ledger:match("INSERT OR IGNORE INTO events_system [^\n]*'metrics_purge'[^\n]*"))
			local head, id, tail = purge:match("^(.-VALUES %('[^']+', )(%d+)(.*)$")
			local sleep = (head .. id .. tail):gsub("'metrics_purge'", "'sleep'"):gsub("'%d%d%d%d%-%d%d%-%d%d ", "'2099-01-03 ", 1)
			replace(path, (ledger:gsub("[^\n]*'metrics_purge'[^\n]*", function()
				return head .. "900" .. tail .. "\n" .. sleep
			end, 1)))
			world.run({ device = "b" })
			world.run({ device = "b" })
			helpers.assert_eq({ counted(world), actions(world) }, { before, { "metrics_purge", "sleep" } })
		end)
	end)
end)
