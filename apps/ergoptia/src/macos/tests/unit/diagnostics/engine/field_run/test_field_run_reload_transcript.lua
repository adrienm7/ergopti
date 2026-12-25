--- tests/unit/diagnostics/engine/field_run/test_field_run_reload_transcript.lua

--- ==============================================================================
--- MODULE: Field Run Timed Reload Transcript (macOS)
--- DESCRIPTION:
--- The timed reload's refusals and its resume file, what the reloaded driver
--- admits from it and what it writes when the run carries on.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local FOLDER = Fixture.FOLDER
local lines = Fixture.lines
local RESULT = "results/r1/01_again.json"

local function reloading(change)
	local session, world, FieldRun = Fixture.started(change)
	world.request({ "again" })
	return session, world, FieldRun
end

helpers.describe("field run reload step", function()
	helpers.it("puts the configuration back, writes what the successor needs and asks for the reload", function()
		local session, world = reloading()
		helpers.assert_eq(lines(world.events, "config_restore"), { "config_restore" })
		helpers.assert_eq(lines(world.events, "reload_driver"), { "reload_driver field_run_timed_reload" })
		helpers.assert_eq(lines(world.events, "info"), { "info Field run step 1/1 'again': asking for the timed reload." })
		helpers.assert_eq(world.json("resume.json"), { schema = 1, request_id = "r1", index = 1, step = "again",
			steps = { "again" }, deadline_seconds = 1000, requested_ms = 1000, started_ms = 1000, started_at = "T1000",
			verdicts = {}, order = {}, codes = {} })
		helpers.assert_eq(session.run.current_step, "again")
		helpers.assert_eq(lines(world.events, "after"), { "after 30" })
	end)

	helpers.it("fails without asking when the configuration cannot be put back", function()
		for _, case in ipairs({
			{ { restore_raises = true }, { "restore_raised" }, "error The configuration could not be put back before "
				.. "the timed reload: cannot restore." },
			{ { restore = { restored = { "a" }, failed = { "b" } } }, { "restored_a", "restore_failed_b" } },
		}) do
			local _, world = reloading(function(_, w)
				for key, value in pairs(case[1]) do w[key] = value end
			end)
			world.advance(0)
			local result = world.json(RESULT)
			helpers.assert_eq({ result.verdict, result.codes, result.elapsed_ms }, { "fail", case[2], 0 })
			helpers.assert_eq(lines(world.events, "reload_driver"), {})
			if case[3] then helpers.assert_eq(lines(world.events, "error")[1], case[3]) end
		end
	end)

	helpers.it("fails an unwritten resume file and a refused reload", function()
		local _, world = reloading(function(_, w) w.refuse_write = "resume.json" end)
		world.advance(0)
		helpers.assert_eq(world.json(RESULT).codes, { "resume_unwritten" })
		helpers.assert_eq(lines(world.events, "reload_driver"), {})
		for _, case in ipairs({ { "reload_answer", false, "false" }, { "reload_raises", true, "no owner" } }) do
			local session, refused = reloading(function(_, w) w[case[1]] = case[2] end)
			refused.advance(0)
			local result = refused.json(RESULT)
			helpers.assert_eq({ result.verdict, result.codes, result.elapsed_ms }, { "fail", { "reload_refused" }, 0 })
			helpers.assert_eq(lines(refused.events, "error"), { "error The timed reload was refused: " .. case[3] .. "." })
			helpers.assert_nil(refused.files[FOLDER .. "/resume.json"])
			helpers.assert_nil(session.run)
		end
	end)

	helpers.it("records a reload that never tore this state down", function()
		local _, world = reloading()
		world.advance(29999)
		helpers.assert_nil(world.json(RESULT))
		world.advance(1)
		local result = world.json(RESULT)
		helpers.assert_eq({ result.verdict, result.codes, result.elapsed_ms },
			{ "timeout", { "reload_not_started" }, 0 })
		helpers.assert_eq(lines(world.events, "error"),
			{ "error The timed reload was accepted but never tore this state down." })
		helpers.assert_nil(world.files[FOLDER .. "/resume.json"])
	end)

	helpers.it("suspends the run its own reload stops, and its deadline then does nothing", function()
		local session, world = reloading()
		session:stop()
		helpers.assert_eq(lines(world.events, "info")[2], "info Field run r1 suspended for its timed reload.")
		helpers.assert_eq(lines(world.events, "cancel"), { "cancel 30" })
		helpers.assert_nil(session.run)
		world.advance(60000)
		helpers.assert_nil(world.json("results/r1/done.json"))
		helpers.assert_true(world.files[FOLDER .. "/resume.json"] ~= nil)
	end)
end)

--- A successor over the resume file of a suspended run, `change` applied.
local function successor(change, prepare)
	local events = {}
	local FieldRun = Fixture.load(events)
	local world = Fixture.world(events)
	local resume = { schema = 1, request_id = "r1", index = 1, step = "again", steps = { "again", "alpha" },
		deadline_seconds = 1000, requested_ms = 400, started_ms = 100, started_at = "S", verdicts = {},
		order = {}, codes = {} }
	for key, value in pairs(change or {}) do resume[key] = value end
	world.put("resume.json", resume)
	world.put("running.json", { schema = 1, request_id = "r1" })
	if prepare then prepare(world) end
	local session = FieldRun.new({ spec = FieldRun.validate(Fixture.declaration()), folder = FOLDER, pid = 8,
		ports = world.ports })
	session:start()
	world.advance(0)
	return world, events
end

helpers.describe("field run successor", function()
	helpers.it("records the reload with its duration and runs the next step", function()
		local world, events = successor()
		helpers.assert_eq(lines(events, "info")[1], "info Field run r1 resumed after its timed reload (600 ms).")
		local result = world.json(RESULT)
		helpers.assert_eq({ result.verdict, result.codes, result.elapsed_ms, result.report },
			{ "pass", { "reloaded" }, 600, { reload_ms = 600 } })
		helpers.assert_eq(world.json("results/r1/02_alpha.json").verdict, "pass")
		helpers.assert_eq(world.json("results/r1/done.json").order, { "again", "alpha", "config_guard" })
		helpers.assert_eq(world.json("results/r1/done.json").elapsed_ms, 900)
	end)

	helpers.it("fails the reload step with what an earlier step changed, and keeps earlier verdicts", function()
		local world = successor({ codes = { "restored_a" }, verdicts = { before = "pass" }, order = { "before" },
			requested_ms = "soon" })
		local result = world.json(RESULT)
		helpers.assert_eq({ result.verdict, result.codes, result.elapsed_ms },
			{ "fail", { "reloaded", "restored_a" }, 0 })
		local done = world.json("results/r1/done.json")
		helpers.assert_eq({ done.order[1], done.verdicts.before }, { "before", "pass" })
	end)

	helpers.it("runs nothing more without a configuration snapshot", function()
		local world, events = successor(nil, function(w) w.snapshot_raises = true end)
		helpers.assert_eq(lines(events, "error"),
			{ "error The configuration could not be snapshot after the reload; no step runs: unreadable." })
		helpers.assert_eq(world.json("results/r1/02_alpha.json").codes, { "config_unprotected" })
		local guard = world.json("results/r1/03_config_guard.json")
		helpers.assert_eq({ guard.kind, guard.verdict, guard.codes, guard.elapsed_ms },
			{ "guard", "fail", { "snapshot_failed" }, 0 })
		helpers.assert_true(world.json("results/r1/done.json") ~= nil)
	end)

	helpers.it("closes as interrupted on a resume file it cannot use", function()
		local unusable = "warn An unusable field run resume file was left; the run is closed as interrupted."
		for name, change in pairs({ id = { request_id = "a b" }, other = { request_id = "r2" }, steps = { steps = 5 },
			index = { index = 1.5 } }) do
			local world, events = successor(change)
			helpers.assert_eq(lines(events, "warn")[1], unusable, name)
			helpers.assert_nil(world.json(RESULT), name)
		end
		local world, events = successor(nil, function(w) w.put("running.json", "junk") end)
		helpers.assert_eq(lines(events, "warn")[1], unusable)
		helpers.assert_nil(world.files[FOLDER .. "/resume.json"])
	end)

	helpers.it("closes a run that names an undeclared step or no reload at its index", function()
		local world, events = successor({ steps = { "again", "ghost" } })
		helpers.assert_eq(lines(events, "warn")[1],
			"warn The resumed field run names an undeclared step ghost; closed as interrupted.")
		helpers.assert_nil(world.json(RESULT))
		for _, change in ipairs({ { index = 2 }, { index = 3 } }) do
			local other, other_events = successor(change)
			helpers.assert_eq(lines(other_events, "warn"),
				{ "warn Field run r1 was cut short by a reload; closed as interrupted." })
			helpers.assert_eq(other.json("results/r1/done.json").interrupted, true)
		end
	end)
end)
