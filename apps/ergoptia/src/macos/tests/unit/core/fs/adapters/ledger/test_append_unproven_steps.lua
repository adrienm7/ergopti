--- tests/unit/core/fs/adapters/ledger/test_append_unproven_steps.lua

--- ==============================================================================
--- MODULE: Ledger Append Unproven Steps
--- DESCRIPTION:
--- What the ledger owner keeps when a step cannot be proven: typing statistics
--- still in memory are cleared only after their bytes were read back, nothing is
--- admitted over a lock or a journal it did not obtain, and a file put in the
--- ledger's place meanwhile is never written.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local LedgerWorld = require("tests.support.core.fs.ledger_world")

local LEDGER, JOURNAL, TODAY = LedgerWorld.LEDGER, LedgerWorld.JOURNAL, LedgerWorld.TODAY
local MARKER = "\n-- === day rollover 2024-02-29 -> 2024-03-01 ===\n"

local function yes() return true end

--- Flushes one batch, counting the outbox clears and the origins asked.
local function flush(Ledger, batch)
	local seen = { cleared = 0, origins = 0 }
	seen.result = Ledger.flush(LEDGER, batch, function() seen.cleared = seen.cleared + 1; return true end,
		function() seen.origins = seen.origins + 1; return true end)
	return seen
end

local function rollover(Ledger, origin)
	return Ledger.rollover(LEDGER, TODAY, 3, "2024-02-29", "2024-03-01", yes, origin or yes)
end

helpers.describe("ledger append: the outbox", function()
	for name, refuse in pairs({
		["the append is refused"] = function(world) world.before.write = World.refuse(nil, "disk full") end,
		["the append cannot be closed"] = function(world) world.before.close = World.refuse(nil, "disk full") end,
		["the ledger cannot be opened"] = function(world)
			world.before.open = function(path, mode)
				if path == LEDGER and mode == "ab" then return world.reply(nil, "Permission denied") end
			end
		end,
	}) do
		helpers.it("is kept when " .. name, function()
			LedgerWorld.with(function(world, Ledger)
				world.put_journal(world.receipt({ phase = "pending" }))
				refuse(world)
				local seen = flush(Ledger, "BATCH")
				world.before = {}
				helpers.assert_eq({ seen.result, seen.cleared, world.journal().phase }, { false, 0, "pending" })
				seen = flush(Ledger, "BATCH")
				helpers.assert_eq({ seen.result, seen.cleared, world.ledger() }, { true, 1, "BASEBATCH" })
			end)
		end)
	end
end)

helpers.describe("ledger append: the lock", function()
	helpers.it("does nothing while an earlier release is still owed", function()
		LedgerWorld.with(function(world, Ledger, fs)
			local release, refusals = fs.release_write_locks, 2
			fs.release_write_locks = function(group)
				if refusals > 0 then refusals = refusals - 1; return false end
				return release(group)
			end
			helpers.assert_eq(flush(Ledger, "BATCH").result, false, "the release of a written batch is owed")
			local seen = flush(Ledger, "NEXT")
			helpers.assert_eq({ seen.result, seen.cleared, world.ledger() }, { false, 0, "BASEBATCH" })
			helpers.assert_eq(flush(Ledger, "NEXT").result, true)
		end)
	end)

	helpers.it("does nothing without a proven lock on the resolved ledger", function()
		for _, answer in ipairs({
			{ { resolved_paths = { [LEDGER] = LEDGER } }, false },
			{ { resolved_paths = {} }, true },
		}) do
			LedgerWorld.with(function(_, Ledger, fs)
				fs.acquire_write_locks = function() return answer[1], answer[2] end
				fs.release_write_locks = yes
				helpers.assert_eq(flush(Ledger, "").result, false)
			end)
		end
	end)

	helpers.it("refuses an operation asked from inside a cleanup", function()
		LedgerWorld.with(function(world, Ledger, fs)
			local attempts, inner = 0, nil
			fs.write_private_if_unchanged = function()
				return false, "refused", function()
					attempts = attempts + 1
					if attempts == 1 then return false end
					inner = { flush(Ledger, "").result, Ledger.cleanup() }
					return true, true
				end
			end
			helpers.assert_eq({ flush(Ledger, "BATCH").result, attempts }, { false, 1 }, "the cleanup is owed")
			helpers.assert_eq(Ledger.cleanup(), true)
			helpers.assert_eq(inner, { false, false })
			helpers.assert_eq({ flush(Ledger, "").result, world.ledger() }, { true, "BASE" })
		end)
	end)
end)

helpers.describe("ledger append: what stands in the ledger's place", function()
	for name, change in pairs({
		inode = function(node) node.ino = node.ino + 1000 end,
		device = function(node) node.dev = node.dev + 1 end,
	}) do
		helpers.it("is not written when its " .. name .. " is another one behind the same route", function()
			LedgerWorld.with(function(world, Ledger, fs)
				world.put_journal(world.receipt({ phase = "pending" }))
				local classify = fs.classify_no_follow
				fs.classify_no_follow = function(path)
					local value, status, detail = classify(path)
					if path == LEDGER and value then value = { mode = value.mode, dev = value.dev, ino = value.ino, size = value.size }; change(value) end
					return value, status, detail
				end
				local seen = flush(Ledger, "BATCH")
				helpers.assert_eq({ seen.result, seen.cleared, world.ledger() }, { false, 0, "BASE" })
			end)
		end)
	end

	helpers.it("is not admitted when it grew between its size and its content", function()
		LedgerWorld.with(function(world, Ledger, fs)
			local read = fs.read_with_status
			fs.read_with_status = function(path)
				if path == LEDGER then return "BASE+", "ok" end
				return read(path)
			end
			local seen = flush(Ledger, "BATCH")
			helpers.assert_eq({ seen.result, seen.origins, world.journal() }, { false, 0 })
		end)
	end)
end)

helpers.describe("ledger append: a day rollover", function()
	helpers.it("asks nothing over a journal it cannot read", function()
		LedgerWorld.with(function(world, Ledger)
			world.file(TODAY, "day")
			world.file(JOURNAL, "torn")
			local asked = 0
			helpers.assert_eq(rollover(Ledger, function() asked = asked + 1; return true end), false)
			helpers.assert_eq({ asked, world.bytes(JOURNAL), world.bytes(TODAY), world.ledger() }, { 0, "torn", "day", "BASE" })
		end)
	end)

	helpers.it("retires only the day journal its intent names", function()
		for _, today in ipairs({
			{ path = TODAY, resolved = "/w/l/other.log" }, { path = "today.log", resolved = TODAY },
		}) do
			LedgerWorld.with(function(world, Ledger)
				local node = world.file(TODAY, "day")
				today.present, today.dev, today.ino, today.size = true, 7, node.ino, 3
				world.put_journal(world.receipt({ version = 2, kind = "rollover", phase = "pending", batch = MARKER,
					previous_date = "2024-02-29", date = "2024-03-01", consumed_offset = 3, today = today }))
				helpers.assert_eq(Ledger.recover(LEDGER, "", today.path, yes), false)
				helpers.assert_eq({ world.bytes(TODAY), world.ledger() }, { "day", "BASE" })
			end)
		end
	end)

	helpers.it("names the caller's fault for a date that is no text", function()
		LedgerWorld.with(function(_, Ledger)
			for _, dates in ipairs({ { 20240229, "2024-03-01" }, { "2024-02-29", 20240301 }, { "2024-02-29", nil } }) do
				local ok, reason = pcall(Ledger.rollover, LEDGER, TODAY, 3, dates[1], dates[2], yes, yes)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(reason, "invalid rollover ownership")
			end
		end)
	end)
end)

helpers.describe("ledger replacement: the kept tail", function()
	helpers.it("opens the stage once, in binary, and not at all when it is empty", function()
		for _, stage in ipairs({ { "", {} }, { "x", { "rb" } } }) do
			LedgerWorld.with(function(world, Ledger)
				world.file(LedgerWorld.STAGE, stage[1])
				local modes = {}
				world.before.open = function(path, mode)
					if path == LedgerWorld.STAGE then modes[#modes + 1] = mode end
				end
				local outcome, reason = Ledger.replace(LEDGER, LedgerWorld.STAGE, 4, #stage[1])
				helpers.assert_eq({ outcome, reason }, stage[1] == "" and { nil, "stage-unreadable" } or { "done" })
				helpers.assert_eq(modes, stage[2])
			end)
		end
	end)
end)

return true
