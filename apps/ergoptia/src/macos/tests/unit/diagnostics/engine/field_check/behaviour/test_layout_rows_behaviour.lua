--- tests/unit/diagnostics/engine/field_check/behaviour/test_layout_rows_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Layout Rows Behaviour
--- DESCRIPTION:
--- Drives the check over a scripted environment: the calls it makes in order,
--- the two row options it asks for, and one verdict per way the snapshot, a
--- build, the live replace or the restore can fail.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_layout_rows_fixture")

local BEFORE, build, run = Fixture.BEFORE, Fixture.build, Fixture.run

local function step(id, state, value) return { id = id, state = state, value = value } end

helpers.describe("field layout rows: the whole run", function()
	helpers.it("asks for symbols first, then the edge keys, then restores in order", function()
		local by_id, calls, ids = run({})
		helpers.assert_eq(calls, { "state", "replace SOURCE symbols false", "replace SOURCE symbols true",
			"exists /b/one", "select id.user", "retire", "state" })
		helpers.assert_eq(ids, { "rows_snapshot", "rows_build", "rows_replace", "rows_ghosts", "rows_retire",
			"rows_restore" })
		helpers.assert_eq(by_id.rows_snapshot, step("rows_snapshot", "info", "read"))
		helpers.assert_eq(by_id.rows_build, step("rows_build", "pass", "keys_13"))
		helpers.assert_eq(by_id.rows_replace, step("rows_replace", "pass", "edges_true"))
		helpers.assert_eq(by_id.rows_ghosts, step("rows_ghosts", "info", "2"))
		helpers.assert_eq(by_id.rows_restore, step("rows_restore", "pass"))
	end)

	helpers.it("reports zero ghosts when the build names none", function()
		local second = build("two")
		second.ghosts = nil
		helpers.assert_eq(run({ second = { true, second } }).rows_ghosts.value, "0")
	end)
end)

helpers.describe("field layout rows: refusals before any build", function()
	helpers.it("fails an unusable environment", function()
		local by_id, calls = run({ no_env = true })
		helpers.assert_eq(by_id.rows_env, step("rows_env", "fail", "unusable"))
		helpers.assert_eq(calls, {})
	end)

	helpers.it("builds nothing over a snapshot it cannot restore", function()
		for _, case in ipairs({
			{ { false, BEFORE, "denied" }, "denied" },
			{ { false, nil }, "unreadable" },
			{ { true, { enabled_json = "[1]" } }, "unreadable" },
			{ { true, { selected = "a" } }, "unreadable" },
		}) do
			local by_id, calls = run({ before = case[1] })
			helpers.assert_eq(by_id.rows_snapshot, step("rows_snapshot", "fail", case[2]))
			helpers.assert_eq(calls, { "state" })
		end
	end)
end)

helpers.describe("field layout rows: build and replace failures", function()
	helpers.it("names a first build that moved nothing and still restores", function()
		local by_id, calls = run({ first = { true, {} } })
		helpers.assert_eq(by_id.rows_build, step("rows_build", "fail", "nothing_moved"))
		helpers.assert_eq(by_id.rows_replace, step("rows_replace", "skip", "no_first_build"))
		helpers.assert_eq(calls, { "state", "replace SOURCE symbols false", "select id.user", "retire", "state" })
	end)

	helpers.it("names a refused first build and still restores", function()
		local by_id = run({ first = { false, "readback", "detail" } })
		helpers.assert_eq(by_id.rows_build, step("rows_build", "fail", "readback"))
		helpers.assert_eq(by_id.rows_replace, step("rows_replace", "skip", "no_first_build"))
		helpers.assert_eq(by_id.rows_restore.state, "pass")
	end)

	helpers.it("names a refused or empty live replace and still restores", function()
		for _, case in ipairs({ { { false, "busy" }, "busy" }, { { true, {} }, "nothing_moved" } }) do
			local by_id, calls = run({ second = case[1] })
			helpers.assert_eq(by_id.rows_replace, step("rows_replace", "fail", case[2]))
			helpers.assert_nil(by_id.rows_ghosts)
			helpers.assert_eq(by_id.rows_restore.state, "pass")
			helpers.assert_eq(calls[#calls], "state")
		end
	end)

	helpers.it("fails a replace that left the previous file", function()
		local by_id = run({ previous_left = true })
		helpers.assert_eq(by_id.rows_replace, step("rows_replace", "fail", "previous_left"))
		helpers.assert_eq(by_id.rows_ghosts.state, "info")
	end)
end)

helpers.describe("field layout rows: the restore verdict", function()
	helpers.it("fails a retirement that left builds, with their count", function()
		local by_id = run({ retire = { false, 3 } })
		helpers.assert_eq(by_id.rows_retire, step("rows_retire", "fail", "left_3"))
	end)

	helpers.it("passes a retirement that answered", function()
		helpers.assert_eq(run({}).rows_retire.state, "pass")
	end)

	helpers.it("tells an unreadable end state from each difference", function()
		for _, case in ipairs({
			{ { false, nil }, "unreadable" },
			{ { true, { selected = "other", enabled_json = "[1]" } }, "selection_differs" },
			{ { true, { selected = "id.user", enabled_json = "[2]" } }, "enabled_differs" },
			{ { true, { selected = "other", enabled_json = "[2]" } }, "selection_differs" },
		}) do
			local by_id = run({ after = case[1] })
			helpers.assert_eq(by_id.rows_restore, step("rows_restore", "fail", case[2]))
		end
	end)

	helpers.it("still retires and reads back when the selection is refused", function()
		local by_id, calls = run({ selects = false })
		helpers.assert_eq(calls[#calls - 1], "retire")
		helpers.assert_eq(by_id.rows_restore.state, "pass")
	end)
end)
