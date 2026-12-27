--- tests/unit/keyboard/engine/layers/test_scope_layer_inverse.lua

--- ==============================================================================
--- MODULE: Navigation Layer Scope Participant (macOS)
--- DESCRIPTION:
--- « Restore recommended values » creates layers.toml when there is none, and
--- the scope that asked for it can still take it back, then put it back. These
--- tests hold the one promise that matters to a person: only the file Ergopti
--- created itself is ever removed, and only the file it removed is written again.
---
--- COVERAGE:
--- 1. Removing the import tells an unreadable, changed, refused and unverified
---    file apart, and touches none of them.
--- 2. Only an accepted scope that created the file has an inverse, once.
--- Putting the file back is test_scope_layer_restoration.lua.
---
--- The writer, the preset and the navigation layer are the real modules; the
--- file adapter is a disk in memory whose answers a case scripts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.scope_layer_fixture")

local PATH, OWN = Fixture.PATH, Fixture.OWN
local with_scope, answer = Fixture.with, Fixture.answer





-- =============================
-- =============================
-- ======= 1/ The import =======
-- =============================
-- =============================

helpers.describe("macOS recommended layer import of a scope", function()
	helpers.it("creates the preset once, and says what it created", function()
		with_scope(function(scope, world)
			local import = scope.import()
			helpers.assert_nil(import.receipt(), "nothing was imported yet")
			helpers.assert_eq(answer(import.restore), { true }, "nothing imported, nothing to undo")
			helpers.assert_eq(answer(import.prepare), { true })
			helpers.assert_eq(world.content, world.preset)
			helpers.assert_eq(import.receipt(), { status = "imported", path = PATH, content = world.preset })
			helpers.assert_eq(answer(import.prepare), { false, "navigation-layer-import-already-prepared" })
			helpers.assert_eq(world.writes, 1)
			helpers.assert_eq(answer(import.restore), { true })
			helpers.assert_nil(world.content, "the refused scope takes its own file back")
		end)
	end)

	helpers.it("retries the cleanup of a refused creation before it calls it undone", function()
		with_scope(function(scope, world)
			local cleanup = Fixture.pending_cleanup(false)
			world.write = function() return false, "lock refused", cleanup.run end
			local import = scope.import()
			helpers.assert_eq(answer(import.prepare), { false, "nav-layer-import-failed" })
			helpers.assert_nil(import.receipt())
			helpers.assert_eq(answer(import.restore), { false, "lock still held" })
			cleanup.settles = true
			helpers.assert_eq(answer(import.restore), { true })
			helpers.assert_eq(world.removals, 0, "nothing was published, nothing is removed")
		end)
	end)

	helpers.it("hands the wheel over only for a created file of an accepted scope", function()
		for _, case in ipairs({
			{ accepted = true, reconciles = 1 }, { accepted = false, reconciles = 0 },
			{ accepted = "yes", reconciles = 0 }, { accepted = true, own = OWN, reconciles = 0 },
		}) do
			with_scope(function(scope, world, log)
				world.content, world.wheel = case.own, false
				local import = scope.import()
				import.settled(true)
				helpers.assert_eq(world.reconciles, 0, "a scope that imported nothing has no wheel")
				import.prepare()
				import.settled(case.accepted)
				helpers.assert_eq(world.reconciles, case.reconciles)
				helpers.assert_eq(log.text("warn"):find("Remap scope: ", 1, true) ~= nil, case.reconciles == 1)
				helpers.assert_eq(scope.inverse(import.receipt()) ~= nil, case.accepted == true)
			end)
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ The removal =======
-- ==============================
-- ==============================

helpers.describe("macOS recommended layer removal of a scope", function()
	helpers.it("leaves a file it cannot prove its own, and says which case it met", function()
		local unreadable = function() return nil, "error", "disk fault" end
		local cases = {
			{ read = unreadable, says = "navigation-layer-source-unreadable: disk fault", removals = 0 },
			{ content = OWN, says = "navigation-layer-source-changed", removals = 0 },
			{ remove = function() return false, "busy" end, says = "navigation-layer-removal-refused", removals = 1 },
			{ remove = function() return true end, says = "navigation-layer-removal-unverified: ok", removals = 1 },
			{ remove = function(world) world.read = unreadable; return true end,
				says = "navigation-layer-removal-unverified: disk fault", removals = 1 },
		}
		for _, case in ipairs(cases) do
			with_scope(function(scope, world)
				local import = scope.import()
				import.prepare()
				world.content, world.read = case.content or world.content, case.read
				world.remove = case.remove and function() return case.remove(world) end
				helpers.assert_eq(answer(import.restore), { false, case.says })
				helpers.assert_eq(world.removals, case.removals, case.says)
				helpers.assert_eq(world.content, case.content or world.preset, "the file stays: " .. case.says)
			end)
		end
	end)

	helpers.it("answers a source status the reader does not explain by its name", function()
		with_scope(function(scope, world)
			local import = scope.import()
			import.prepare()
			local Writer = require("core.text.engine.toml_codec.writer")
			local read = Writer.read_classified
			Writer.read_classified = function() return nil, "error" end
			local result = answer(import.restore)
			Writer.read_classified = read
			helpers.assert_eq(result, { false, "navigation-layer-source-unreadable: error" })
			helpers.assert_eq(world.removals, 0)
		end)
	end)

	helpers.it("takes a forged, unaccepted or spent receipt for none", function()
		with_scope(function(scope)
			local import = scope.import()
			import.prepare()
			local token = import.receipt()
			local copy = { status = token.status, path = token.path, content = token.content, committed = true }
			for _, receipt in ipairs({ false, "imported", {}, copy, token }) do
				helpers.assert_eq({ scope.inverse(receipt or nil) }, { nil, "invalid-navigation-layer-receipt" })
			end
			import.settled(true)
			local inverse = assert(scope.inverse(token))
			helpers.assert_nil(inverse.receipt(), "an inverse is not itself reversible")
			inverse.prepare()
			inverse.settled(false)
			helpers.assert_not_nil(scope.inverse(token), "a refused inverse spends nothing")
			inverse.settled(true)
			helpers.assert_eq({ scope.inverse(token) }, { nil, "invalid-navigation-layer-receipt" })
		end)
	end)
end)

helpers.describe("macOS recommended layer inverse of a scope", function()
	helpers.it("tells the wheel owner about a removed file, not about a kept one", function()
		for _, case in ipairs({ { reconciles = 1 }, { own = OWN, reconciles = 0 } }) do
			with_scope(function(scope, world, log)
				world.content = case.own
				local inverse = Fixture.committed_import(scope)
				world.reconciles, world.wheel = 0, false
				log.clear()
				helpers.assert_eq(answer(inverse.prepare), { true })
				inverse.settled(true)
				helpers.assert_eq(world.content, case.own)
				helpers.assert_eq(world.reconciles, case.reconciles)
				helpers.assert_eq(log.text("warn"):find("Remap scope inverse: ", 1, true) ~= nil, case.reconciles == 1)
			end)
		end
	end)

	helpers.it("keeps no receipt its caller dropped", function()
		with_scope(function(scope)
			local watched = setmetatable({}, { __mode = "k" })
			local function import_and_drop()
				local import = scope.import()
				import.prepare()
				watched[import.receipt()] = true
			end
			import_and_drop()
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(next(watched), "a dropped capability can be used by nobody")
		end)
	end)
end)
