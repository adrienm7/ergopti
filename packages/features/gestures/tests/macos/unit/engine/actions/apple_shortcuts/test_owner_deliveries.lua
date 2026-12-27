--- tests/unit/gestures/engine/actions/apple_shortcuts/test_owner_deliveries.lua

--- ==============================================================================
--- MODULE: What the Apple Shortcut Owner Delivers (macOS)
--- DESCRIPTION:
--- The end of a query and of a run: which answer reaches the consumer, once, and
--- what an unreliable transport (two answers, a missing receipt, an answer after
--- its process) must never make the owner say.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.apple_shortcuts_owner_fixture")

local function nothing() end
local function yes() return true end

--- Counts how often the owner reads the identity of the tool from now on.
local function counting_probes(f)
	local probes, identity = { count = 0 }, f.ports.identity
	f.ports.identity = function() probes.count = probes.count + 1; return identity() end
	return probes
end

--- Starts a discovery and records what it delivers.
local function discovering()
	local f, outcome = Fixture.new(), { calls = 0 }
	outcome.accepted, outcome.refusal = f.owner.discover(function(value, reason)
		outcome.calls, outcome.value, outcome.reason = outcome.calls + 1, value, reason
	end)
	return f, outcome, f.tasks[1]
end

helpers.describe("the end of a query (macOS)", function()
	helpers.it("is refused for any fault of the process, whatever it printed", function()
		for label, fault in pairs({
			["exit code"] = function(task, raw) task.done(1, raw, "") end,
			["error output"] = function(task, raw) task.done(0, raw, "warning") end,
			["no output"] = function(task) task.done(0, nil, "") end,
			["no text"] = function(task) task.done(0, 5, "") end,
			["too much output"] = function(task, raw) task.done(0, raw .. string.rep(" ", 65537 - #raw), "") end,
		}) do
			local f, outcome, task = discovering()
			fault(task, f.packet(task))
			task.settle()
			helpers.assert_eq(outcome.calls, 1, label)
			helpers.assert_nil(outcome.value, label)
			helpers.assert_eq(outcome.reason, "query_refused", label)
		end
	end)

	helpers.it("accepts a reply of exactly the limit", function()
		local f, outcome, task = discovering()
		local raw = f.packet(task)
		task.done(0, raw .. string.rep(" ", 65536 - #raw), "")
		task.settle()
		helpers.assert_eq(#outcome.value.choices, 2)
	end)

	helpers.it("may come after the process is gone", function()
		local f, outcome, task = discovering()
		task.settle()
		helpers.assert_eq({ outcome.calls, f.owner.pending() }, { 0, true })
		task.done(0, f.packet(task), "")
		helpers.assert_eq({ outcome.calls, #outcome.value.choices, f.owner.pending() }, { 1, 2, false })
	end)

	helpers.it("waits for a plain settlement receipt", function()
		for _, receipt in ipairs({ "number", "failure" }) do
			local f, outcome, task = discovering()
			local settled = task.isSettled
			task.isSettled = function()
				if receipt == "failure" then error("no receipt") end
				return 1
			end
			f.reply(task)
			helpers.assert_eq({ outcome.calls, f.owner.pending() }, { 0, true }, receipt)
			task.isSettled = settled
			task.settle()
			helpers.assert_eq(outcome.calls, 1, receipt)
		end
	end)

	helpers.it("keeps the category of a refused reply for a revalidation too", function()
		local f, value, reason = Fixture.new(), nil, nil
		local key = f.discover().choices[1].key
		f.owner.resolve(key, {}, function(...) value, reason = ... end)
		f.reply(f.tasks[2], {})
		helpers.assert_nil(value)
		helpers.assert_eq(reason, "stale_discovery")
	end)
end)

helpers.describe("a transport that answers twice (macOS)", function()
	helpers.it("delivers no library, and frees the owner once settled", function()
		local f, outcome, task = discovering()
		task.done(0, f.packet(task), "")
		task.done(0, f.packet(task), "")
		helpers.assert_eq(task.cancels, 1, "the process is stopped")
		local probes = counting_probes(f)
		task.settle()
		helpers.assert_eq({ outcome.calls, f.owner.pending(), probes.count }, { 0, false, 0 })
	end)

	helpers.it("delivers no library when it does so during the last check of the tool", function()
		local f, outcome, task = discovering()
		local identity = f.ports.identity
		f.ports.identity = function()
			f.ports.identity = identity
			task.done(0, f.packet(task), "")
			return identity()
		end
		f.reply(task)
		helpers.assert_eq({ outcome.calls, f.owner.pending() }, { 0, false })
	end)

	helpers.it("completes no run", function()
		local f = Fixture.new()
		local outcome, task = f.invoke()
		task.done(true)
		task.done(true)
		helpers.assert_eq(task.cancels, 1)
		local probes = counting_probes(f)
		task.settle()
		helpers.assert_eq({ outcome.calls, f.owner.pending(), probes.count }, { 0, false, 0 })
	end)

	helpers.it("completes no run when it does so during the last check of the tool", function()
		local f = Fixture.new()
		local outcome, task = f.invoke()
		local identity = f.ports.identity
		f.ports.identity = function()
			f.ports.identity = identity
			task.done(true)
			return identity()
		end
		task.done(true)
		task.settle()
		helpers.assert_eq({ outcome.calls, f.owner.pending() }, { 0, false })
	end)
end)

helpers.describe("a handle without one of its functions (macOS)", function()
	helpers.it("is refused for a query and keeps its reservation", function()
		for _, missing in ipairs({ "start", "terminate", "isSettled", "onSettled" }) do
			local f = Fixture.new()
			f.on_query = function(task) task[missing] = nil end
			local accepted, reason = f.owner.discover(nothing)
			helpers.assert_eq({ accepted, reason }, { false, "transport_refused" }, missing)
			helpers.assert_eq({ f.owner.pending(), f.tasks[1].starts }, { true, 0 }, missing)
		end
	end)

	helpers.it("is refused for a run, its automation receipt included", function()
		for _, missing in ipairs({ "start", "terminate", "isSettled", "onSettled", "automationSettled" }) do
			local f = Fixture.new()
			f.on_invoke = function(task) task[missing] = nil end
			local outcome, task = f.invoke()
			helpers.assert_eq({ outcome.calls, outcome.success, outcome.reason }, { 1, false, "transport_refused" }, missing)
			helpers.assert_eq({ f.owner.pending(), task.starts }, { true, 0 }, missing)
		end
	end)

	helpers.it("that cannot be watched is stopped, and its valid reply is left unread", function()
		local f, calls = Fixture.new(), 0
		f.on_query = function(task)
			local watch = task.onSettled
			task.onSettled = function(callback)
				watch(callback)
				task.done(0, f.packet(task), "")
				return false
			end
		end
		helpers.assert_eq(f.owner.discover(function() calls = calls + 1 end), false)
		local probes = counting_probes(f)
		f.tasks[1].settle()
		helpers.assert_eq({ calls, f.owner.pending(), probes.count }, { 0, false, 0 })
	end)

	helpers.it("is not started when the choice is dropped while it is being watched", function()
		local f, calls = Fixture.new(), 0
		f.on_query = function(task) task.onSettled = function() f.owner.invalidate(); return true end end
		local accepted, reason = f.owner.discover(function() calls = calls + 1 end)
		helpers.assert_eq({ accepted, reason }, { false, "transport_refused" })
		helpers.assert_eq({ f.tasks[1].starts, calls }, { 0, 0 })
	end)
end)

helpers.describe("the end of a run (macOS)", function()
	helpers.it("succeeds only on a plain success of the tool", function()
		for _, case in ipairs({ { true, true, "completed" }, { false, false, "execution_refused" },
			{ 1, false, "execution_refused" } }) do
			local f = Fixture.new()
			local outcome, task = f.invoke()
			task.done(case[1])
			helpers.assert_eq(outcome.calls, 0)
			task.settle()
			helpers.assert_eq({ outcome.calls, outcome.success, outcome.reason }, { 1, case[2], case[3] })
		end
	end)

	helpers.it("may come after the process is gone", function()
		local f = Fixture.new()
		local outcome, task = f.invoke()
		task.settle()
		helpers.assert_eq({ outcome.calls, f.owner.pending() }, { 0, true })
		task.done(true)
		helpers.assert_eq({ outcome.calls, outcome.success, f.owner.pending() }, { 1, true, false })
	end)

	helpers.it("waits for the automation receipt, a plain yes", function()
		for _, receipt in ipairs({ "number", "failure", "no" }) do
			local f = Fixture.new()
			local outcome, task = f.invoke()
			local settled = task.automationSettled
			task.automationSettled = function()
				if receipt == "failure" then error("no receipt") end
				return receipt == "number" and 1 or false
			end
			task.done(true)
			task.settle()
			helpers.assert_eq({ outcome.calls, f.owner.pending() }, { 0, true }, receipt)
			task.automationSettled = settled
			task.settle()
			helpers.assert_eq({ outcome.calls, outcome.success }, { 1, true }, receipt)
		end
	end)

	helpers.it("is refused with the category of the revalidation when the shortcut is gone", function()
		local f, success, reason = Fixture.new(), nil, nil
		local key = f.discover().choices[1].key
		f.owner.invoke(key, "gesture", yes, function(...) success, reason = ... end)
		f.reply(f.tasks[2], {})
		helpers.assert_eq({ success, reason }, { false, "stale_discovery" })
		helpers.assert_eq(#f.invocations, 0)
	end)

	helpers.it("frees the owner by itself when a refused start settles later", function()
		local f = Fixture.new()
		f.on_invoke = function(task) task.start = function() return false end end
		local outcome, task = f.invoke()
		helpers.assert_eq({ outcome.calls, outcome.reason, f.owner.pending() }, { 1, "start_refused", true })
		task.done(false)
		task.settle()
		helpers.assert_eq({ outcome.calls, f.owner.pending() }, { 1, false })
	end)

	helpers.it("runs nothing when the program reader refuses the route", function()
		helpers.with_fresh_modules({ "shortcuts.adapters.apple_shortcuts", "settings.engine.program_parameter" }, function()
			package.loaded["settings.engine.program_parameter"] = { parse = function() return nil end }
			local f, success, reason = Fixture.new(require("shortcuts.adapters.apple_shortcuts")), nil, nil
			local key = f.discover().choices[1].key
			f.owner.invoke(key, "gesture", yes, function(...) success, reason = ... end)
			f.reply(f.tasks[2], { f.rows[1] })
			helpers.assert_eq({ success, reason }, { false, "invalid_program" })
			helpers.assert_eq({ #f.invocations, f.owner.pending() }, { 0, false })
		end)
	end)
end)
