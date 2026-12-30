--- tests/unit/diagnostics/engine/field_run/test_field_run_mutants_run.lua

--- ==============================================================================
--- MODULE: Field Run Step and Stop Edges (Linux)
--- DESCRIPTION:
--- What a run logs, times and cancels, and how a stop closes it at each moment.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.diagnostics.field_run_logged")
local World = require("tests.support.diagnostics.field_run_world")

local count = Logged.count
local FOLDER = World.FOLDER

local function hanging() return true end

helpers.describe("field run publications and logs", function()
	helpers.it("logs a run from its start to its guard", function()
		local session, w, lines, module = Logged.started()
		helpers.assert_true(getmetatable(session) == module.Session)
		w.files[FOLDER .. "/request.json"] = '{"schema":1,"request_id":"r","steps":["field_composer"]}'
		helpers.assert_eq(session:handle(), true)
		w.flush()
		helpers.assert_eq(count(lines, "start", "Field run r started: 1 step(s) within 480 s."), 1)
		helpers.assert_eq(count(lines, "info", "Field run step 1/1 'field_composer' started."), 1)
		helpers.assert_eq(count(lines, "evidence", "Field run step result: step=field_composer verdict=pass codes=none"), 1)
		helpers.assert_eq(w.json("results/r/02_config_guard.json").kind, "guard")
		helpers.assert_eq(#w.removed > 0, true)
		for _, path in ipairs(w.removed) do helpers.assert_eq(path == FOLDER .. "/resume.json", false) end
		helpers.assert_eq(count(lines, "warn", "An unusable field run resume file was left; the run is closed as interrupted."), 0)
	end)

	helpers.it("removes no running marker from a clean folder", function()
		local _, w = Logged.started()
		helpers.assert_eq(w.removed, {})
	end)

	helpers.it("logs codes, a failed guard, a late answer and a raising check", function()
		local session, w, lines = Logged.started({ run_check = hanging })
		w.request({ "field_composer" })
		local step = session.spec.step_by_id.field_composer
		session:record(1, step, { verdict = "fail", codes = { "a" } })
		session:record(1, step, { verdict = "fail", codes = { "a", "b" } })
		session:record(1, step, { verdict = "fail", codes = { "" } })
		local result = w.json("results/r/01_field_composer.json")
		helpers.assert_eq({ result.codes, result.elapsed_ms, result.deadline_ms }, { { "unsafe_code" }, 0, 0 })
		for _, codes in ipairs({ "a", "a,b", "unsafe_code" }) do
			helpers.assert_eq(count(lines, "evidence",
				"Field run step result: step=field_composer verdict=fail codes=" .. codes), 1, codes)
		end
		helpers.assert_eq(count(lines, "warn",
			"Field run step 'field_composer' gave a code outside the shared code rule; replaced."), 1)
		_, w, lines = Logged.started({ run_check = function(_, on_result)
			on_result({ passed = true, steps = {} })
			on_result({ passed = false, steps = {} })
			error("kaput", 0)
		end })
		w.request({ "field_composer" })
		helpers.assert_eq(count(lines, "info",
			"Field run step 'field_composer' answered fail after it was settled; dropped."), 2)
		helpers.assert_eq(count(lines, "error", "Field run step 'field_composer' raised: kaput"), 1)
	end)

	helpers.it("logs a refusal, an unwritten file and an earlier cut run", function()
		local session, w, lines = Logged.started()
		session:refuse("r", "busy")
		helpers.assert_eq(count(lines, "warn", "Field run request r refused: busy."), 1)
		w.refuse_write = "/x"
		session:publish("running", "/x", { schema = 1, request_id = "r" })
		helpers.assert_eq(count(lines, "error", "Field run file /x could not be written: false."), 1)
		session:close_as_interrupted("old", "restart")
		helpers.assert_eq(count(lines, "warn",
			"Field run old was cut short by an earlier daemon (restart); closed as interrupted."), 1)
	end)
end)

helpers.describe("field run publications and logs, continued", function()
	helpers.it("lets a refusal lack the identifier a declaration lists", function()
		local session, w = Logged.started()
		session.spec.documents.refused.request_id = true
		session:refuse(nil, "failed")
		helpers.assert_eq(w.json("refused.json").reason, "failed")
	end)

	helpers.it("blames the publisher of an incomplete document", function()
		local session = Logged.started()
		local here = debug.getinfo(1, "S").short_src
		for kind, message in pairs({ running = "the running document lacks schema",
			nope = "undeclared document kind nope" }) do
			local line
			local function ask()
				line = debug.getinfo(1, "l").currentline + 1
				local written = session:publish(kind, "/x", { request_id = "r" })
				return written
			end
			local ok, err = pcall(ask)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, here .. ":" .. line .. ": field run: " .. message)
		end
	end)

	helpers.it("says why its folder could not be created", function()
		local module = Logged.load()
		local w = World.world()
		w.ports.make_dir = function() return false end
		local session = module.new({ spec = World.shipped(), folder = FOLDER, pid = 1, ports = w.ports })
		local ok, err = pcall(session.start, session)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(err, "the field run folder could not be created")
	end)
end)

helpers.describe("field run step timing", function()
	helpers.it("times a step and the guard from their own starts", function()
		local answer
		local _, w = Logged.started({ run_check = function(_, on_result) answer = on_result; return true end })
		w.now = 100
		local reads = 0
		w.ports.config_bytes = function()
			reads = reads + 1
			if reads > 1 then w.now = w.now + 7; return "b" end
			return "a"
		end
		w.request({ "field_composer" })
		w.now = w.now + 5
		answer({ passed = true, steps = {} })
		w.flush()
		helpers.assert_eq(w.json("results/r/01_field_composer.json").elapsed_ms, 5)
		helpers.assert_eq(w.json("results/r/02_config_guard.json").elapsed_ms, 7)
	end)

	helpers.it("logs the guard's failure and runs a step with one millisecond left", function()
		local w
		local _, made, lines = Logged.started({ run_check = function(check, on_result)
			w.now = w.now + (check == "composer" and 59999 or 0)
			w.config = "b"
			on_result({ passed = true, steps = {} })
			return true
		end })
		w = made
		w.request({ "field_composer", "field_network" }, 60)
		local result = w.json("results/r/02_field_network.json")
		helpers.assert_eq({ result.verdict, result.deadline_ms }, { "pass", 1 })
		helpers.assert_eq(count(lines, "error", "A field run step changed config.toml."), 1)
	end)

	helpers.it("goes on to the end after a step skipped by the run's deadline", function()
		local w
		local _, made = Logged.started({ run_check = function(_, on_result)
			w.now = w.now + 60000
			on_result({ passed = true, steps = {} })
			return true
		end })
		w = made
		w.request({ "field_composer", "field_network" }, 60)
		helpers.assert_eq(w.json("results/r/done.json").interrupted, false)
	end)

	helpers.it("never cancels a timer that already fired", function()
		local session, w = Logged.started({ run_check = hanging })
		w.request({ "field_composer", "field_network" })
		w.flush(120000)
		helpers.assert_eq(w.json("results/r/01_field_composer.json").verdict, "timeout")
		helpers.assert_eq(w.cancelled, {})
		session:stop()
		helpers.assert_eq(#w.cancelled, 1)
		helpers.assert_eq(w.cancelled[1].ms, 90000)
	end)
end)

helpers.describe("field run step timing, continued", function()
	helpers.it("forgets the timer of an answered step", function()
		local answers = {}
		local session, w = Logged.started({ run_check = function(_, on_result)
			answers[#answers + 1] = on_result
			return true
		end })
		w.request({ "field_composer", "field_network" })
		answers[1]({ passed = true, steps = {} })
		w.flush()
		helpers.assert_eq(#w.cancelled, 1)
		session:stop()
		helpers.assert_eq(#w.cancelled, 2)
		helpers.assert_eq(w.cancelled[2].ms, 90000)
	end)

	helpers.it("settles a step whose timer port gave no handle", function()
		local _, w = Logged.started({ run_check = hanging })
		local fire = {}
		local after = w.ports.after
		w.ports.after = function(ms, fn)
			if ms == 0 then return after(ms, fn) end
			fire[#fire + 1] = fn
		end
		w.request({ "field_composer" })
		fire[1]()
		helpers.assert_eq(w.json("results/r/01_field_composer.json").verdict, "timeout")
	end)
end)

helpers.describe("field run stop behaviour", function()
	helpers.it("closes a running step as interrupted by the teardown", function()
		local session, w, lines = Logged.started({ run_check = hanging })
		w.request({ "field_composer" })
		helpers.assert_eq(w.pending(), 1)
		session:stop()
		helpers.assert_eq(w.pending(), 0)
		helpers.assert_nil(session.run)
		helpers.assert_eq(w.json("results/r/done.json").cause, { kind = "teardown", step = "field_composer" })
		helpers.assert_eq(count(lines, "warn", "Field run r cut short by the daemon's stop; closed as interrupted."), 1)
	end)

	helpers.it("tells an in-app observer its run was interrupted", function()
		local session = Logged.started({ run_check = hanging })
		local told
		assert(session:submit_in_app({ finished = function(event) told = event end }))
		session:stop()
		helpers.assert_eq(told.interrupted, true)
	end)

	helpers.it("names no step when stopped before the first one ran", function()
		local session, w = Logged.started()
		Logged.stop_on_write(session, w, "01_field_composer")
		local write = w.ports.write
		w.ports.write = function(path, text)
			if path:find("accepted.json", 1, true) then w.now = w.now + 1000000 end
			return write(path, text)
		end
		w.request({ "field_composer" })
		helpers.assert_eq(w.json("results/r/done.json").cause, { kind = "teardown", step = "none" })
	end)

	helpers.it("cancels its pending turn once", function()
		local session, w = Logged.started()
		w.on_change("request.json")
		session:stop()
		session:stop()
		helpers.assert_eq(#w.cancelled, 1)
	end)

	helpers.it("asks no cancellation with nothing pending", function()
		local session, w = Logged.started()
		local asked = 0
		w.ports.cancel = function() asked = asked + 1 end
		session:stop()
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("stops a session that never watched", function()
		local module = Logged.load()
		local w = World.world()
		local session = module.new({ spec = World.shipped(), folder = FOLDER, pid = 1, ports = w.ports })
		helpers.assert_eq(session:stop(), true)
	end)
end)

helpers.describe("field run stop behaviour, continued", function()
	helpers.it("closes its watcher once and logs a close that failed", function()
		local module, lines = Logged.load()
		local w = World.world()
		local closes = 0
		w.ports.watch = function()
			return { close = function() closes = closes + 1; return false end }
		end
		local session = module.new({ spec = World.shipped(), folder = FOLDER, pid = 1, ports = w.ports })
		session:start()
		session:stop()
		session:stop()
		helpers.assert_eq(closes, 1)
		helpers.assert_eq(count(lines, "error", "The field run folder watcher could not stop: false."), 1)
	end)
end)
