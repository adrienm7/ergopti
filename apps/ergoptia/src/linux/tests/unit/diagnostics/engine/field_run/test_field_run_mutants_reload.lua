--- tests/unit/diagnostics/engine/field_run/test_field_run_mutants_reload.lua

--- ==============================================================================
--- MODULE: Field Run Reload Edges (Linux)
--- DESCRIPTION:
--- The timed reload's refusals, its suspension by the daemon's stop, its own
--- timeout and the successor's resumption.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.diagnostics.field_run_logged")
local World = require("tests.support.diagnostics.field_run_world")


local count = Logged.count
local FOLDER = World.FOLDER
local RESULT = "results/r/01_driver_reload.json"

local function reload_run(reload)
	local session, w, lines = Logged.started()
	if reload then w.ports.reload = reload end
	w.request({ "driver_reload" })
	return session, w, lines
end

helpers.describe("field run reload refusals", function()
	helpers.it("names each refusal in its codes and its log", function()
		for _, case in ipairs({
			{ function() return false, "busy" end, { "reload_refused", "reload_busy" }, "busy" },
			{ function() return false end, { "reload_refused" }, "refused" },
			{ function() error("boom", 0) end, { "reload_refused" }, "boom" },
		}) do
			local _, w, lines = reload_run(case[1])
			local result = w.json(RESULT)
			helpers.assert_eq({ result.codes, result.elapsed_ms }, { case[2], 0 })
			helpers.assert_eq(count(lines, "error", "The timed reload was refused: " .. case[3] .. "."), 1)
			helpers.assert_eq(count(lines, "info", "Field run step 1/1 'driver_reload' started."), 1)
			helpers.assert_eq(count(lines, "info", "Field run step 1/1 'driver_reload': asking for the timed reload."), 1)
		end
	end)

	helpers.it("names a missing owner, an unwritten resume file and a changed configuration", function()
		local session, w, lines = Logged.started()
		w.ports.reload = nil
		w.request({ "driver_reload" })
		helpers.assert_eq(w.json(RESULT).elapsed_ms, 0)
		helpers.assert_eq(count(lines, "error", "The field run has no reload owner: the timed reload cannot be asked for."), 1)
		session, w, lines = Logged.started()
		w.refuse_write = "resume.json"
		local reads = 0
		w.ports.config_bytes = function() reads = reads + 1; return reads == 1 and "a" or "b" end
		w.request({ "driver_reload" })
		helpers.assert_eq(w.json(RESULT).elapsed_ms, 0)
		helpers.assert_eq(w.json("results/r/done.json").interrupted, false)
		helpers.assert_eq(count(lines, "error", "A field run step before the timed reload changed config.toml."), 1)
		helpers.assert_nil(session.run)
	end)

	helpers.it("closes a run stopped while its refused reload is recorded", function()
		local session, w = Logged.started()
		w.ports.reload = function() return false end
		Logged.stop_on_write(session, w, "01_driver_reload")
		w.request({ "driver_reload" })
		helpers.assert_eq(w.json("results/r/done.json").cause, { kind = "teardown", step = "driver_reload" })
	end)
end)

helpers.describe("field run reload suspension and timeout", function()
	helpers.it("suspends the run its own restart stops", function()
		local session, w, lines = reload_run()
		session:stop()
		helpers.assert_eq(w.pending(), 0)
		helpers.assert_nil(session.run)
		helpers.assert_nil(w.json("results/r/done.json"))
		helpers.assert_eq(count(lines, "info", "Field run r suspended for its timed reload."), 1)
	end)

	helpers.it("keeps the resume file when the restart stops the daemon at once", function()
		local session, w = Logged.started()
		w.ports.reload = function() session:stop(); return true end
		w.request({ "driver_reload" })
		w.flush(60000)
		helpers.assert_eq(w.json("resume.json").step, "driver_reload")
		helpers.assert_nil(w.json(RESULT))
	end)

	helpers.it("records a reload that never stopped the daemon, then closes on a stop", function()
		local session, w, lines = Logged.started()
		Logged.stop_on_write(session, w, "01_driver_reload")
		w.request({ "driver_reload" })
		w.flush(60000)
		helpers.assert_eq(w.json(RESULT).elapsed_ms, 0)
		helpers.assert_eq(w.json("results/r/done.json").interrupted, true)
		helpers.assert_eq(w.cancelled, {})
		helpers.assert_eq(count(lines, "error", "The timed reload was accepted but never stopped this daemon."), 1)
	end)

	helpers.it("times out a reload whose timer port gave no handle", function()
		local _, w = Logged.started()
		local fire
		local after = w.ports.after
		w.ports.after = function(ms, fn)
			if ms == 0 then return after(ms, fn) end
			fire = fn
		end
		w.request({ "driver_reload" })
		fire()
		helpers.assert_eq(w.json(RESULT).verdict, "timeout")
	end)
end)

helpers.describe("field run successor edges", function()
	local function successor(change, reload_ms, prepare)
		local module, lines = Logged.load()
		local w = World.world()
		local resume = World.resume_file(change)
		w.files[FOLDER .. "/resume.json"] = resume
		w.files[FOLDER .. "/running.json"] = '{"schema":1,"request_id":"r"}'
		local session = module.new({ spec = World.shipped(), folder = FOLDER, pid = 2, ports = w.ports,
			reload_ms = reload_ms })
		if prepare then prepare(w) end
		session:start()
		return w, lines
	end

	helpers.it("refuses a resume file naming an unknown step among known ones", function()
		local w, lines = successor({ steps = { "driver_reload", "ghost" } })
		w.flush()
		helpers.assert_nil(w.json(RESULT))
		helpers.assert_eq(count(lines, "warn",
			"An unusable field run resume file was left; the run is closed as interrupted."), 1)
	end)

	helpers.it("logs an undeclared verdict", function()
		local w, lines = successor({ verdicts = { driver_reload = "great" } })
		w.flush()
		helpers.assert_eq(count(lines, "warn",
			"The resumed field run carries an undeclared verdict; closed as interrupted."), 1)
	end)

	helpers.it("says whether the reload was measured", function()
		local w, lines = successor({}, 12)
		w.flush()
		helpers.assert_eq(count(lines, "info", "Field run r resumed after its timed reload (12 ms)."), 1)
		w, lines = successor({})
		w.flush()
		helpers.assert_eq(count(lines, "info", "Field run r resumed after its timed reload (unmeasured)."), 1)
		helpers.assert_eq(w.json(RESULT).elapsed_ms, 0)
	end)

	helpers.it("counts the time before and during the reload against the run", function()
		local w = successor({ elapsed_ms = 40000, steps = { "driver_reload", "field_composer" } }, 10000, function(world)
			world.now = 1000
			world.ports.run_check = function() return true end
			local write = world.ports.write
			world.ports.write = function(path, text)
				if path:find("running.json", 1, true) then world.marked = true end
				return write(path, text)
			end
		end)
		w.flush()
		helpers.assert_eq(w.marked, true)
		helpers.assert_nil(w.json("results/r/02_field_composer.json"))
		w.flush(50000)
		helpers.assert_eq(w.json("results/r/02_field_composer.json").deadline_ms, 50000)
		helpers.assert_eq(w.json("results/r/done.json").elapsed_ms, 100000)
	end)
end)
