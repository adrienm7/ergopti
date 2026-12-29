--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_unreadable_ledger.lua

--- ==============================================================================
--- MODULE: Regression - an unreadable ledger is not an empty one
--- DESCRIPTION:
--- A refused read was taken for the end of the file. With the metrics off, a
--- ledger that could not be read then counted as holding no purge, was recorded
--- as covered, and this Mac kept the text another device had purged; a rewrite
--- under way never ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rewrite = require("metrics.engine.journal.purge_rewrite")
local World = require("tests.support.metrics.purge_ledger_world")

local STEPS = 50

--- Ports whose ledger answers a refused read, as ledger_rewrite_files does.
local function unreadable()
	local files = { read = function() return nil end, write = function() return true end, discard = function() end }
	function files.publish() error("a ledger that was not read was published") end
	return { files = files, purges = {}, budget_ms = 1000, now_ms = function() return 0 end,
		is_idle = function() return true end }
end

--- @return string status The first answer that is not "more", or "more" when none came.
local function last_answer(job)
	local status
	for _ = 1, STEPS do
		status = job.step()
		if status ~= "more" then break end
	end
	return status
end

helpers.describe("a ledger that cannot be read", function()
	helpers.it("fails the search for its purges", function()
		helpers.assert_eq(last_answer(Rewrite.tombstones(unreadable())), "failed")
	end)

	helpers.it("fails the rewrite", function()
		helpers.assert_eq(last_answer(Rewrite.new(unreadable())), "failed")
	end)

	helpers.it("still has its purge applied by the next start with the metrics off", function()
		World.with(function(world)
			world.run({ steps = { { "type", rows = { World.row(World.BEFORE, World.PURGED) } } } })
			world.run({ device = "b", steps = { { "purge" } } })
			-- A new day emptied the journal: only the ledger still names the purge
			assert(os.remove(world.folder("b") .. "today.log"))
			local ledger = world.folder("b") .. "data.sql"
			assert(os.execute("chmod 000 '" .. ledger .. "'"))
			world.run({ off = true })
			assert(os.execute("chmod 600 '" .. ledger .. "'"))
			world.run({ off = true })
			helpers.assert_eq(world.holding(World.PURGED), {}, "files still holding the purged word")
		end)
	end)
end)
