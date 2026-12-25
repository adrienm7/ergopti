--- tests/unit/diagnostics/engine/field_run/test_field_run_carry_on.lua

--- ==============================================================================
--- MODULE: Field Run Carry On (macOS)
--- DESCRIPTION:
--- A step the engine settles itself lets the run reach its end, a stopped or
--- cancelled run leaves no timer and no hold, and a stall is seen at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local lines = Fixture.lines

--- A started session whose world `changes` is applied to, then one request.
local function run(steps, changes, extra)
	local session, world = Fixture.started(function(declaration, w)
		-- Steps run in declaration order: the reload comes first here
		table.insert(declaration.steps, 1, table.remove(declaration.steps))
		for key, value in pairs(changes or {}) do w[key] = value end
	end)
	world.request(steps, extra)
	world.advance(0)
	return session, world
end

--- A runner that never answers by itself.
local function pending() end

helpers.describe("field run: a step the engine settles reaches the end", function()
	helpers.it("finishes when the whole time is used and when the configuration is not put back", function()
		local session, world = Fixture.started()
		world.runners.alpha = function(finish)
			world.now = world.now + 10000
			finish("pass", { "ok" })
		end
		world.request({ "alpha", "pull", "again" }, { deadline_seconds = 10 })
		world.advance(60000)
		helpers.assert_eq(world.json("results/r1/02_pull.json").codes, { "global_deadline" })
		helpers.assert_true(world.json("results/r1/done.json") ~= nil, "the skipped steps reach the guard")
		helpers.assert_nil(session.run)
		for _, changes in ipairs({ { restore_raises = true }, { restore = { restored = {}, failed = { "b" } } } }) do
			local _, other = run({ "again", "alpha" }, changes)
			helpers.assert_eq(lines(other.events, "run "), { "run alpha" })
			helpers.assert_true(other.json("results/r1/done.json") ~= nil)
		end
	end)

	helpers.it("records an unwritten resume file as a failure and goes on", function()
		local _, world = run({ "again", "alpha" }, { refuse_write = "resume.json" })
		local result = world.json("results/r1/01_again.json")
		helpers.assert_eq({ result.verdict, result.elapsed_ms }, { "fail", 0 })
		helpers.assert_eq(lines(world.events, "run "), { "run alpha" })
	end)

	helpers.it("still runs a step one millisecond before the run's deadline", function()
		local _, world = Fixture.started()
		world.runners.alpha = function(finish)
			world.now = world.now + 9999
			finish("pass", { "ok" })
		end
		world.request({ "alpha", "pull" }, { deadline_seconds = 10 })
		world.advance(60000)
		helpers.assert_eq(lines(world.events, "run "), { "run alpha", "run pull" })
	end)

	helpers.it("calls a download stalled at the first check without progress", function()
		local _, world = Fixture.started()
		world.runners.pull = pending
		world.request({ "pull" })
		world.advance(60000)
		helpers.assert_eq(world.json("results/r1/01_pull.json").codes, { "stalled_60s" })
	end)
end)

helpers.describe("field run: what a stop leaves behind", function()
	helpers.it("cancels nothing when nothing is waiting", function()
		local session, world = Fixture.started()
		session:stop()
		helpers.assert_eq(lines(world.events, "cancel"), {})
	end)

	helpers.it("cancels the deadline of the running step", function()
		local session, world = Fixture.started()
		world.runners.alpha = pending
		world.request({ "alpha" })
		world.advance(0)
		session:stop()
		helpers.assert_eq(lines(world.events, "cancel"), { "cancel 45" })
	end)

	helpers.it("cancels the wait for a reload that has not torn down yet", function()
		local session, world = run({ "again" })
		session:stop()
		helpers.assert_eq(lines(world.events, "cancel"), { "cancel 30" })
	end)

	helpers.it("closes as interrupted a run that went on after a refused or absent reload", function()
		for _, changes in ipairs({ { reload_answer = false }, {} }) do
			local session, world = Fixture.started(function(declaration, w)
				table.insert(declaration.steps, 1, table.remove(declaration.steps))
				for key, value in pairs(changes) do w[key] = value end
			end)
			world.runners.alpha = pending
			world.request({ "again", "alpha" })
			world.advance(30000)
			helpers.assert_eq(lines(world.events, "run "), { "run alpha" })
			session:stop({ kind = "quit", reason = "menu" })
			helpers.assert_true(world.json("results/r1/done.json").interrupted)
		end
	end)

	helpers.it("accepts a new in-app run once the person cancelled the previous one", function()
		local session, world = Fixture.started()
		world.runners.alpha = pending
		local first = session:submit_in_app({})
		world.advance(0)
		helpers.assert_true(first ~= nil)
		helpers.assert_true(session:cancel_in_app())
		world.now = world.now + 5000
		helpers.assert_true(session:submit_in_app({}) ~= nil, "the cancelled run holds nothing")
	end)
end)

helpers.describe("field run: a resume that cannot be trusted", function()
	local function successor(files, changes)
		return Fixture.started(function(declaration, w)
			table.insert(declaration.steps, 1, table.remove(declaration.steps))
			w.files = files
			for key, value in pairs(changes or {}) do w[key] = value end
		end)
	end

	local function suspended()
		local session, world = run({ "again", "alpha" })
		session:stop()
		return world
	end

	helpers.it("skips the remaining steps when the successor cannot snapshot the configuration", function()
		local _, world = successor(suspended().files, { snapshot_raises = true })
		world.advance(0)
		helpers.assert_eq(world.json("results/r1/02_alpha.json").verdict, "skip")
		helpers.assert_eq(lines(world.events, "run "), {})
	end)

	helpers.it("closes as interrupted without the matching running file or a whole index", function()
		for _, spoil in ipairs({
			function(world) world.files[Fixture.FOLDER .. "/running.json"] = nil end,
			function(world)
				local running = world.json("running.json")
				running.request_id = "other"
				world.put("running.json", running)
			end,
			function(world)
				local resume = world.json("resume.json")
				resume.index = 1.5
				world.put("resume.json", resume)
			end,
			function(world)
				local resume = world.json("resume.json")
				resume.steps = "again"
				world.put("resume.json", resume)
			end,
		}) do
			local first = suspended()
			spoil(first)
			local session, world = successor(first.files)
			world.advance(0)
			helpers.assert_nil(session.run)
			local done = world.json("results/r1/done.json")
			helpers.assert_true(done == nil or done.interrupted, "the spoiled resume never carries the run on")
			helpers.assert_eq(lines(world.events, "run "), {})
		end
	end)
end)
