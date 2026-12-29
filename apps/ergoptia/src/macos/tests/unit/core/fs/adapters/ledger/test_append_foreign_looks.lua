--- tests/unit/core/fs/adapters/ledger/test_append_foreign_looks.lua

--- ==============================================================================
--- MODULE: Ledger Append Seen Through Foreign Changes
--- DESCRIPTION:
--- Another program can write the ledger, or put something else in the place of
--- the day journal, between two looks at it. The batch stays pending, nothing is
--- removed, and the trace still names the stage that was reached.
--- ==============================================================================

local helpers = require("tests.helpers")
local LedgerWorld = require("tests.support.core.fs.ledger_world")

local LEDGER, TODAY = LedgerWorld.LEDGER, LedgerWorld.TODAY

local function yes() return true end

--- Flushes one batch; says the result, the clears of the outbox and the stages.
local function flush(Ledger, batch)
	local cleared, stages = 0, {}
	local result = Ledger.flush(LEDGER, batch, function() cleared = cleared + 1; return true end, yes,
		function(stage) stages[#stages + 1] = stage end)
	return result, cleared, stages
end

local function rollover(Ledger, offset)
	return Ledger.rollover(LEDGER, TODAY, offset, "2024-02-29", "2024-03-01", yes, yes)
end

helpers.describe("ledger append: another writer", function()
	helpers.it("completes nothing over bytes appended while the ledger was being read", function()
		LedgerWorld.with(function(world, Ledger)
			world.put_journal(world.receipt({ phase = "pending" }))
			local foreign = false
			world.before.open = function(path, mode)
				if path == LEDGER and mode == "rb" and not foreign then
					foreign = true
					world.edit(LEDGER, "BASEBA")
				end
			end
			local result, cleared = flush(Ledger, "BATCH")
			helpers.assert_eq({ foreign, result, cleared }, { true, false, 0 })
			helpers.assert_eq({ world.ledger(), world.journal().phase }, { "BASEBA", "pending" })
		end)
	end)

	helpers.it("names the write stage when the ledger can no longer be opened", function()
		LedgerWorld.with(function(world, Ledger)
			world.put_journal(world.receipt({ phase = "pending" }))
			world.before.open = function(path)
				if path == LEDGER then return world.reply(nil, "Permission denied") end
			end
			local result, cleared, stages = flush(Ledger, "BATCH")
			helpers.assert_eq({ result, cleared, stages }, { false, 0, { "lock", "journal", "write", "release" } })
		end)
	end)

	helpers.it("does not open a ledger cut below the place of its batch", function()
		LedgerWorld.with(function(world, Ledger)
			world.put_journal(world.receipt({ phase = "pending" }))
			world.edit(LEDGER, "BA")
			local opened = 0
			world.before.open = function(path) if path == LEDGER then opened = opened + 1 end end
			helpers.assert_eq({ (flush(Ledger, "BATCH")), opened, world.ledger() }, { false, 0, "BA" })
		end)
	end)
end)

--- Rolls the day over while one look at the day journal sees something else.
--- @param nth number Look concerned, 0 for none.
--- @return boolean result
--- @return number looks
--- @return string|nil today Day journal left.
local function seen_as_folder(nth)
	local result, today
	local looks = 0
	LedgerWorld.with(function(world, Ledger)
		world.file(TODAY, "abc")
		world.before.symlinkAttributes = function(path)
			if path ~= TODAY then return nil end
			looks = looks + 1
			if looks ~= nth then return nil end
			local node = world.nodes[TODAY]
			return world.reply({ mode = "directory", dev = node.dev, ino = node.ino, size = 3 })
		end
		result = rollover(Ledger, 3)
		today = world.bytes(TODAY)
	end)
	return result, looks, today
end

helpers.describe("ledger rollover: a day journal that is another thing", function()
	helpers.it("is refused at each look that compares it with the one consumed", function()
		local whole, looks, today = seen_as_folder(0)
		helpers.assert_eq({ whole, today }, { true, nil })
		local refused = 0
		for nth = 1, looks do
			local result = seen_as_folder(nth)
			if result == false then refused = refused + 1 end
		end
		-- The path and what it leads to, before the marker is journaled and before the removal;
		-- the other looks resolve the lock or ask whether the removed journal is absent.
		helpers.assert_eq(refused, 4)
	end)

	helpers.it("removes nothing for a journal expected absent, even one that says nothing of itself", function()
		LedgerWorld.with(function(world, Ledger, fs)
			local removed = 0
			local remove = fs.remove_exact
			fs.remove_exact = function(path)
				if path == TODAY then removed = removed + 1; return true end
				return remove(path)
			end
			local classify, asked = fs.classify_no_follow, 0
			fs.classify_no_follow = function(path)
				if path ~= TODAY then return classify(path) end
				asked = asked + 1
				-- Two looks prove the absence, the next two find an entry without identity.
				if asked == 3 or asked == 4 then return { mode = "file" }, "ok" end
				return nil, "absent"
			end
			local result = rollover(Ledger, 0)
			helpers.assert_eq({ result, removed, world.ledger() }, { false, 0, "BASE" })
		end)
	end)
end)
