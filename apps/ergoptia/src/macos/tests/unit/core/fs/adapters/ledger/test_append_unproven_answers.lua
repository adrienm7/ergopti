--- tests/unit/core/fs/adapters/ledger/test_append_unproven_answers.lua

--- ==============================================================================
--- MODULE: Ledger Append Unproven Answers
--- DESCRIPTION:
--- An answer that reads like a success is not one: a write reported as failed, or
--- raised, keeps the batch pending even when its bytes are there, the text of a
--- raised read is never taken for the ledger's own, and a replacement that is not
--- a file, or a journal no driver wrote, is named for what it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local LedgerWorld = require("tests.support.core.fs.ledger_world")

local LEDGER, STAGE, TODAY = LedgerWorld.LEDGER, LedgerWorld.STAGE, LedgerWorld.TODAY
local BATCH = "BATCH"

local function yes() return true end

--- Opens the ledger through a stream whose one method answers something else.
--- @param world table The in-memory world.
--- @param mode string Mode of the opens concerned.
--- @param method string Method replaced.
--- @param answer function Receives the wrapping stream, the real one and the arguments.
local function through(world, mode, method, answer)
	local open = world.io_open
	world.io_open = function(path, wanted, ...)
		local stream, reason = open(path, wanted, ...)
		if not stream or path ~= LEDGER or wanted ~= mode then return stream, reason end
		local wrapper = {}
		for _, name in ipairs({ "read", "write", "seek", "close" }) do
			wrapper[name] = function(_, ...) return stream[name](stream, ...) end
		end
		wrapper[method] = function(self, ...) return answer(self, stream, ...) end
		return wrapper
	end
end

--- Flushes the batch the journal already owes, and says what became of it.
local function flush(world, Ledger)
	local cleared = 0
	local result = Ledger.flush(LEDGER, BATCH, function() cleared = cleared + 1; return true end, yes)
	return { result, cleared, world.journal().phase }
end

helpers.describe("ledger append: answers that prove nothing", function()
	for name, answer in pairs({
		["reports a failure"] = function(_, stream, bytes)
			stream:write(bytes)
			return nil, "input/output error"
		end,
		["raises its own stream"] = function(self, stream, bytes)
			stream:write(bytes)
			error(self, 0)
		end,
	}) do
		helpers.it("keeps the batch pending when a complete write " .. name, function()
			LedgerWorld.with(function(world, Ledger)
				world.put_journal(world.receipt({ phase = "pending" }))
				local open = world.io_open
				through(world, "ab", "write", answer)
				helpers.assert_eq(flush(world, Ledger), { false, 0, "pending" })
				helpers.assert_eq(world.ledger(), "BASEBATCH")
				world.io_open = open
				helpers.assert_eq(flush(world, Ledger), { true, 1, "settled" }, "the next flush finds the bytes")
				helpers.assert_eq(world.ledger(), "BASEBATCH", "and does not write them twice")
			end)
		end)
	end

	helpers.it("never takes the text of a raised read for the ledger's bytes", function()
		LedgerWorld.with(function(world, Ledger)
			world.file(LEDGER, "BASEOTHER")
			world.put_journal(world.receipt({ phase = "pending" }))
			through(world, "rb", "read", function() error(BATCH, 0) end)
			helpers.assert_eq(flush(world, Ledger), { false, 0, "pending" })
		end)
	end)
end)

helpers.describe("ledger replacement: what it refuses by name", function()
	--- The outcome and the reason of one replacement of the whole ledger.
	local function replace(arrange)
		local answer
		LedgerWorld.with(function(world, Ledger)
			local size = arrange(world)
			answer = table.pack(Ledger.replace(LEDGER, STAGE, 4, size))
			helpers.assert_eq(world.ledger(), "BASE")
		end)
		return answer
	end

	helpers.it("a stage that is a folder is not verified, whatever its size", function()
		local answer = replace(function(world)
			world.directory(STAGE)
			return world.fs.symlinkAttributes(STAGE).size
		end)
		helpers.assert_eq(answer, table.pack(nil, "stage-not-verified"))
	end)

	helpers.it("a pending rollover whose day journal has no absolute place is no journal", function()
		local answer = replace(function(world)
			world.file(STAGE, "REWRITTEN")
			world.put_journal(world.receipt({ version = 2, kind = "rollover", phase = "pending", consumed_offset = 0,
				previous_date = "2024-02-29", date = "2024-03-01",
				batch = "\n-- === day rollover 2024-02-29 -> 2024-03-01 ===\n",
				today = { path = TODAY, resolved = "l/today.log", present = false } }))
			return 9
		end)
		helpers.assert_eq(answer, table.pack(nil, "journal-unreadable"))
	end)
end)
