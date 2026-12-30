--- tests/unit/diagnostics/engine/field_run/test_field_run_guard_transcript.lua

--- ==============================================================================
--- MODULE: Field Run Guard And After-Run Transcript (macOS)
--- DESCRIPTION:
--- What the configuration guard reports and reloads, the work queued for after
--- a run, the owner's answers and the guided step's ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local lines = Fixture.lines

local function guarded(restore, change)
	local _, world = Fixture.started(function(spec, w)
		w.restore = restore
		if change then change(spec, w) end
	end)
	world.request({ "alpha" })
	return world, world.json("results/r1/02_config_guard.json")
end

helpers.describe("field run configuration guard", function()
	helpers.it("fails and names what a step changed", function()
		local world, guard = guarded({ restored = { "a", "b" }, failed = { "c" } })
		helpers.assert_eq({ guard.verdict, guard.codes }, { "fail", { "restored_a", "restored_b", "restore_failed_c" } })
		helpers.assert_eq(lines(world.events, "error"),
			{ "error A field run step changed the configuration: restored_a, restored_b, restore_failed_c." })
		helpers.assert_eq(lines(world.events, "reload_driver"), {})
	end)

	helpers.it("fails when the configuration cannot be compared", function()
		local world, guard = guarded(nil, function(_, w) w.restore_raises = true end)
		helpers.assert_eq({ guard.verdict, guard.codes }, { "fail", { "restore_raised" } })
		helpers.assert_eq(lines(world.events, "error"),
			{ "error The configuration could not be compared with its snapshot: cannot restore." })
	end)

	helpers.it("asks for one reload after the run when the restore needs it", function()
		local world, guard = guarded({ reload = true })
		helpers.assert_eq({ guard.verdict, guard.codes }, { "pass", { "reload_requested" } })
		local tail = { table.unpack(world.events, #world.events - 2) }
		helpers.assert_eq(tail, { "success Field run r1 finished.",
			"warn The guard put back a file the running preferences were loaded from; reloading so they read it.",
			"reload_driver field_run_config_restored" })
	end)

	helpers.it("says to reload by hand when the reload is refused or raises", function()
		for _, case in ipairs({ { "reload_answer", false, "false" }, { "reload_raises", true, "no owner" } }) do
			local world = guarded({ reload = true }, function(_, w) w[case[1]] = case[2] end)
			helpers.assert_eq(lines(world.events, "error"), {
				"error The reload after the configuration guard was refused: " .. case[3]
					.. ". Reload the driver by hand." })
		end
	end)

	helpers.it("says when the done marker was not written", function()
		local world = guarded(nil, function(_, w) w.refuse_write = "done.json" end)
		helpers.assert_eq(lines(world.events, "error")[2],
			"error Field run r1 finished, but its done marker was not written.")
	end)
end)

helpers.describe("field run: work queued for after the run", function()
	helpers.it("runs it once after the done marker and logs a failure", function()
		local session, world, FieldRun = Fixture.started(function(_, w) w.runners.alpha = function() end end)
		helpers.assert_eq(session:after_run(function() end), false)
		helpers.assert_eq(FieldRun.after_run(function() end), false)
		local ran = {}
		world.request({ "alpha" })
		helpers.assert_eq(session:after_run(function() ran[#ran + 1] = world.json("results/r1/done.json") ~= nil end), true)
		session:after_run(function() error("boom", 0) end)
		world.finishers.alpha("pass", {})
		world.advance(0)
		helpers.assert_eq(ran, { true })
		helpers.assert_eq(lines(world.events, "error"), { "error Field run after-run work failed: boom." })
		local ok, message = pcall(session.after_run, session, "work")
		helpers.assert_eq(ok, false)
		helpers.assert_true(message:match("field run: after%-run work must be a function$") ~= nil, message)
	end)
end)

helpers.describe("field run: a guided step", function()
	local function guided(spec, world)
		spec.steps[1] = { id = "alpha", kind = "guided", mode = "attest", gesture = "Tap once", gesture_seconds = 30,
			deadline_seconds = 120 }
		world.restore = nil
	end

	helpers.it("writes its prompt in the run folder and stops once settled", function()
		local session, world = Fixture.started(guided)
		world.request({ "alpha" })
		local prompt = world.json("prompt.json")
		helpers.assert_eq({ prompt.request_id, prompt.step }, { "r1", "alpha" })
		world.put("answer.json", { step = "alpha", answer = "pass" })
		world.advance(2000)
		helpers.assert_eq(world.json("results/r1/01_alpha.json").verdict, "pass")
		helpers.assert_nil(world.files[Fixture.FOLDER .. "/prompt.json"])
		helpers.assert_nil(session.run)
	end)

	helpers.it("runs its check as a field check step would", function()
		local seen
		local _, world = Fixture.started(function(spec, w)
			guided(spec, w)
			spec.steps[1].mode, spec.steps[1].check = "observe", "lease"
			spec.steps[1]["until"] = { condition = "rises", steps = { "count" } }
			w.runners.alpha = function(_, step) seen = { id = step.id, kind = step.kind, check = step.check } end
		end)
		world.request({ "alpha" })
		helpers.assert_eq(seen, { id = "alpha", kind = "field_check", check = "lease" })
	end)
end)

helpers.describe("field run: the owner", function()
	helpers.it("retires a session that stops and keeps one that does not", function()
		local events = {}
		local FieldRun = Fixture.load(events)
		local world = Fixture.world(events)
		world.ports.read_declaration = function()
			return require("core.text.engine.json").encode(Fixture.declaration())
		end
		world.ports.pid = function() return 31 end
		helpers.assert_eq({ FieldRun.stop(), FieldRun.holds_reload() }, { true, false })
		local session = FieldRun.start_in_app({ ports = world.ports, folder = Fixture.FOLDER })
		helpers.assert_eq(session.pid, 31)
		helpers.assert_eq(lines(events, "start"), { "start Starting the in-app field run session…" })
		helpers.assert_eq(lines(events, "success"), { "success In-app field run session ready." })
		helpers.assert_true(FieldRun.start_in_app({}) == session)
		world.watch_stop = false
		helpers.assert_eq(FieldRun.stop(), false)
		helpers.assert_eq({ FieldRun.start_in_app({}) }, { nil, "the stopped field run session still has an owner" })
		world.watch_stop = nil
		helpers.assert_eq(FieldRun.stop(), true)
		helpers.assert_eq(lines(events, "info"), { "info Developer field run watcher retired." })
		helpers.assert_nil(FieldRun.current())
	end)

	helpers.it("holds a reload only while a run is going on", function()
		local events = {}
		local FieldRun = Fixture.load(events)
		local world = Fixture.world(events)
		world.ports.read_declaration = function()
			return require("core.text.engine.json").encode(Fixture.declaration())
		end
		world.runners.alpha = function() end
		FieldRun.start({ root = "/clone", pid = 1, ports = world.ports })
		helpers.assert_eq(FieldRun.holds_reload(), false)
		world.request({ "alpha" })
		helpers.assert_eq(FieldRun.holds_reload(), true)
		world.finishers.alpha("pass", {})
		world.advance(0)
		helpers.assert_eq(FieldRun.holds_reload(), false)
	end)

	helpers.it("finds no interrupted run without a folder", function()
		local events = {}
		local FieldRun = Fixture.load(events)
		local world = Fixture.world(events)
		world.ports.read_declaration = function()
			return require("core.text.engine.json").encode(Fixture.declaration())
		end
		world.ports.installed_folder = function() return nil end
		helpers.assert_nil(FieldRun.take_interrupted_in_app({ ports = world.ports }))
		world.ports.read_declaration = function() return nil end
		local ok, message = pcall(FieldRun.take_interrupted_in_app, { ports = world.ports })
		helpers.assert_eq(ok, false)
		helpers.assert_true(message:match("the declaration could not be read$") ~= nil, message)
	end)
end)
