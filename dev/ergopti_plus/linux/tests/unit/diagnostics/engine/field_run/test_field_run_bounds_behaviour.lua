--- tests/unit/diagnostics/engine/field_run/test_field_run_bounds_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Step Bounds Behaviour (Linux)
--- DESCRIPTION:
--- The step deadlines and the run's own bounds, the failed publications and the
--- request watcher.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_world")

local FieldRun = require("diagnostics.engine.field_run.field_run")

local shipped = World.shipped
local world = World.world
local started = World.started
local FOLDER = World.FOLDER

helpers.describe("field run step bounds behaviour", function()
	helpers.it("bounds a step by its own deadline or what is left of the run", function()
		local session, w = started({ run_check = function() return true end })
		w.request({ "field_composer" }, 60)
		local deadline
		for handle in pairs(w.timers) do deadline = handle.ms end
		helpers.assert_eq(deadline, 60000, "the run has 60 s, the step 120")
		w.flush(59999)
		helpers.assert_nil(w.json("results/r/01_field_composer.json"))
		w.flush(1)
		local result = w.json("results/r/01_field_composer.json")
		helpers.assert_eq({ result.verdict, result.codes, result.deadline_ms, result.elapsed_ms },
			{ "timeout", { "deadline_60s" }, 60000, 60000 })
		helpers.assert_true(session.run == nil)
	end)

	helpers.it("skips the steps left once the run's deadline passed", function()
		local w
		local _, made = started({ run_check = function(check, on_result)
			w.now = w.now + 60000
			on_result({ check = check, passed = true, steps = {} })
			return true
		end })
		w = made
		w.request({ "field_composer", "field_network" }, 60)
		local result = w.json("results/r/02_field_network.json")
		helpers.assert_eq({ result.verdict, result.codes, result.elapsed_ms, result.deadline_ms },
			{ "skip", { "global_deadline" }, 0, 0 })
		helpers.assert_eq(w.json("results/r/01_field_composer.json").elapsed_ms, 60000)
	end)

	helpers.it("fails a raising check and cancels its timer", function()
		local _, w = started({ run_check = function() error("kaput") end })
		w.request({ "field_composer" })
		helpers.assert_eq(w.json("results/r/01_field_composer.json").codes, { "raised" })
		helpers.assert_eq(w.json("results/r/01_field_composer.json").verdict, "fail")
		helpers.assert_eq(w.pending(), 0)
		helpers.assert_eq(w.cancelled[1].ms, 120000)
	end)

	helpers.it("records a step once when its check answers twice", function()
		local results = 0
		local _, w = started({ run_check = function(_, on_result)
			on_result({ passed = true, steps = {} })
			on_result({ passed = false, steps = {} })
			return true
		end })
		local write = w.ports.write
		w.ports.write = function(path, text)
			if path:find("01_field_composer", 1, true) then results = results + 1 end
			return write(path, text)
		end
		w.request({ "field_composer" })
		helpers.assert_eq(results, 1)
		helpers.assert_eq(w.json("results/r/01_field_composer.json").verdict, "pass")
	end)

end)

helpers.describe("field run late answer and verdict behaviour", function()
	helpers.it("ignores the late answer of an interrupted run", function()
		local answer
		local session, w = started({ run_check = function(_, on_result) answer = on_result; return true end })
		w.request({ "field_composer" })
		session:stop()
		answer({ passed = true, steps = {} })
		helpers.assert_nil(w.json("results/r/01_field_composer.json"))
		helpers.assert_eq(w.pending(), 0)
	end)

	helpers.it("fails an undeclared verdict and sanitizes codes", function()
		local session, w = started({ run_check = function() return true end })
		w.request({ "field_composer" })
		session:record(1, session.spec.step_by_id.field_composer, { verdict = "great", codes = { "x" } })
		local result = w.json("results/r/01_field_composer.json")
		helpers.assert_eq({ result.verdict, result.codes }, { "fail", { "undeclared_verdict" } })
		session:record(1, session.spec.step_by_id.field_composer,
			{ verdict = "pass", codes = { "a b", "ok" }, elapsed_ms = 5.9, deadline_ms = 7.9 })
		result = w.json("results/r/01_field_composer.json")
		helpers.assert_eq({ result.codes, result.elapsed_ms, result.deadline_ms }, { { "redacted", "ok" }, 5, 7 })
		helpers.assert_eq({ result.started_at, result.finished_at, result.report }, { "T", "T", {} })
	end)

end)

helpers.describe("field run publication and watcher behaviour", function()
	helpers.it("throws when a document lacks a declared key", function()
		local session = started()
		local ok, err = pcall(session.publish, session, "running", "/x", { schema = 1 })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "field run: the running document lacks request_id")
		helpers.assert_eq(session:publish("running", "/x", { schema = 1 }, "request_id"), true, "a key that may lack")
		ok, err = pcall(session.publish, session, "nope", "/x", {})
		helpers.assert_contains(err, "field run: undeclared document kind nope")
	end)

	helpers.it("answers false for a write refused or raising", function()
		local session, w = started()
		w.refuse_write = "/x"
		local document = { schema = 1, request_id = "a" }
		helpers.assert_eq(session:publish("running", "/x", document), false)
		w.refuse_write = nil
		helpers.assert_eq(session:publish("running", "/y", document), true)
		helpers.assert_eq(w.files["/y"]:sub(-1), "\n")
		w.ports.write = function() error("disk") end
		helpers.assert_eq(session:publish("running", "/x", document), false)
		w.ports.write = function() return 1 end
		helpers.assert_eq(session:publish("running", "/x", document), false)
	end)

	helpers.it("does not rewrite a done marker already there", function()
		local session, w = started()
		local done = FOLDER .. "/results/old/done.json"
		w.files[done] = "mine"
		session:close_as_interrupted("old", "restart")
		helpers.assert_eq(w.files[done], "mine")
		session:close_as_interrupted("new", "restart")
		local marker = w.json("results/new/done.json")
		helpers.assert_eq({ marker.interrupted, marker.cause.kind, marker.request_id, marker.pid, marker.finished_at },
			{ true, "restart", "new", 1, "T" })
	end)

	helpers.it("removes a running marker it cannot read, writing nothing", function()
		for _, text in ipairs({ "junk", '{"request_id":"a b"}', "3" }) do
			local w = world()
			w.files[FOLDER .. "/running.json"] = text
			FieldRun.new({ spec = shipped(), folder = FOLDER, pid = 1, ports = w.ports }):start()
			helpers.assert_nil(w.files[FOLDER .. "/running.json"], text)
			local left = 0
			for path in pairs(w.files) do if path:find("done.json", 1, true) then left = left + 1 end end
			helpers.assert_eq(left, 0)
		end
	end)

	helpers.it("watches only for the request file, and only while active and idle", function()
		local session, w = started()
		w.on_change("other.json")
		helpers.assert_eq(w.pending(), 0)
		w.on_change("request.json")
		w.on_change("request.json")
		helpers.assert_eq(w.pending(), 1, "one pending turn")
		helpers.assert_eq(session:stop(), true)
		helpers.assert_eq(w.pending(), 0, "the stop cancels the pending turn")
		w.on_change("request.json")
		helpers.assert_eq(w.pending(), 0)
	end)

	helpers.it("answers false when its watcher cannot close", function()
		for _, key in ipairs({ "close_refused", "close_raises" }) do
			local session, w = started()
			w[key] = true
			helpers.assert_eq(session:stop(), false, key)
			helpers.assert_nil(w.files[FOLDER .. "/ready.json"])
		end
	end)

	helpers.it("fails to start without a watcher", function()
		local w = world()
		w.ports.watch = function() return nil, "no inotify" end
		local session = FieldRun.new({ spec = shipped(), folder = FOLDER, pid = 1, ports = w.ports })
		local ok, err = pcall(session.start, session)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(err, "the field run folder watcher did not start: no inotify")
	end)
end)
