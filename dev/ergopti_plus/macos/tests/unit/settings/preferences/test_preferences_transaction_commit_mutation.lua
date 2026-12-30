--- tests/unit/settings/preferences/test_preferences_transaction_commit_mutation.lua

--- ==============================================================================
--- MODULE: Menu Preferences Transaction Commit Mutation Guards
--- DESCRIPTION:
--- Rollback, read-only admission and success-only cache effects of the
--- preferences transaction save.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_transaction_mutation_fixture")

local SKIPPED = "Preference save did not commit; success-only cache updates were skipped."

local with_module = Fixture.with_module
local preferences_double = Fixture.preferences_double
local bind = Fixture.bind





-- =========================
-- =========================
-- ======= 1/ Commit =======
-- =========================
-- =========================

local function commit_cases()
	helpers.it("forwards every argument and advances the snapshots on success", function()
		with_module(function(M, lines)
			local preferences = preferences_double({ { true, { saved = { 1 } }, { runtime = 1 } } })
			local world = bind(M, nil, preferences)
			world.state.a = 7
			local on_error, observer = function() end, function() end
			local saved = { world.save(on_error, observer) }
			helpers.assert_eq(saved, { true, { saved = { 1 } } })
			local call = preferences.calls[1]
			helpers.assert_eq(call.n, 7)
			helpers.assert_eq(call[1], "/cfg/config.toml")
			helpers.assert_true(call[2] == world.state)
			helpers.assert_true(call[3] == world.options.hotfiles)
			helpers.assert_true(call[4] == world.options.core_modules)
			helpers.assert_eq(call[5], nil)
			helpers.assert_true(call[6] == on_error and call[7] == observer)
			helpers.assert_eq(world.built, 1)
			helpers.assert_eq(world.counted, 1)
			helpers.assert_eq(world.commits, { { { saved = { 1 } }, { runtime = 1 } } })
			helpers.assert_eq(world.checkpoint.capture(), { state = { a = 7, nested = { b = 2 } },
				preferences = { saved = { 1 } }, revision = 1 })
			world.state.nested.b = 40
			helpers.assert_eq(world.checkpoint.capture().state.nested.b, 2)
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("keeps the runtime snapshot when a view transforms the disk one", function()
		with_module(function(M)
			local view = function() end
			local preferences = preferences_double({ { true, { disk = 1 }, { runtime = { 2 } } } })
			local world = bind(M, { snapshot_view = view }, preferences)
			helpers.assert_eq(world.save(), true)
			helpers.assert_true(preferences.calls[1][5] == view)
			helpers.assert_eq(world.checkpoint.capture().preferences, { runtime = { 2 } })
		end)
	end)

	helpers.it("requires a runtime snapshot from a transformed save", function()
		with_module(function(M)
			local world = bind(M, { snapshot_view = function() end }, preferences_double({ { true, {} } }))
			local ok, err = pcall(world.save)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("a transformed save must acknowledge its runtime snapshot$") ~= nil,
				tostring(err))
		end)
	end)

	helpers.it("commits without the optional hooks and caches", function()
		with_module(function(M)
			local world = bind(M, { on_commit = "nil", builder = "nil", hot_counter = "nil" })
			helpers.assert_eq(world.save(), true)
			helpers.assert_eq(world.checkpoint.capture().revision, 1)
		end)
	end)

	helpers.it("skips cache effects and rolls back on a refused or raising save", function()
		for _, result in ipairs({ { false }, { nil }, { "yes" }, { raise = "disk broke" } }) do
			with_module(function(M, lines)
				local world = bind(M, nil, preferences_double({ result }))
				world.state.a, world.state.extra = 9, true
				helpers.assert_eq(table.pack(world.save()), table.pack(false, nil))
				helpers.assert_eq(world.state, { a = 1, nested = { b = 2 } })
				helpers.assert_eq(world.restored, { { pref = { x = 1 } } })
				helpers.assert_eq(world.rollbacks, 1)
				helpers.assert_eq(world.built, nil)
				helpers.assert_eq(world.counted, nil)
				helpers.assert_eq(world.commits, {})
				helpers.assert_eq(world.checkpoint.capture().revision, 0)
				helpers.assert_eq(lines, { { "error", "menu", SKIPPED } })
			end)
		end
	end)
end

local function rollback_cases()
	helpers.it("reports a rollback that does not complete and allows retries", function()
		local cases = {
			{ restore = function() return false end, detail = "false", rollbacks = 0 },
			{ restore = function() return "yes" end, detail = "false", rollbacks = 0 },
			{ restore = function() error("native restore broke") end, detail = "false", rollbacks = 0 },
		}
		for _, case in ipairs(cases) do
			with_module(function(M, lines)
				local world = bind(M, { restore_runtime = case.restore }, preferences_double({ { false } }))
				helpers.assert_eq(world.save(), false)
				helpers.assert_eq(world.rollbacks, case.rollbacks)
				helpers.assert_eq(lines[2], { "error", "menu",
					"Preference rollback did not commit: " .. case.detail .. "." })
				helpers.assert_eq(world.save(), true, "the rolling-back flag is released")
			end)
		end
	end)

	helpers.it("does not roll back without committed snapshots or a table state", function()
		for _, override in ipairs({ { initial_state = "nil" }, { initial_preferences = "nil" },
			{ state = "nil" } }) do
			with_module(function(M, lines)
				local world = bind(M, override, preferences_double({ { false } }))
				helpers.assert_eq(world.save(), false)
				helpers.assert_eq(world.restored, {})
				helpers.assert_eq(world.rollbacks, 0)
				helpers.assert_eq(lines[2][3], "Preference rollback did not commit: false.")
			end)
		end
	end)

	helpers.it("rolls back without an on_rollback hook", function()
		with_module(function(M, lines)
			local world = bind(M, { on_rollback = "nil" }, preferences_double({ { false } }))
			helpers.assert_eq(world.save(), false)
			helpers.assert_eq(#lines, 1)
		end)
	end)

	helpers.it("refuses saves and checkpoint writes while restoring the runtime", function()
		with_module(function(M)
			local world
			local during = {}
			world = bind(M, { restore_runtime = function()
				during.save = world.save()
				during.replace = world.checkpoint.replace(world.checkpoint.capture(), {}, {})
				return true
			end }, preferences_double({ { false } }))
			helpers.assert_eq(world.save(), false)
			helpers.assert_eq(during, { save = false, replace = false })
			helpers.assert_eq(#world.preferences.calls, 1)
		end)
	end)

	helpers.it("sends only fixed categories to the caller's error owner", function()
		with_module(function(M, lines)
			local categories = {}
			local world = bind(M, { restore_runtime = function() return false end },
				preferences_double({ { false } }))
			world.save(function(category) categories[#categories + 1] = category end)
			helpers.assert_eq(categories, { "publication", "rollback" })
			helpers.assert_eq(lines, {})
		end)
	end)
end

helpers.describe("preferences transaction save", function()
	commit_cases()
	rollback_cases()
end)





-- ====================================
-- ====================================
-- ======= 2/ Read-Only Session =======
-- ====================================
-- ====================================

helpers.describe("preferences transaction read-only", function()
	helpers.it("writes nothing, rolls the change back and says why", function()
		with_module(function(M, lines)
			local world = bind(M, { read_only_reason = function() return "locked" end })
			world.state.a = 5
			helpers.assert_eq(table.pack(world.save()), table.pack(false))
			helpers.assert_eq(world.preferences.calls, {})
			helpers.assert_eq(world.state.a, 1)
			helpers.assert_eq(world.rollbacks, 1)
			helpers.assert_eq(lines, { { "error", "menu", "Preferences are read-only for this session (locked); "
				.. "config.toml was not written and the change was rolled back. Reload once the cause is fixed." } })
		end)
	end)

	helpers.it("saves normally when there is no reason", function()
		with_module(function(M)
			local world = bind(M, { read_only_reason = function() return nil end })
			helpers.assert_eq(world.save(), true)
			helpers.assert_eq(#world.preferences.calls, 1)
		end)
	end)

	helpers.it("refuses a reason that is not a string", function()
		with_module(function(M)
			local world = bind(M, { read_only_reason = function() return false end })
			local ok, err = pcall(function() world.save() end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(err:find("read_only_reason must return nil or a reason string$") ~= nil, err)
			helpers.assert_true(err:find("test_preferences_transaction_commit_mutation.lua", 1, true) ~= nil, err)
			helpers.assert_eq(world.preferences.calls, {})
		end)
	end)

	helpers.it("reports a failed rollback as its own category", function()
		for _, restore in ipairs({ function() return false end, function() error("boom") end }) do
			with_module(function(M)
				local categories = {}
				local world = bind(M, { read_only_reason = function() return "locked" end,
					restore_runtime = restore })
				helpers.assert_eq(world.save(function(category) categories[#categories + 1] = category end), false)
				helpers.assert_eq(categories, { "admission", "rollback" })
			end)
		end
	end)

	helpers.it("reports a raising rollback hook with its trace", function()
		with_module(function(M, lines)
			local world = bind(M, { read_only_reason = function() return "locked" end,
				on_rollback = function() error("hook broke") end })
			helpers.assert_eq(world.save(), false)
			helpers.assert_true(lines[2][3]:find("^Preference rollback did not commit: ") ~= nil, lines[2][3])
			helpers.assert_true(lines[2][3]:find("hook broke", 1, true) ~= nil, lines[2][3])
			helpers.assert_true(lines[2][3]:find("stack traceback", 1, true) ~= nil, lines[2][3])
			helpers.assert_eq(lines[2][3]:sub(-1), ".")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Direct Commit =======
-- ================================
-- ================================

helpers.describe("preferences transaction commit", function()
	helpers.it("refuses an unusable preferences port without any effect", function()
		with_module(function(M, lines)
			for _, preferences in ipairs({ "x", {}, { save = true } }) do
				local rolled = 0
				helpers.assert_eq(table.pack(M.commit(preferences, "/p", {}, nil, nil, nil, nil, nil,
					function() rolled = rolled + 1; return true end)), table.pack(false))
				helpers.assert_eq(rolled, 0)
			end
			helpers.assert_eq(table.pack(M.commit(nil, "/p", {})), table.pack(false))
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("accepts a rollback that answers true and tolerates none", function()
		with_module(function(M, lines)
			helpers.assert_eq(M.commit(preferences_double({ { false } }), "/p", {}, nil, nil, nil, nil, nil,
				function() return true end), false)
			helpers.assert_eq(lines, { { "error", "menu", SKIPPED } })
			helpers.assert_eq(M.commit(preferences_double({ { false } }), "/p", {}), false)
			helpers.assert_eq(#lines, 2)
		end)
	end)

	helpers.it("reports a direct rollback answering anything else", function()
		with_module(function(M, lines)
			M.commit(preferences_double({ { false } }), "/p", {}, nil, nil, nil, nil, nil,
				function() return "done" end)
			helpers.assert_eq(lines[2][3], "Preference rollback did not commit: done.")
		end)
	end)

	helpers.it("tolerates caches without an invalidation entry point", function()
		with_module(function(M)
			local committed, snapshot = M.commit(preferences_double({ { true, { s = 1 } } }), "/p", {}, nil, nil,
				{}, {}, nil)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(snapshot, { s = 1 })
		end)
	end)
end)
