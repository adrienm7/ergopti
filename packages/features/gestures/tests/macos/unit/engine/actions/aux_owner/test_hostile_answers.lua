--- tests/unit/gestures/engine/actions/aux_owner/test_hostile_answers.lua

--- ==============================================================================
--- MODULE: Answers No Contract Promises
--- DESCRIPTION:
--- A capability of the wrong type is never called, an error is never taken for
--- a timer, a probe that breaks changes no verdict already given, and an action
--- whose own report fails is still named in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

--- @param answer any
--- @return table An object that can be called, but is no function.
local function callable(answer)
	return setmetatable({}, { __call = function() return answer end })
end

local function admitted() return true end

--- Makes the next error line fail to be written; the ones after it are kept.
--- @param world table
local function fail_next_report(world)
	local logger = require("core.logger.engine.logger")
	local write = logger.error
	logger.error = function()
		logger.error = write
		error("the log is full")
	end
	world.errors = {}
end

helpers.describe("a capability that is no function", function()
	it("never proves that a process ended", function(world)
		world.owner.open("/tmp", "odd probe")
		local process = world.processes[1]
		process.isSettled = callable(true)
		helpers.assert_eq(world.owner.pause(), false)
		helpers.assert_eq(process.terminations, 1)
		helpers.assert_eq(world.owner.has_pending(), true)
	end)

	it("never proves that a program left nothing behind", function(world)
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, admitted), true)
		helpers.assert_eq(world.owner.open("/tmp"), true, "a program without debt lets others start")
		world.processes[1].hasCleanupDebt = callable(false)
		helpers.assert_eq(world.owner.open("/tmp"), false)
		helpers.assert_eq(#world.calls, 2)
	end)

	it("never makes private programs available", function(world)
		helpers.assert_eq(world.owner.program_available(), true)
		world.runner.private_program_available = callable(true)
		helpers.assert_eq(world.owner.program_available(), false)
	end)
end)

helpers.describe("an answer that breaks", function()
	it("is no timer, even when the error looks like one", function(world)
		local thrown = { timer = {}, observers = {}, cancels = 0, cancel_mode = false }
		world.scheduler.after = function() error(thrown) end
		helpers.assert_eq(world.owner.after(1, "refused", function() end), false)
		helpers.assert_eq(thrown.cancels, 0)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("does not hold a process already let go", function(world)
		world.owner.open("/tmp", "gone")
		local process, probes = world.processes[1], 0
		process.settled = true
		process.on_probe = function()
			probes = probes + 1
			if probes > 2 then error("the probe is gone too") end
		end
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("never lets a program still held count as stopped", function(world)
		world.owner.run_program("/bin/ls", {}, admitted)
		local process, probes = world.processes[1], 0
		process.settled = true
		process.on_probe = function()
			probes = probes + 1
			if probes ~= 2 then error("the probe failed") end
		end
		helpers.assert_eq(world.owner.stop_programs(), false)
		helpers.assert_eq(world.owner.has_pending(), true)
	end)
end)

helpers.describe("an action whose own report fails", function()
	it("is named when it is a private program", function(world)
		world.owner.run_program("/bin/ls", {}, admitted)
		fail_next_report(world)
		world.processes[1].finish(false, 5)
		helpers.assert_true(world.reported("user program callback failed", "the log is full"))
	end)

	it("is named when it is an Apple Shortcut", function(world)
		world.owner.revalidate_automation("/usr/bin/shortcuts", {}, admitted)
		fail_next_report(world)
		world.processes[1].finish(true)
		helpers.assert_true(world.reported("Apple Shortcut revalidation callback failed", "the log is full"))
	end)
end)
