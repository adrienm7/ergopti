--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_safety_copy.lua

--- ==============================================================================
--- MODULE: A Purge And The Safety Copy
--- DESCRIPTION:
--- The copy kept in the folder the user chose holds what a purge erased until
--- this Mac's rewritten data.sql replaces it there: at once when it can, later
--- when it cannot, also with the metrics off, and never silently.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, row = World.PURGED, World.row
local SIBLING = "qzjwkvsibling"
local PENDING = "dialog.metrics.backup_purge_pending"
local TYPE = { "type", rows = { row(World.BEFORE, PURGED), row(World.LATER, "keptstored") } }

--- Runs a case whose first device has a safety copy holding the typed text.
local function with_copy(body)
	World.with(function(world)
		assert(os.execute("mkdir '" .. world.temporary .. "/cloud'"))
		world.run({ device = "b", steps = { { "type", rows = { row(World.BEFORE, SIBLING) } } } })
		world.run({ copy = true, steps = { TYPE, { "copy" } } })
		function world.copied(device, folder)
			return World.read(world.temporary .. "/" .. (folder or "cloud") .. "/metrics/by_device/" .. world.ids[device] .. "/data.sql")
		end
		function world.unplug() assert(os.rename(world.temporary .. "/cloud", world.temporary .. "/cloud.away")) end
		function world.plug() assert(os.rename(world.temporary .. "/cloud.away", world.temporary .. "/cloud")) end
		helpers.assert_true(world.copied("a"):find(PURGED, 1, true) ~= nil, "the copy holds the text before the purge")
		body(world)
	end)
end

--- The copy is the file as the purge left it, and nothing is owed any more.
local function assert_refreshed(world, outcome, runs)
	helpers.assert_true(world.ledger("a"):find(PURGED, 1, true) == nil, "data.sql holds the purged text")
	helpers.assert_eq(world.copied("a"), world.ledger("a"))
	helpers.assert_eq({ outcome.copies, outcome.owed }, { runs, false })
end

helpers.describe("the safety copy after a purge asked here", function()
	helpers.it("gets this Mac's rewritten file once, and nothing else of the folder changes", function()
		with_copy(function(world)
			World.append(world.temporary .. "/cloud/export.metrics-transfer", PURGED)
			local outcome = world.run({ copy = true, steps = { { "purge" } } })
			assert_refreshed(world, outcome, 1)
			helpers.assert_eq(outcome.replies, { { ok = true } })
			helpers.assert_eq(outcome.notices, {})
			helpers.assert_true(world.copied("b"):find(SIBLING, 1, true) ~= nil, "the other device's file is its own to rewrite")
			helpers.assert_eq(World.read(world.temporary .. "/cloud/export.metrics-transfer"), PURGED)
			helpers.assert_eq(world.run({ copy = true }).copies, 0, "a covered purge is not told again")
		end)
	end)

	helpers.it("is told again by the next start when a stop came before the purge was recorded", function()
		with_copy(function(world)
			helpers.assert_eq(world.run({ copy = true, stop_at_copy = true, steps = { { "purge" } } }).stopped, true)
			helpers.assert_true(world.copied("a"):find(PURGED, 1, true) ~= nil, "the copy was not refreshed yet")
			local resumed = world.run({ copy = true })
			helpers.assert_eq(resumed.replacements, 0, "data.sql had nothing left to erase")
			assert_refreshed(world, resumed, 1)
		end)
	end)

	helpers.it("keeps the purge unfinished while the refresh cannot be recorded", function()
		with_copy(function(world)
			local refused = world.run({ copy = true, refuse_copy_state = true, steps = { { "purge" } } })
			helpers.assert_eq(#refused.replies, 1, "the page gets one answer")
			helpers.assert_true(refused.replies[1].state ~= nil, "the purge is not reported finished")
			helpers.assert_eq(refused.copies, 0)
			assert_refreshed(world, world.run({ copy = true }), 1)
		end)
	end)

	helpers.it("stays owed while the folder is away, says so once, also after a restart", function()
		with_copy(function(world)
			world.unplug()
			local away = world.run({ copy = true, steps = { { "purge" } } })
			helpers.assert_eq({ away.owed, away.notices }, { true, { PENDING } })
			helpers.assert_eq(away.replies, { { ok = true } }, "this Mac's own files are done")
			local restarted = world.run({ copy = true, off = true })
			helpers.assert_eq({ restarted.owed, restarted.notices, restarted.folder_made }, { true, {}, false })
			world.plug()
			assert_refreshed(world, world.run({ copy = true, off = true }), 1)
		end)
	end)

	helpers.it("does nothing when no folder was chosen", function()
		World.with(function(world)
			local outcome = world.run({ copy = true, steps = { TYPE, { "purge" } } })
			helpers.assert_eq({ outcome.replies, outcome.copies, outcome.owed, outcome.notices }, { { { ok = true } }, 0, false, {} })
		end)
	end)
end)

helpers.describe("the safety copy after a purge of another device", function()
	helpers.it("is refreshed once this Mac rewrote its own file", function()
		with_copy(function(world)
			world.run({ device = "b", steps = { { "purge" } } })
			helpers.assert_true(world.copied("a"):find(PURGED, 1, true) ~= nil)
			assert_refreshed(world, world.run({ copy = true }), 1)
			helpers.assert_true(world.copied("b"):find(SIBLING, 1, true) ~= nil, "only this Mac's file is replaced")
		end)
	end)

	helpers.it("is refreshed with the metrics off, before the engine attached anything", function()
		with_copy(function(world)
			world.run({ device = "b", steps = { { "purge" } } })
			local off = world.run({ copy = true, off = true })
			assert_refreshed(world, off, 1)
			for _, line in ipairs(off.logs) do helpers.assert_true(line:find("^error ") == nil, line) end
			helpers.assert_eq(world.run({ copy = true, off = true }).copies, 0, "a covered purge is not told again")
		end)
	end)

	helpers.it("stays owed with the metrics off while the vault is closed, until a later start", function()
		with_copy(function(world)
			world.run({ device = "b", steps = { { "purge" } } })
			local closed = world.run({ copy = true, off = true, vault_locked = true })
			helpers.assert_eq({ closed.copies, closed.owed, closed.notices }, { 0, true, { PENDING } })
			assert_refreshed(world, world.run({ copy = true, off = true }), 1)
		end)
	end)

	helpers.it("is refreshed with the metrics off as soon as its folder is back", function()
		with_copy(function(world)
			world.run({ device = "b", steps = { { "purge" } } })
			world.unplug()
			local off = world.run({ copy = true, off = true, plug = true })
			helpers.assert_eq(off.notices, { PENDING })
			assert_refreshed(world, off, 2)
		end)
	end)
end)
