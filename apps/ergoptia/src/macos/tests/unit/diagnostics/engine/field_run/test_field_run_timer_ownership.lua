--- tests/unit/diagnostics/engine/field_run/test_field_run_timer_ownership.lua

--- ==============================================================================
--- MODULE: Field Run Timer Ownership (macOS)
--- DESCRIPTION:
--- A timer that fired is owed no cancel, a step goes on when its deadline
--- cannot be armed, a running file that is no document closes the run and the
--- run's lines are logged under its own tag.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local lines = Fixture.lines
local RESULT = "results/r1/01_again.json"

--- A started session whose reload step comes first, then one request.
local function requested(steps, prepare)
	local _, world = Fixture.started(function(declaration, w)
		table.insert(declaration.steps, 1, table.remove(declaration.steps))
		if prepare then prepare(w) end
	end)
	world.request(steps)
	return world
end

helpers.describe("field run: timers", function()
	helpers.it("cancels no deadline that already fired", function()
		local _, world = Fixture.started()
		world.runners.alpha = function() end
		world.request({ "alpha" })
		world.advance(46000)
		helpers.assert_eq(world.json("results/r1/01_alpha.json").verdict, "timeout")
		helpers.assert_eq(lines(world.events, "cancel 45"), {})
	end)

	helpers.it("cancels no reload guard that already fired", function()
		local world = requested({ "again", "alpha" })
		world.advance(31000)
		helpers.assert_eq(world.json(RESULT).codes, { "reload_not_started" })
		helpers.assert_eq(lines(world.events, "cancel 30"), {})
	end)

	for _, step in ipairs({ { "alpha", 45 }, { "again", 30 } }) do
		helpers.it("goes on when the timer of " .. step[1] .. " cannot be armed", function()
			local _, world = Fixture.started()
			local after = world.ports.after
			world.ports.after = function(seconds, callback)
				if seconds == step[2] then return nil, false end
				return after(seconds, callback)
			end
			world.request({ step[1] })
			world.advance(0)
			helpers.assert_eq(lines(world.events, "error"), {})
		end)
	end
end)

helpers.describe("field run: a running file that is no document", function()
	helpers.it("closes the run as interrupted", function()
		local events = {}
		local FieldRun = Fixture.load(events)
		local world = Fixture.world(events)
		world.put("resume.json", { schema = 1, request_id = "r1", index = 1, step = "again", steps = { "again" } })
		world.put("running.json", "5")
		FieldRun.new({ spec = FieldRun.validate(Fixture.declaration()), folder = Fixture.FOLDER, pid = 8,
			ports = world.ports }):start()
		helpers.assert_eq(lines(events, "warn")[1],
			"warn An unusable field run resume file was left; the run is closed as interrupted.")
		helpers.assert_eq(lines(events, "error"), {})
	end)
end)

helpers.describe("field run: its log", function()
	helpers.it("is tagged field_run", function()
		local tags = {}
		local engine = "diagnostics.engine.field_run.field_run"
		helpers.with_stub_scope({ "core.logger.engine.logger", engine }, function()
			local logger = helpers.make_logger_stub()
			for _, level in ipairs({ "start", "success", "info", "warn", "debug", "evidence", "trace", "done" }) do
				logger[level] = function(tag) tags[tag] = true end
			end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded[engine] = nil
			local FieldRun = require(engine)
			local world = Fixture.world({})
			FieldRun.new({ spec = FieldRun.validate(Fixture.declaration()), folder = Fixture.FOLDER, pid = 8,
				ports = world.ports }):start()
			world.request({ "alpha" })
		end)
		helpers.assert_eq(tags, { field_run = true })
	end)
end)

helpers.describe("field run: steps skipped after a reload", function()
	helpers.it("takes no time for a step it cannot protect", function()
		local world = Fixture.world({})
		local FieldRun = Fixture.load({})
		world.snapshot_raises = true
		world.put("resume.json", { schema = 1, request_id = "r1", index = 1, step = "again",
			steps = { "again", "alpha" }, deadline_seconds = 1000, requested_ms = 400, started_ms = 100 })
		world.put("running.json", { schema = 1, request_id = "r1" })
		FieldRun.new({ spec = FieldRun.validate(Fixture.declaration()), folder = Fixture.FOLDER, pid = 8,
			ports = world.ports }):start()
		world.advance(0)
		helpers.assert_eq(world.json("results/r1/02_alpha.json").elapsed_ms, 0)
	end)
end)
