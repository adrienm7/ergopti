--- tests/unit/gestures/engine/actions/aux_owner/test_private_programs.lua

--- ==============================================================================
--- MODULE: Private User Programs
--- DESCRIPTION:
--- A program the user bound to a gesture runs only while its binding is still
--- the one that was admitted, keeps the parent busy until it is really gone,
--- and reports a failure by its status alone: never by its path or arguments.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

local GENERIC = "Private user program cleanup or admission remains unacknowledged."

local function always() return true end

--- @param world table
--- @param admitted function|nil
--- @param parent string|nil
--- @return table process
local function started(world, admitted, parent)
	helpers.assert_eq(world.owner.run_program("/secret/program", { "s3cr3t" }, admitted or always, parent), true)
	return world.processes[#world.processes]
end

helpers.describe("a private program runs under its admission", function()
	it("receives its program, arguments and source", function(world)
		helpers.assert_eq(world.owner.run_program("/bin/ls", { "-l" }, always, "gestures", "binding"), true)
		helpers.assert_eq(world.calls, { { kind = "spawn_private", executable = "/bin/ls", args = { "-l" },
			admitted = always, source = "binding" } })
		helpers.assert_eq(world.timers[1].delay, Fixture.DEADLINE_SEC)
	end)

	it("starts nothing without an admission", function(world)
		for _, admitted in ipairs({ false, "yes", {} }) do
			helpers.assert_eq(world.owner.run_program("/bin/ls", {}, admitted), false)
		end
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, nil), false)
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, setmetatable({}, { __call = always })), false)
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, function() return false end), false)
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, function() return 1 end), false)
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, function() error("gone") end), false)
		helpers.assert_eq(world.calls, {})
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("is stopped when its admission is lost while it starts", function(world)
		local valid = true
		world.queue_process({ during = function() valid = false end })
		helpers.assert_eq(world.owner.run_program("/bin/ls", {}, function() return valid end), false)
		helpers.assert_eq(world.processes[1].terminations, 1)
		world.processes[1].finish(false, 1)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	for _, options in ipairs({ { started = false }, { start_raises = true }, { started = 1 } }) do
		it("is stopped when its start is refused: " .. tostring(options.started), function(world)
			world.queue_process(options)
			helpers.assert_eq(world.owner.run_program("/bin/ls", {}, always), false)
			helpers.assert_eq(world.processes[1].terminations, 1)
			helpers.assert_eq(world.owner.has_pending(), true)
		end)
	end

	it("never quotes the program in an error", function(world)
		local process = started(world)
		world.fire(world.timers[1])
		process.finish(false, 9)
		helpers.assert_true(world.reported(Fixture.LOG_TAG .. ": " .. GENERIC))
		helpers.assert_eq(world.reported("s3cr3t"), false)
		helpers.assert_eq(world.reported("/secret"), false)
		helpers.assert_eq(world.reported("%s"), false)
	end)
end)

helpers.describe("the result of a private program", function()
	local valid = { 1, -1, 2, 127, 255, 2147483647, -2147483648 }
	local invalid = { 0, 1.5, 0.5, "7", false, {}, 2147483648, -2147483649, math.huge, 0 / 0 }

	it("reports a failure by its native status", function(world)
		for _, status in ipairs(valid) do
			world.errors = {}
			started(world).finish(false, status)
			helpers.assert_eq(world.errors,
				{ Fixture.LOG_TAG .. ": Private user program failed (native status " .. string.format("%d", status) .. ")." })
		end
	end)

	it("says a status it cannot trust is unavailable", function(world)
		for _, status in ipairs(invalid) do
			world.errors = {}
			started(world).finish(false, status)
			helpers.assert_eq(world.errors,
				{ Fixture.LOG_TAG .. ": Private user program completion status is unavailable." }, tostring(status))
		end
		world.errors = {}
		started(world).finish(nil)
		helpers.assert_eq(#world.errors, 1)
	end)

	it("reports nothing for a success", function(world)
		started(world).finish(true, 3)
		helpers.assert_eq(world.errors, {})
		started(world).finish(1, 3)
		helpers.assert_eq(#world.errors, 1, "only true is a success")
	end)

	it("reports nothing once the binding changed, even while it is reported", function(world)
		for _, last in ipairs({ function() return false end, function() return 1 end, function() error("gone") end }) do
			local calls, limit = 0, math.huge
			local process = started(world, function()
				calls = calls + 1
				if calls > limit then return last() end
				return true
			end)
			-- The owner asks once before it hands the result over, the report once more.
			limit = calls + 1
			process.finish(false, 7)
			helpers.assert_eq(calls, limit + 1)
		end
		helpers.assert_eq(world.errors, {})
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)

helpers.describe("a private program holds its parent until it is gone", function()
	it("admits another action beside a program without cleanup debt", function(world)
		started(world)
		helpers.assert_eq(world.owner.after(1, "beside it", function() end), true)
		helpers.assert_eq(world.owner.resume(), true)
		helpers.assert_eq(world.processes[1].terminations, 0, "resuming an active parent stops nothing")
	end)

	local debts = {
		{ name = "a debt", probe = function() return true end },
		{ name = "no answer", probe = function() return nil end },
		{ name = "an answer that raises", probe = function() error("unreadable") end },
	}
	for _, debt in ipairs(debts) do
		it("starts nothing beside a program with " .. debt.name, function(world)
			local process = started(world)
			process.on_debt_probe = debt.probe
			helpers.assert_eq(world.owner.after(1, "beside it", function() end), false)
			helpers.assert_eq(world.owner.after(1, "elsewhere", function() end, "shortcut_bindings"), true)
			process.on_debt_probe = nil
			helpers.assert_eq(world.owner.after(1, "beside it", function() end), true)
		end)
	end

	it("starts nothing beside a program whose debt cannot be asked", function(world)
		started(world).hasCleanupDebt = nil
		helpers.assert_eq(world.owner.after(1, "beside it", function() end), false)
	end)

	it("does not ask an ordinary process for its debt", function(world)
		helpers.assert_eq(world.owner.open("/tmp", "ordinary"), true)
		world.processes[1].on_debt_probe = function() return true end
		helpers.assert_eq(world.owner.after(1, "beside it", function() end), true)
	end)

	it("admits nothing from inside the question itself", function(world)
		local process = started(world)
		local nested
		process.on_debt_probe = function()
			if nested == nil then
				nested = "asked"
				nested = world.owner.after(1, "nested", function() end)
			end
			return false
		end
		helpers.assert_eq(world.owner.after(1, "outer", function() end), true)
		helpers.assert_eq(nested, false)
	end)

	it("believes no answer from a program stopped or ended meanwhile", function(world)
		local process = started(world)
		process.on_debt_probe = function() world.owner.stop_programs(); return false end
		helpers.assert_eq(world.owner.after(1, "beside it", function() end), false)
		process.finish(true)
		process = started(world)
		process.on_debt_probe = function() process.finish(true); return false end
		helpers.assert_eq(world.owner.after(1, "beside it", function() end), false)
		helpers.assert_eq(world.owner.after(1, "beside it", function() end), true)
	end)

	it("is never given up, unlike an ordinary process", function(world)
		local process = started(world)
		world.fire(world.timers[1])
		world.fire(world.timers[2])
		world.fire(world.timers[3])
		helpers.assert_eq(process.terminations, 3)
		helpers.assert_eq(world.owner.has_pending(), true)
		helpers.assert_eq(world.owner.stop_programs(), false)
		process.finish(false, 9)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)

helpers.describe("stopping the private programs of a parent", function()
	it("stops each of them and nothing else", function(world)
		local first, second = started(world), started(world)
		local other = started(world, nil, "shortcut_bindings")
		world.owner.open("/tmp", "ordinary")
		local ordinary = world.processes[#world.processes]
		first.settles_on, second.settles_on = 1, 1
		helpers.assert_eq(world.owner.stop_programs(), true)
		helpers.assert_eq({ first.terminations, second.terminations, other.terminations, ordinary.terminations },
			{ 1, 1, 0, 0 })
		helpers.assert_eq(world.owner.has_pending(), true, "the ordinary process goes on")
		helpers.assert_eq(world.owner.has_pending("shortcut_bindings"), true)
		helpers.assert_eq(world.owner.is_paused(), false)
	end)

	it("answers true without any, false while one is alive", function(world)
		helpers.assert_eq(world.owner.stop_programs(), true)
		local first, second = started(world), started(world)
		first.settles_on = 1
		helpers.assert_eq(world.owner.stop_programs(), false)
		second.finish(true)
		helpers.assert_eq(world.owner.stop_programs(), true)
	end)
end)

helpers.describe("the private runner is offered only when it answers true", function()
	it("for each answer of the native runner", function(world)
		helpers.assert_eq(world.owner.program_available(), true)
		for _, answer in ipairs({ false, 1, "true" }) do
			world.runner.private_program_available = function() return answer end
			helpers.assert_eq(world.owner.program_available(), false)
		end
		world.runner.private_program_available = function() error("unreadable") end
		helpers.assert_eq(world.owner.program_available(), false)
		world.runner.private_program_available = nil
		helpers.assert_eq(world.owner.program_available(), false)
		world.runner.private_program_available = function() return true end
		world.runner.spawn_private = nil
		helpers.assert_eq(world.owner.program_available(), false)
	end)
end)

helpers.describe("revalidating an automation runs no automation", function()
	it("asks the native owner and refuses the run in the log", function(world)
		helpers.assert_eq(world.owner.revalidate_automation("/usr/bin/shortcuts", { "run", "id" }, always, "gestures"), true)
		helpers.assert_eq(world.calls, { { kind = "revalidate", executable = "/usr/bin/shortcuts",
			args = { "run", "id" }, admitted = always } })
		world.processes[1].finish(true)
		helpers.assert_eq(world.errors, { Fixture.LOG_TAG
			.. ": Apple Shortcut invocation refused: remote service retirement is unacknowledged." })
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("is held like a private program", function(world)
		world.owner.revalidate_automation("/usr/bin/shortcuts", {}, always, "gestures")
		helpers.assert_eq(world.owner.stop_programs(), false)
		helpers.assert_eq(world.processes[1].terminations, 1)
		helpers.assert_true(world.reported(GENERIC))
	end)

	it("answers false when the native owner refuses", function(world)
		for _, options in ipairs({ { answer = false }, { answer = 7 }, { raise = true } }) do
			world.queue_process(options)
			helpers.assert_eq(world.owner.revalidate_automation("/usr/bin/shortcuts", {}, always), false)
			helpers.assert_eq(world.owner.has_pending(), false)
		end
		for _, options in ipairs({ { started = false }, { started = 1 }, { start_raises = true } }) do
			world.queue_process(options)
			helpers.assert_eq(world.owner.revalidate_automation("/usr/bin/shortcuts", {}, always), false)
			world.processes[#world.processes].finish(false)
		end
		helpers.assert_eq(world.owner.revalidate_automation("/usr/bin/shortcuts", {}, function() return false end), false)
		helpers.assert_eq(world.errors[#world.errors]:find("invocation refused", 1, true), nil)
	end)
end)
