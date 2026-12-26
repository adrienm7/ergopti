--- tests/unit/metrics/engine/privacy/vault/test_pass_bookkeeping.lua

--- ==============================================================================
--- MODULE: Vault Pass Bookkeeping Tests (Linux)
--- DESCRIPTION:
--- Answers for what the daemon is told about the pass that seals rows stored
--- before the vault: when data.sql must be written again, when the folder counts
--- as sealed, and what a store that refuses a write leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")

local MODULE = "metrics.engine.privacy.vault_pass"
local META = require("metrics.engine.privacy.vault_data").migration.ledger_meta

--- A store of meta keys and an open (or absent) keyring.
local function world(body)
	local state = { meta = {}, writes = {}, refuse = false, folder = "folder-1", keyring = true }
	local writer = {
		get_meta = function(key) return state.meta[key] end,
		set_meta = function(key, value)
			state.writes[#state.writes + 1] = { key, value }
			if state.refuse then return false end
			state.meta[key] = value
			return true
		end,
	}
	local vault = { keyring = function()
		if not state.keyring then return nil end
		return { active = function()
			if not state.folder then return nil end
			return "key", state.folder
		end }
	end }
	Isolated.with(MODULE, {
		["metrics.engine.journal.sqlite_writer"] = writer,
		["metrics.engine.privacy.vault"] = vault,
		["metrics.engine.ledger"] = { VAULT_META = META },
	}, function(Pass, lines) body(Pass, state, lines) end)
end

helpers.describe("vault pass: a seal of the whole folder", function()
	helpers.it("asks for data.sql once, records it once written, and never asks again", function()
		world(function(Pass, state, lines)
			helpers.assert_eq(Pass.is_settled(), false)
			helpers.assert_eq(Pass.is_sealed(), false)
			helpers.assert_eq(Pass.take_rebuild(false), false, "an unfinished migration rewrites nothing")
			helpers.assert_eq(Pass.take_rebuild(true), true)
			helpers.assert_eq(Pass.take_rebuild(true), false, "one regeneration at a time")
			helpers.assert_eq(Pass.is_settled(), false, "data.sql is not written yet")
			Pass.ledger_written()
			helpers.assert_eq(state.meta[META], "folder-1")
			helpers.assert_eq(Pass.is_settled(), true)
			helpers.assert_eq(Pass.is_sealed(), true)
			helpers.assert_eq(Isolated.count(lines, "info", "sealed by the vault"), 1)
			helpers.assert_eq(Isolated.count(lines, "info", "[" .. MODULE .. "]"), 1, "the log names this module")
			helpers.assert_eq(Pass.take_rebuild(true), false)
			Pass.ledger_written()
			helpers.assert_eq(#state.writes, 1, "nothing left to record")
		end)
	end)

	helpers.it("takes a folder sealed by an earlier run as settled without a rewrite", function()
		world(function(Pass, state)
			state.meta[META] = "folder-1"
			helpers.assert_eq(Pass.take_rebuild(true), false)
			helpers.assert_eq(Pass.is_settled(), true)
		end)
	end)

	helpers.it("answers not sealed without a vault, without a folder key, or for another folder", function()
		world(function(Pass, state)
			state.meta[META] = "folder-0"
			helpers.assert_eq(Pass.is_sealed(), false, "sealed under another folder key")
			state.folder = nil
			state.meta[META] = nil
			helpers.assert_eq(Pass.is_sealed(), false, "a locked vault")
			helpers.assert_eq(Pass.take_rebuild(true), false)
			state.keyring = false
			helpers.assert_eq(Pass.is_sealed(), false, "no vault")
			helpers.assert_eq(Pass.take_rebuild(true), false)
		end)
	end)

	helpers.it("does not count data.sql as sealed when the store refuses the record", function()
		world(function(Pass, state, lines)
			assert(Pass.take_rebuild(true))
			state.refuse = true
			Pass.ledger_written()
			helpers.assert_eq(Pass.is_settled(), false)
			helpers.assert_eq(Isolated.count(lines, "info", "sealed by the vault"), 0)
			state.refuse = false
			Pass.ledger_written()
			helpers.assert_eq(Pass.is_settled(), true)
		end)
	end)

	helpers.it("forgets the progress of the former ledger", function()
		world(function(Pass)
			assert(Pass.take_rebuild(true))
			Pass.ledger_written()
			Pass.reset()
			helpers.assert_eq(Pass.is_settled(), false)
			Pass.ledger_written()
			helpers.assert_eq(Pass.is_settled(), false)
		end)
	end)
end)

helpers.describe("vault pass: rows stored in clear", function()
	helpers.it("takes the seal away right after a new ledger was opened", function()
		world(function(Pass, state)
			state.meta[META] = "folder-1"
			Pass.reset()
			Pass.recording_in_clear()
			helpers.assert_eq(state.meta[META], "")
		end)
	end)

	helpers.it("asks for no rewrite of a sealed folder once the vault is locked again", function()
		world(function(Pass, state)
			assert(Pass.take_rebuild(true))
			Pass.ledger_written()
			state.folder = nil
			helpers.assert_eq(Pass.take_rebuild(true), false)
		end)
	end)

	helpers.it("takes the recorded seal away once, so the next opening writes data.sql again", function()
		world(function(Pass, state)
			assert(Pass.take_rebuild(true))
			Pass.ledger_written()
			Pass.recording_in_clear()
			helpers.assert_eq(state.meta[META], "")
			helpers.assert_eq(Pass.is_settled(), false)
			helpers.assert_eq(Pass.is_sealed(), false)
			state.meta[META] = "folder-1"
			Pass.recording_in_clear()
			helpers.assert_eq(state.meta[META], "folder-1", "asked once until the next pass")
			local writes = #state.writes
			Pass.request(function() return true end)
			Pass.recording_in_clear()
			helpers.assert_eq(#state.writes, writes + 1, "a new pass makes the next clear row count again")
		end)
	end)

	helpers.it("writes nothing when no seal was recorded", function()
		world(function(Pass, state)
			Pass.recording_in_clear()
			helpers.assert_eq(#state.writes, 0)
		end)
		world(function(Pass, state)
			state.meta[META] = ""
			Pass.recording_in_clear()
			helpers.assert_eq(#state.writes, 0)
		end)
	end)

	helpers.it("tries again when the store refuses to take the seal away", function()
		world(function(Pass, state)
			state.meta[META] = "folder-1"
			state.refuse = true
			Pass.recording_in_clear()
			state.refuse = false
			Pass.recording_in_clear()
			helpers.assert_eq(state.meta[META], "")
		end)
	end)
end)

helpers.describe("vault pass: a pass that cannot start yet", function()
	helpers.it("stays due until it starts, then no longer", function()
		world(function(Pass)
			local calls, ready = 0, false
			local function start() calls = calls + 1 return ready end
			Pass.retry(start)
			helpers.assert_eq(calls, 0, "nothing was asked")
			Pass.request(start)
			Pass.retry(start)
			ready = true
			Pass.retry(start)
			helpers.assert_eq(calls, 3)
			Pass.retry(start)
			helpers.assert_eq(calls, 3)
		end)
	end)

	helpers.it("is no longer due after a reset", function()
		world(function(Pass)
			local calls = 0
			local function start() calls = calls + 1 return false end
			Pass.request(start)
			Pass.reset()
			Pass.retry(start)
			helpers.assert_eq(calls, 1)
		end)
	end)
end)
