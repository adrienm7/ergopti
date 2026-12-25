--- tests/unit/diagnostics/engine/field_run/test_field_run_step_transcript.lua

--- ==============================================================================
--- MODULE: Field Run Step Transcript (macOS)
--- DESCRIPTION:
--- What a run writes and logs for each step: a plain answer, the answers that
--- are refused or too late, the deadlines, a download that progresses, the
--- configuration guard and the work queued for after the run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local lines = Fixture.lines

local function forget(events)
	for index = #events, 1, -1 do events[index] = nil end
end

--- A started run of `steps`; `change` as in Fixture.started.
local function running(steps, change)
	local session, world, FieldRun = Fixture.started(change)
	world.request(steps)
	return session, world, FieldRun
end

local function held(_, world)
	world.runners.alpha = function() end
	world.runners.pull = function() end
end

helpers.describe("field run: one plain step", function()
	helpers.it("writes each document and logs each turn in order", function()
		local _, world = running({ "alpha" })
		helpers.assert_eq(world.events, {
			"remove request.json", "write running.json", "write results/r1/accepted.json",
			"start Field run r1 started: 1 step(s) within 1000 s.",
			"info Field run step 1/1 'alpha' started.", "after 45", "run alpha", "cancel 45",
			"write results/r1/01_alpha.json",
			"evidence Field run step result: step=alpha verdict=pass codes=ok",
			"config_restore", "write results/r1/02_config_guard.json",
			"evidence Field run step result: step=config_guard verdict=pass codes=none",
			"write results/r1/done.json", "remove running.json", "success Field run r1 finished.",
		})
		helpers.assert_eq(world.json("results/r1/accepted.json"), { schema = 1, request_id = "r1", pid = 7,
			steps = { "alpha" }, deadline_seconds = 1000, started_at = "T1000" })
		helpers.assert_eq(world.json("results/r1/01_alpha.json"), { schema = 1, request_id = "r1", index = 1,
			step = "alpha", kind = "field_check", verdict = "pass", codes = { "ok" }, started_at = "T1000",
			finished_at = "T1000", elapsed_ms = 0, deadline_ms = 45000, report = { from = "alpha" },
			log_window = { lines = {}, truncated = false } })
		helpers.assert_eq(world.json("results/r1/02_config_guard.json"), { schema = 1, request_id = "r1", index = 2,
			step = "config_guard", kind = "guard", verdict = "pass", codes = {}, started_at = "T1000",
			finished_at = "T1000", elapsed_ms = 0, deadline_ms = 0, report = {},
			log_window = { lines = {}, truncated = false } })
	end)

	helpers.it("measures the step and keeps the newest log lines of it", function()
		local _, world = running({ "alpha" }, held)
		world.now = 3500
		world.ring = { "a", "b", "c", "d" }
		world.finishers.alpha("fail", { "one", "two words", 4 }, "not a table")
		local result = world.json("results/r1/01_alpha.json")
		helpers.assert_eq({ result.elapsed_ms, result.codes, result.report, result.log_window },
			{ 2500, { "one", "redacted", "4" }, {}, { lines = { "b", "c", "d" }, truncated = true } })
		helpers.assert_eq(lines(world.events, "evidence")[1],
			"evidence Field run step result: step=alpha verdict=fail codes=one,redacted,4")
	end)

	helpers.it("refuses an undeclared verdict", function()
		local _, world = running({ "alpha" }, held)
		world.finishers.alpha("great", { "x" })
		helpers.assert_eq(lines(world.events, "error"), { "error Field run step 'alpha' gave an undeclared verdict great." })
		local result = world.json("results/r1/01_alpha.json")
		helpers.assert_eq({ result.verdict, result.codes }, { "fail", { "undeclared_verdict" } })
	end)

	helpers.it("drops a second answer and says what it was", function()
		local _, world = running({ "alpha" }, held)
		world.finishers.alpha("pass", {})
		forget(world.events)
		world.finishers.alpha("fail", { "late", "" })
		world.finishers.alpha("skip", "none")
		helpers.assert_eq(world.events, {
			"warn Field run step 'alpha' answered twice; second answer fail (late,empty) dropped.",
			"warn Field run step 'alpha' answered twice; second answer skip (no code) dropped." })
	end)

	helpers.it("records a runner that raises", function()
		local _, world = running({ "alpha" }, function(_, w) w.runners.alpha = function() error("broken", 0) end end)
		helpers.assert_eq(lines(world.events, "error"), { "error Field run step 'alpha' raised: broken" })
		helpers.assert_eq(world.json("results/r1/01_alpha.json").codes, { "raised" })
	end)
end)

helpers.describe("field run: deadlines", function()
	helpers.it("times a step out at its deadline and logs a later answer", function()
		local _, world = running({ "alpha" }, held)
		world.advance(44999)
		helpers.assert_nil(world.json("results/r1/01_alpha.json"))
		world.advance(1)
		local result = world.json("results/r1/01_alpha.json")
		helpers.assert_eq({ result.verdict, result.codes, result.elapsed_ms }, { "timeout", { "deadline_45s" }, 45000 })
		forget(world.events)
		world.finishers.alpha("pass", {})
		helpers.assert_eq(world.events,
			{ "info Field run step 'alpha' answered pass (no code) after its timeout; the timeout stands." })
	end)

	helpers.it("caps a step by what is left of the request and skips the steps past it", function()
		local _, world = running({ "alpha", "pull" }, function(spec, w)
			spec.deadline_seconds.default = 1000
			held(spec, w)
		end)
		helpers.assert_eq(world.json("results/r1/01_alpha.json"), nil)
		world.now = world.now + 1000000
		world.finishers.alpha("pass", {})
		world.advance(0)
		helpers.assert_eq(world.json("results/r1/02_pull.json").codes, { "global_deadline" })
		helpers.assert_eq(world.json("results/r1/02_pull.json").verdict, "skip")
	end)

	helpers.it("extends a download while it progresses and names the stall or the bound", function()
		local _, world = running({ "pull" }, held)
		helpers.assert_eq(lines(world.events, "after"), { "after 60" })
		world.mark = 2
		world.advance(60000)
		world.mark = 3
		world.advance(60000)
		helpers.assert_eq(lines(world.events, "debug"), {
			"debug Field run step 'pull' still progressing after 60 s; deadline extended.",
			"debug Field run step 'pull' still progressing after 120 s; deadline extended." })
		world.advance(60000)
		helpers.assert_eq(world.json("results/r1/01_pull.json").codes, { "stalled_60s" })
	end)

	helpers.it("lets a progressing download use the time later steps leave, then ends it at that bound", function()
		local _, world = running({ "pull" }, held)
		for _ = 1, 16 do
			world.mark = world.mark + 1
			world.advance(60000)
		end
		helpers.assert_eq(lines(world.events, "after")[17], "after 40")
		world.mark = world.mark + 1
		world.advance(40000)
		local result = world.json("results/r1/01_pull.json")
		helpers.assert_eq({ result.codes, result.deadline_ms }, { { "bound_1000s" }, 1000000 })
	end)

	helpers.it("keeps for the later steps the time their bounds need", function()
		local _, world = running({ "pull", "again" }, held)
		world.mark = nil
		world.advance(60000)
		helpers.assert_eq(world.json("results/r1/01_pull.json").deadline_ms, 970000)
	end)
end)

helpers.describe("field run: steps that are not run", function()
	helpers.it("records a person step and a disabled step with their reason", function()
		local _, world = running({ "alpha", "pull" }, function(spec)
			spec.steps[1].person, spec.steps[1].reason = "needs_person", "hands"
			spec.steps[2].disabled = "harmful"
		end)
		world.advance(0)
		local first, second = world.json("results/r1/01_alpha.json"), world.json("results/r1/02_pull.json")
		helpers.assert_eq({ first.verdict, first.codes, first.elapsed_ms }, { "needs_person", { "hands" }, 0 })
		helpers.assert_eq({ second.verdict, second.codes, second.elapsed_ms }, { "skip", { "harmful" }, 0 })
		helpers.assert_eq(lines(world.events, "run "), {})
		helpers.assert_eq(world.json("results/r1/done.json").order, { "alpha", "pull", "config_guard" })
	end)

	helpers.it("runs no step without a configuration snapshot", function()
		local _, world = running({ "alpha", "pull" }, function(_, w) w.snapshot_raises = true end)
		helpers.assert_eq(lines(world.events, "error"),
			{ "error The configuration could not be snapshot; no step runs: unreadable." })
		helpers.assert_eq(lines(world.events, "run "), {})
		helpers.assert_eq(world.json("results/r1/02_pull.json").codes, { "config_unprotected" })
		local guard = world.json("results/r1/03_config_guard.json")
		helpers.assert_eq({ guard.kind, guard.verdict, guard.codes, guard.elapsed_ms },
			{ "guard", "fail", { "snapshot_failed" }, 0 })
		helpers.assert_eq(world.json("results/r1/done.json").verdicts, { alpha = "skip", pull = "skip",
			config_guard = "fail" })
	end)
end)
