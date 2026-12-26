--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_cleans_sources.lua

--- ==============================================================================
--- MODULE: A Purge Cleans The Journal Sources
--- DESCRIPTION:
--- today.log, today.log.sealed and the last batch kept beside data.sql hold typed
--- text too: they are cleaned before data.sql, and nothing purged comes back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, row = World.PURGED, World.row

helpers.describe("the files data.sql is fed from", function()
	helpers.it("are cleaned before data.sql is replaced", function()
		World.with(function(world)
			world.run({ steps = { { "type", rows = { row(World.BEFORE, PURGED) } } } })
			local folder = world.folder()
			helpers.assert_true(World.read(folder .. "today.log"):find(PURGED, 1, true) ~= nil)
			helpers.assert_true(World.read(folder .. "data.sql.append-journal.json"):find(PURGED, 1, true) ~= nil)
			local outcome = world.run({ watch_word = PURGED, steps = { { "purge" } } })
			helpers.assert_true(outcome.replacements > 0, "data.sql is replaced")
			helpers.assert_eq(outcome.unclean_at_replace, {}, "sources still holding the word at the replacement")
			helpers.assert_eq(world.holding(PURGED), {}, "files still holding the purged word")
		end)
	end)

	helpers.it("never give back a row set aside before the purge", function()
		World.with(function(world)
			world.run({})
			local envelope = require("metrics.engine.privacy.text_crypto")
			World.append(world.folder() .. "today.log.sealed", require("core.text.engine.json").encode({
				type = "typing", timestamp = World.BEFORE, app = "Editor", _sealed = 1,
				text = envelope.MARKER .. envelope.SEPARATOR .. "unopened" }) .. "\n")
			world.run({ steps = { { "purge" } } })
			-- The vault opens afterwards: what was set aside can now be read.
			local outcome = world.run({ vault_word = PURGED,
				steps = { { "type", rows = { row(World.LATER, "keptvault") } } } })
			helpers.assert_eq(outcome.rows, { "keptvault" })
			helpers.assert_eq(world.holding(PURGED), {}, "the purged row came back")
		end)
	end)
end)
