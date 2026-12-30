--- tests/unit/diagnostics/engine/field_run/test_field_run_owner_reset.lua

--- ==============================================================================
--- MODULE: Field Run Owner And Declaration Names (macOS)
--- DESCRIPTION:
--- A retired or failed owner leaves room for the next one, its folder is the
--- one a later boot looks in, and each refused list is named.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local lines, FOLDER = Fixture.lines, Fixture.FOLDER

local function owner()
	local events = {}
	local FieldRun = Fixture.load(events)
	local world = Fixture.world(events)
	world.ports.read_declaration = function() return Json.encode(Fixture.declaration()) end
	world.ports.installed_folder = function() return FOLDER end
	world.ports.pid = function() return 4 end
	return FieldRun, world, events
end

local function developer(FieldRun, world)
	return FieldRun.start({ root = "/clone", pid = 1, ports = world.ports })
end

helpers.describe("field run owner: the next session", function()
	helpers.it("starts again after a stop, a reset or a start that failed", function()
		local FieldRun, world = owner()
		helpers.assert_eq(developer(FieldRun, world), true)
		FieldRun.stop()
		helpers.assert_eq(developer(FieldRun, world), true)
		FieldRun._reset()
		world.watch_start = false
		helpers.assert_eq(developer(FieldRun, world), false)
		helpers.assert_eq(lines(world.events, "watch stop")[2], "watch stop")
		world.watch_start = nil
		helpers.assert_eq(developer(FieldRun, world), true)
		FieldRun._reset()
		world.watch_start = false
		local stopped = #lines(world.events, "watch stop")
		local session, reason = FieldRun.start_in_app({ ports = world.ports })
		helpers.assert_nil(session)
		helpers.assert_true(reason:match("the field run folder watcher did not start$") ~= nil, reason)
		helpers.assert_eq(#lines(world.events, "watch stop"), stopped + 1, "the session that failed is stopped")
		world.watch_start = nil
		helpers.assert_true(FieldRun.start_in_app({ ports = world.ports }) ~= nil)
	end)

	helpers.it("queues work and answers that it did", function()
		local FieldRun, world = owner()
		world.runners.alpha = function() end
		developer(FieldRun, world)
		world.request({ "alpha" })
		helpers.assert_eq(FieldRun.after_run(function() end), true)
	end)

	helpers.it("says which installed folder is unresolved", function()
		local FieldRun, world = owner()
		world.ports.installed_folder = function() return nil end
		local _, reason = FieldRun.start_in_app({ ports = world.ports })
		helpers.assert_true(reason:match("the installed field run folder is unresolved$") ~= nil, reason)
	end)

	helpers.it("looks for an interrupted run in the running session's folder", function()
		local FieldRun, world = owner()
		developer(FieldRun, world)
		local listed
		world.ports.list = function(path) listed = path return {} end
		world.ports.installed_folder = function() return "/installed" end
		FieldRun.take_interrupted_in_app({ ports = world.ports })
		helpers.assert_eq(listed, "/clone/build/fr/results")
		FieldRun.take_interrupted_in_app({ ports = world.ports, folder = "/other" })
		helpers.assert_eq(listed, "/other/results")
	end)

	helpers.it("takes the installed ports when the caller names none", function()
		local FieldRun, world = owner()
		helpers.with_stub_scope({ "diagnostics.adapters.field_run_ports" }, function()
			package.loaded["diagnostics.adapters.field_run_ports"] = { new_installed = function() return world.ports end }
			helpers.assert_nil(FieldRun.take_interrupted_in_app())
		end)
	end)

	helpers.it("refuses a request while a reload or quit is under way", function()
		helpers.with_stub_scope({ "core.lifecycle.engine.shutdown.termination_coordinator" }, function()
			package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = {
				terminal_in_progress = function() return true end }
			local _, world = Fixture.started()
			world.request({ "alpha" })
			helpers.assert_eq(world.json("refused.json").reason, "busy")
		end)
	end)
end)

helpers.describe("field run declaration: list names and shapes", function()
	local function refusal(change)
		local declaration = Fixture.declaration()
		change(declaration)
		local ok, message = pcall(Fixture.load({}).validate, declaration)
		helpers.assert_eq(ok, false)
		return message
	end

	helpers.it("names the verdict or reason list it refuses", function()
		helpers.assert_true(refusal(function(s) s.verdicts = {} end):find("verdicts", 1, true) ~= nil)
		helpers.assert_true(refusal(function(s) s.reasons = {} end):find("reasons", 1, true) ~= nil)
	end)

	helpers.it("refuses each malformed deadline table and step id", function()
		for _, deadline in ipairs({ "x", { min = 1.5, default = 1000, max = 1000 }, { min = 10, default = 1000.5,
			max = 2000 }, { min = 10, default = 1000, max = "y" } }) do
			helpers.assert_true(refusal(function(s) s.deadline_seconds = deadline end):find(
				"deadline_seconds needs min <= default <= max", 1, true) ~= nil)
		end
		for _, id in ipairs({ 5, false }) do
			helpers.assert_true(refusal(function(s) s.steps[1].id = id end):find("invalid or duplicate id", 1, true) ~= nil)
		end
	end)
end)
