--- tests/unit/diagnostics/engine/field_run/test_field_run_reload_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Reload Step Behaviour (Linux)
--- DESCRIPTION:
--- The reload step and the resume file's admission in the successor.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_world")

local Json = require("core.text.engine.json")
local FieldRun = require("diagnostics.engine.field_run.field_run")

local shipped = World.shipped
local world = World.world
local started = World.started
local FOLDER = World.FOLDER

helpers.describe("field run reload step behaviour", function()
	helpers.it("fails without a reload owner or with an unwritable resume file", function()
		local _, w = started()
		w.ports.reload = nil
		w.request({ "driver_reload" })
		helpers.assert_eq(w.json("results/r/01_driver_reload.json").codes, { "reload_unavailable" })
		helpers.assert_eq(w.json("results/r/done.json").interrupted, false)
		_, w = started()
		w.refuse_write = "resume.json"
		local asked = 0
		w.ports.reload = function() asked = asked + 1; return true end
		w.request({ "driver_reload" })
		local result = w.json("results/r/01_driver_reload.json")
		helpers.assert_eq({ result.verdict, result.codes, asked }, { "fail", { "resume_unwritten" }, 0 })
	end)

	helpers.it("writes what the successor needs", function()
		local _, w = started()
		w.now = 5
		w.request({ "driver_reload" }, 100)
		local resume = w.json("resume.json")
		helpers.assert_eq({ resume.request_id, resume.index, resume.step, resume.steps, resume.deadline_seconds,
			resume.started_at, resume.elapsed_ms, resume.verdicts, resume.order, resume.codes },
			{ "r", 1, "driver_reload", { "driver_reload" }, 100, "T", 0, {}, {}, {} })
	end)

	helpers.it("times out an accepted reload after the step's deadline", function()
		local _, w = started()
		w.request({ "driver_reload" })
		w.flush(59999)
		helpers.assert_nil(w.json("results/r/01_driver_reload.json"))
		w.flush(1)
		local result = w.json("results/r/01_driver_reload.json")
		helpers.assert_eq({ result.verdict, result.deadline_ms }, { "timeout", 60000 })
	end)

	local function resume_file(change)
		local resume = { schema = 1, request_id = "r", index = 1, step = "driver_reload", steps = { "driver_reload" },
			deadline_seconds = 100, started_at = "s", elapsed_ms = 0, verdicts = {}, order = Json.array({}),
			codes = Json.array({}) }
		for key, value in pairs(change) do resume[key] = value end
		return Json.encode(resume)
	end

	local function successor(change, running, reload_ms)
		local w = world()
		w.files[FOLDER .. "/resume.json"] = resume_file(change or {})
		w.files[FOLDER .. "/running.json"] = running or '{"schema":1,"request_id":"r"}'
		local session = FieldRun.new({ spec = shipped(), folder = FOLDER, pid = 2, ports = w.ports,
			reload_ms = reload_ms })
		session:start()
		w.flush()
		return w, session
	end

	helpers.it("refuses each unusable field of the resume file", function()
		for name, change in pairs({
			schema = { schema = 2 }, started = { started_at = 1 }, index = { index = 1.5 }, deadline = { deadline_seconds = "x" },
			elapsed = { elapsed_ms = -1 }, fraction = { elapsed_ms = 0.5 }, verdicts = { verdicts = 1 }, order = { order = 1 },
			codes = { codes = 1 }, step = { step = "field_tray" }, unknown = { steps = { "ghost" } },
			past = { index = 2 }, id = { request_id = "a b" },
		}) do
			local w = successor(change)
			helpers.assert_nil(w.json("results/r/01_driver_reload.json"), name)
		end
		helpers.assert_nil(successor(nil, '{"request_id":"z"}').json("results/r/01_driver_reload.json"))
		helpers.assert_nil(successor(nil, "junk").json("results/r/01_driver_reload.json"))
	end)

	helpers.it("resumes with the measured time counted against the deadline", function()
		local w, session = successor({ elapsed_ms = 0, deadline_seconds = 100 }, nil, 12.7)
		local result = w.json("results/r/01_driver_reload.json")
		helpers.assert_eq({ result.verdict, result.elapsed_ms, result.report.reload_ms, result.deadline_ms, result.codes },
			{ "pass", 12, 12, 60000, { "reloaded" } })
		helpers.assert_eq(w.json("results/r/done.json").elapsed_ms, 12)
		helpers.assert_true(session.run == nil)
	end)
end)
