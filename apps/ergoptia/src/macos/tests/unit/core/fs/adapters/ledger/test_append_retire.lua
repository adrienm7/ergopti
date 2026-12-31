--- tests/unit/core/fs/adapters/ledger/test_append_retire.lua

--- ==============================================================================
--- MODULE: Ledger Append Retire
--- DESCRIPTION:
--- A purge removes the settled journal, which keeps the last batch in clear. A
--- journal whose batch is still owed, or that cannot be read, stays: without it
--- the batch would be written twice or lost.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local LedgerWorld = require("tests.support.core.fs.ledger_world")

local returns = World.assert_returns
local pack = table.pack
local LEDGER, JOURNAL = LedgerWorld.LEDGER, LedgerWorld.JOURNAL

local function yes() return true end

helpers.describe("LedgerAppend.retire", function()
	helpers.it("removes a settled journal and nothing else", function()
		LedgerWorld.with(function(world, Ledger)
			returns(pack(Ledger.retire(LEDGER)), true)
			world.put_journal(world.receipt())
			returns(pack(Ledger.retire(LEDGER)), true)
			helpers.assert_eq({ world.bytes(JOURNAL), world.ledger() }, { nil, "BASE" })
			-- The next append admits the ledger by reading it once.
			local origins = {}
			returns(pack(Ledger.flush(LEDGER, "NEXT", yes, function(content)
				origins[#origins + 1] = content
				return true
			end)), true)
			helpers.assert_eq({ origins, world.ledger() }, { { "BASE" }, "BASENEXT" })
		end)
	end)

	helpers.it("keeps a journal whose batch is owed, or that it cannot read", function()
		LedgerWorld.with(function(world, Ledger)
			world.put_journal(world.receipt({ phase = "pending" }))
			returns(pack(Ledger.retire(LEDGER)), false)
			helpers.assert_eq(world.journal().phase, "pending")
			world.edit(JOURNAL, "damaged")
			returns(pack(Ledger.retire(LEDGER)), false)
			helpers.assert_eq(world.bytes(JOURNAL), "damaged")
		end)
	end)

	helpers.it("answers false when the journal stays on the disk", function()
		LedgerWorld.with(function(world, Ledger)
			world.put_journal(world.receipt())
			world.before.remove = World.refuse(nil, "denied")
			returns(pack(Ledger.retire(LEDGER)), false)
			helpers.assert_eq(world.journal().phase, "settled")
		end)
	end)
end)

return true
