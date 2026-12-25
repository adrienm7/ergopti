--- tests/unit/settings/preferences/test_preferences_transaction_values_mutation.lua

--- ==============================================================================
--- MODULE: Menu Preferences Transaction Value Mutation Guards
--- DESCRIPTION:
--- Exact cloning, in-place restoration, bind refusals and checkpoint revisions
--- of the preferences transaction.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_transaction_mutation_fixture")

local with_module = Fixture.with_module
local bind = Fixture.bind





-- ====================================
-- ====================================
-- ======= 1/ Clone And Restore =======
-- ====================================
-- ====================================

helpers.describe("preferences transaction values", function()
	helpers.it("clones deeply, including table keys", function()
		with_module(function(M)
			local key = { "k" }
			local source = { list = { 1, 2 }, [key] = "v" }
			local copy = M.clone(source)
			helpers.assert_true(copy ~= source and copy.list ~= source.list)
			helpers.assert_eq(copy.list, { 1, 2 })
			for candidate, value in pairs(copy) do
				if type(candidate) == "table" then
					helpers.assert_true(candidate ~= key)
					helpers.assert_eq(candidate, { "k" })
					helpers.assert_eq(value, "v")
				end
			end
			helpers.assert_eq(M.clone(5), 5)
			helpers.assert_eq(M.clone(nil), nil)
		end)
	end)

	helpers.it("refuses a non-table target or snapshot", function()
		with_module(function(M)
			local target = { a = 1 }
			helpers.assert_eq(M.restore_table(nil, {}), false)
			helpers.assert_eq(M.restore_table("x", {}), false)
			helpers.assert_eq(M.restore_table(target, nil), false)
			helpers.assert_eq(M.restore_table(target, "x"), false)
			helpers.assert_eq(target, { a = 1 })
		end)
	end)

	helpers.it("restores in place, dropping new keys and keeping nested identity", function()
		with_module(function(M)
			local nested, scalar = { keep = 0, extra = 1 }, 9
			local target = { nested = nested, added = true, flag = true, was_scalar = { 1 }, was_table = scalar }
			local snapshot = { nested = { keep = 5 }, flag = false, was_scalar = 3, was_table = { z = 1 }, missing = "m" }
			helpers.assert_eq(M.restore_table(target, snapshot), true)
			helpers.assert_true(target.nested == nested, "nested identity is kept")
			helpers.assert_eq(target, { nested = { keep = 5 }, flag = false, was_scalar = 3,
				was_table = { z = 1 }, missing = "m" })
			helpers.assert_true(target.was_table ~= snapshot.was_table, "snapshot tables are detached")
		end)
	end)
end)





-- =======================
-- =======================
-- ======= 2/ Bind =======
-- =======================
-- =======================

helpers.describe("preferences transaction bind", function()
	helpers.it("refuses bad options with the caller's position", function()
		with_module(function(M)
			local cases = {
				{ nil, "preferences transaction options are required" },
				{ "x", "preferences transaction options are required" },
				{ { snapshot_view = 1 }, "snapshot_view must be a function" },
				{ { read_only_reason = 1 }, "read_only_reason must be a function" },
			}
			for _, case in ipairs(cases) do
				local ok, err = pcall(function() M.bind({}, case[1]) end)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err:sub(-#case[2]), case[2])
				helpers.assert_true(err:find("test_preferences_transaction_values_mutation.lua", 1, true) ~= nil, err)
			end
		end)
	end)

	helpers.it("captures detached copies of the boot snapshots at revision zero", function()
		with_module(function(M)
			local world = bind(M)
			local first = world.checkpoint.capture()
			helpers.assert_eq(first, { state = { a = 1, nested = { b = 2 } }, preferences = { pref = { x = 1 } },
				revision = 0 })
			first.state.nested.b = 100
			first.preferences.pref.x = 100
			world.options.initial_state.nested.b = 50
			world.options.initial_preferences.pref.x = 50
			helpers.assert_eq(world.checkpoint.capture(), { state = { a = 1, nested = { b = 2 } },
				preferences = { pref = { x = 1 } }, revision = 0 })
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Checkpoints =======
-- ==============================
-- ==============================

helpers.describe("preferences transaction checkpoint", function()
	helpers.it("replaces only the current revision with two tables", function()
		with_module(function(M)
			local world = bind(M)
			local cp = world.checkpoint
			local now = cp.capture()
			for _, case in ipairs({
				{ nil, {}, {} }, { 0, {}, {} }, { { revision = 1 }, {}, {} }, { {}, {}, {} },
				{ now, nil, {} }, { now, "x", {} }, { now, {}, nil }, { now, {}, "x" },
			}) do
				helpers.assert_eq(table.pack(cp.replace(case[1], case[2], case[3])), table.pack(false))
			end
			helpers.assert_eq(cp.capture(), now)
			local nextstate, nextprefs = { n = { 1 } }, { p = 2 }
			local accepted, captured = cp.replace(now, nextstate, nextprefs)
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(captured, { state = { n = { 1 } }, preferences = { p = 2 }, revision = 1 })
			nextstate.n[1] = 9
			nextprefs.p = 9
			helpers.assert_eq(cp.capture(), captured)
			helpers.assert_eq(cp.replace(now, {}, {}), false, "a stale revision is refused")
		end)
	end)

	helpers.it("restores the exact inverse and lets the earlier owner revert in turn", function()
		with_module(function(M)
			local world = bind(M)
			local cp = world.checkpoint
			local r0 = cp.capture()
			local _, r1 = cp.replace(r0, { v = 1 }, { v = 1 })
			local _, r2 = cp.replace(r1, { v = 2 }, { v = 2 })
			local restored, r3 = cp.restore(r2, r1)
			helpers.assert_eq(restored, true)
			helpers.assert_eq(r3, { state = { v = 1 }, preferences = { v = 1 }, revision = 3 })
			-- The reinstated content still answers to the revision it came from.
			local again, r4 = cp.restore(r1, r0)
			helpers.assert_eq(again, true)
			helpers.assert_eq(r4, { state = { a = 1, nested = { b = 2 } }, preferences = { pref = { x = 1 } },
				revision = 4 })
			helpers.assert_eq(cp.replace(r1, {}, {}), false, "only the latest reinstated revision answers")
			local accepted = cp.replace(r0, { v = 5 }, {})
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(cp.replace(r0, {}, {}), false, "a replace retires the reinstated revision")
		end)
	end)

	helpers.it("refuses a restore with a bad prior or a stale expectation", function()
		with_module(function(M)
			local world = bind(M)
			local cp = world.checkpoint
			local r0 = cp.capture()
			local _, r1 = cp.replace(r0, { v = 1 }, { v = 1 })
			for _, prior in ipairs({ "x", {}, { revision = "0", state = {}, preferences = {} } }) do
				helpers.assert_eq(table.pack(cp.restore(r1, prior)), table.pack(false))
			end
			helpers.assert_eq(table.pack(cp.restore(r1, nil)), table.pack(false))
			helpers.assert_eq(table.pack(cp.restore(r0, r0)), table.pack(false))
			helpers.assert_eq(cp.capture(), r1)
		end)
	end)

	helpers.it("forgets the reinstated revision after a committed save", function()
		with_module(function(M)
			local world = bind(M)
			local cp = world.checkpoint
			local r0 = cp.capture()
			local _, r1 = cp.replace(r0, { v = 1 }, { v = 1 })
			cp.restore(r1, r0)
			helpers.assert_eq(world.save(), true)
			helpers.assert_eq(cp.capture().revision, 3)
			helpers.assert_eq(cp.replace(r0, {}, {}), false)
		end)
	end)
end)
