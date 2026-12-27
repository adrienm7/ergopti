--- tests/unit/keyboard/engine/layers/test_scope_layer_restoration.lua

--- ==============================================================================
--- MODULE: Navigation Layer Scope Restoration (macOS)
--- DESCRIPTION:
--- When the undo of « Restore recommended values » is itself refused, the layer
--- file it removed is put back. These tests hold what a person could lose there:
--- a file written since is never replaced, a file they deleted themselves never
--- comes back, and a write the disk has not settled is not reported as done.
---
--- COVERAGE:
--- 1. Only a file the inverse removed is written again, with its exact bytes.
--- 2. An unreadable or changed file is a named conflict, left as it is.
--- 3. A pending native cleanup is retried before anything else is written, and
---    its published file is read again before it counts.
---
--- The fixture (tests/support/keyboard/scope_layer_fixture.lua) keeps the real
--- writer, preset and navigation layer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.scope_layer_fixture")

local OWN = Fixture.OWN
local with_scope, answer = Fixture.with, Fixture.answer
local committed_import = Fixture.committed_import





-- =====================================
-- =====================================
-- ======= 1/ What may come back =======
-- =====================================
-- =====================================

helpers.describe("macOS recommended layer restoration of a scope", function()
	helpers.it("writes the removed bytes again, once, against an absent file", function()
		with_scope(function(scope, world)
			local inverse = committed_import(scope)
			inverse.prepare()
			helpers.assert_nil(world.content)
			world.writes = 0
			helpers.assert_eq(answer(inverse.restore), { true })
			helpers.assert_eq(world.content, world.preset)
			helpers.assert_eq(answer(inverse.restore), { true }, "already back")
			helpers.assert_eq(world.writes, 1)
		end)
	end)

	helpers.it("never creates a file it did not remove", function()
		local removed_by_user = function(world) world.content = nil end
		local cases = {
			{ why = "no removal was attempted", before = function() end },
			{ why = "the user had deleted it first", before = function(world, inverse)
				removed_by_user(world)
				helpers.assert_eq(answer(inverse.prepare), { true })
			end },
			{ why = "the file is the user's", own = OWN, before = function(_, inverse)
				helpers.assert_eq(answer(inverse.prepare), { true })
			end },
			{ why = "the removal was refused", before = function(world, inverse)
				world.remove = function() return false, "busy" end
				helpers.assert_eq(answer(inverse.prepare), { false, "navigation-layer-removal-refused" })
			end },
			{ why = "a refused removal is still being released", before = function(world, inverse)
				local cleanup = Fixture.pending_cleanup(false)
				world.remove = function() return false, "busy", cleanup.run end
				inverse.prepare()
				helpers.assert_eq(answer(inverse.prepare), { false, "lock still held" })
				helpers.assert_eq(answer(inverse.restore), { false, "lock still held" })
				cleanup.settles = true
			end },
		}
		for _, case in ipairs(cases) do
			with_scope(function(scope, world)
				world.content = case.own
				local inverse = committed_import(scope)
				world.writes = 0
				case.before(world, inverse)
				removed_by_user(world)
				helpers.assert_eq(answer(inverse.restore), { true }, case.why)
				helpers.assert_eq(world.writes, 0, case.why)
				helpers.assert_nil(world.content, case.why)
			end)
		end
	end)

	helpers.it("puts back a file whose refused or unverified removal still took it away", function()
		local cases = {
			{ prepared = { false, "navigation-layer-removal-refused" },
				remove = function(world) world.content = nil; return false, "partial" end },
			{ prepared = { false, "navigation-layer-removal-refused" },
				remove = function(world)
					world.content = nil
					world.read = function() return nil, "error", "disk fault" end
					return false, "partial"
				end },
			{ prepared = { false, "navigation-layer-removal-unverified: ok" },
				remove = function() return true end },
		}
		for _, case in ipairs(cases) do
			with_scope(function(scope, world)
				local inverse = committed_import(scope)
				world.remove = function() return case.remove(world) end
				helpers.assert_eq(answer(inverse.prepare), case.prepared)
				world.read, world.content = nil, nil
				helpers.assert_eq(answer(inverse.restore), { true })
				helpers.assert_eq(world.content, world.preset)
			end)
		end
	end)
end)

helpers.describe("macOS recommended layer restoration of a scope, later", function()
	helpers.it("remembers its removal through a later refused attempt", function()
		with_scope(function(scope, world)
			local inverse = committed_import(scope)
			inverse.prepare()
			world.read = function() return nil, "error", "disk fault" end
			helpers.assert_eq(inverse.prepare(), false)
			world.read = nil
			helpers.assert_eq(answer(inverse.restore), { true })
			helpers.assert_eq(world.content, world.preset)
		end)
	end)

	helpers.it("names the conflict with a file written since, and leaves it", function()
		local cases = {
			{ content = OWN, says = "navigation-layer-restore-conflict: ok" },
			{ read = function() return nil, "error", "disk fault" end,
				says = "navigation-layer-restore-conflict: disk fault" },
		}
		for _, case in ipairs(cases) do
			with_scope(function(scope, world)
				local inverse = committed_import(scope)
				inverse.prepare()
				world.content, world.read, world.writes = case.content, case.read, 0
				helpers.assert_eq(answer(inverse.restore), { false, case.says })
				helpers.assert_eq(world.writes, 0)
				helpers.assert_eq(world.content, case.content)
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ A pending cleanup =======
-- ====================================
-- ====================================

--- An inverse whose restoration left a native cleanup pending.
--- @param published boolean Whether the refused write reached the disk.
local function pending_restoration(scope, world, published)
	local inverse, cleanup = committed_import(scope), Fixture.pending_cleanup(published)
	inverse.prepare()
	world.write = function(content)
		if published then world.content = content end
		return false, "lock refused", cleanup.run
	end
	world.writes = 0
	helpers.assert_eq(answer(inverse.restore), { false, "lock refused" })
	helpers.assert_eq(answer(inverse.restore), { false, "navigation-layer-restoration-cleanup-pending" })
	helpers.assert_eq(world.writes, 1, "nothing is written over a pending cleanup")
	cleanup.settles, world.write = true, nil
	return inverse
end

helpers.describe("macOS recommended layer restoration behind a pending cleanup", function()
	helpers.it("writes again when the refused write never reached the disk", function()
		with_scope(function(scope, world)
			local inverse = pending_restoration(scope, world, false)
			helpers.assert_eq(answer(inverse.restore), { true })
			helpers.assert_eq(world.writes, 2)
			helpers.assert_eq(world.content, world.preset)
		end)
	end)

	helpers.it("accepts a write that did reach the disk only while the file holds it", function()
		local unverified = { false, "navigation-layer-restoration-target-unverified" }
		local cases = {
			{ expected = { true } },
			{ after = function(world) world.content = OWN end, expected = unverified },
			{ after = function(world) world.content = nil end, expected = unverified },
			{ after = function(world)
				local kept = world.content
				world.read = function() return kept, "locked", "disk fault" end
			end, expected = unverified },
		}
		for _, case in ipairs(cases) do
			with_scope(function(scope, world)
				local inverse = pending_restoration(scope, world, true)
				if case.after then case.after(world) end
				local content = world.content
				helpers.assert_eq(answer(inverse.restore), case.expected)
				helpers.assert_eq(world.writes, 1, "a published file is not written twice")
				helpers.assert_eq(world.content, content)
			end)
		end
	end)

	helpers.it("treats a file lost after an accepted restoration as absent again", function()
		with_scope(function(scope, world)
			local inverse = pending_restoration(scope, world, true)
			helpers.assert_eq(answer(inverse.restore), { true })
			world.content = nil
			helpers.assert_eq(answer(inverse.restore), { true })
			helpers.assert_eq(world.content, world.preset)
		end)
	end)

	helpers.it("writes nothing when a cleanup becomes pending again just before it", function()
		with_scope(function(scope, world)
			local inverse = committed_import(scope)
			inverse.prepare()
			world.writes = 0
			local Preset = require("layouts.engine.layers.preset")
			local real, calls = Preset.retry_undo_cleanup, 0
			Preset.retry_undo_cleanup = function()
				calls = calls + 1
				if calls > 1 then return false, "lock taken again" end
				return true
			end
			local result = answer(inverse.restore)
			Preset.retry_undo_cleanup = real
			helpers.assert_eq(result, { false, "lock taken again" })
			helpers.assert_eq(world.writes, 0)
		end)
	end)
end)
