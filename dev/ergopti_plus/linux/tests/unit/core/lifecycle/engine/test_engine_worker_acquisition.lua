--- tests/unit/core/lifecycle/engine/test_engine_worker_acquisition.lua

--- ==============================================================================
--- MODULE: Native Worker Acquisition Contract
--- DESCRIPTION:
--- The policy a worker owner accepts and every acquisition or refusal path over
--- controlled process and timer ports, including reentrant ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Worker = require("core.lifecycle.engine.native_worker_owner")
local fixture = require("tests.unit.core.lifecycle.engine.worker_fixture")

helpers.describe("native worker policy (engine-native-worker)", function()
	local function refused(ports, message)
		local ok, err = pcall(Worker.new, function() end, ports)
		helpers.assert_eq(ok, false)
		helpers.assert_eq((tostring(err):gsub("^.-:%d+: ", "")), message)
	end
	local function policy(change)
		local ports = { parse = function() end, retry_ms = 10, timeout_ms = 100 }
		change(ports)
		return ports
	end

	helpers.it("requires a ports table", function()
		refused(nil, "native worker ports are required")
		refused("ports", "native worker ports are required")
	end)

	helpers.it("requires a parser and positive finite bounds", function()
		local changes = { function(p) p.parse = nil end, function(p) p.retry_ms = "10" end }
		for _, key in ipairs({ "retry_ms", "timeout_ms" }) do
			for _, value in ipairs({ 0, -1, math.huge, -math.huge, "10", {}, true }) do
				changes[#changes + 1] = function(p) p[key] = value end
			end
		end
		changes[#changes + 1] = function(p) p.timeout_ms = nil end
		changes[#changes + 1] = function(p) p.retry_ms = nil end
		for _, change in ipairs(changes) do refused(policy(change), "native worker policy is invalid") end
		helpers.assert_eq(type(Worker.new(nil, policy(function() end))), "table")
		helpers.assert_eq(type(Worker.new(nil, policy(function(p) p.timeout_ms = false end))), "table")
		helpers.assert_eq(type(Worker.new(nil, policy(function(p) p.timeout_ms, p.retry_ms = 0.5, 0.5 end))), "table")
	end)
end)

helpers.describe("native worker acquisition (engine-native-worker)", function()
	helpers.it("spawns the parsed command, arms the timer in whole milliseconds and reports it pending", function()
		local f = fixture({ ports = { retry_ms = 10.5 } })
		helpers.assert_eq(f.owner.has_pending(), false)
		helpers.assert_eq(f.run("binding"), true)
		helpers.assert_eq(f.captured, { "binding" })
		helpers.assert_eq(f.spawns, { { "exe", { "a" } } })
		helpers.assert_eq({ f.timer_starts[1][2], f.timer_starts[1][3] }, { 10, 10 })
		helpers.assert_eq(f.starts, 1)
		helpers.assert_eq(f.owner.has_pending(), true)
		helpers.assert_eq(f.terminated, {})
	end)

	helpers.it("refuses a second run while one is pending", function()
		local f = fixture()
		f.run()
		helpers.assert_eq(f.run("again"), false)
		helpers.assert_eq(#f.captured, 1)
		helpers.assert_eq(f.owner.has_pending(), true)
	end)

	helpers.it("refuses without a capture function and without parsing", function()
		local parsed = 0
		local owner = Worker.new("capture", { retry_ms = 1, timeout_ms = 1,
			parse = function() parsed = parsed + 1; return { executable = "x" } end })
		helpers.assert_eq(owner.run("b"), false)
		helpers.assert_eq(parsed, 0)
		helpers.assert_eq(owner.has_pending(), false)
	end)

	helpers.it("captures nothing while stopped, and runs again once resumed", function()
		local f = fixture()
		helpers.assert_eq(f.owner.stop(), true)
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(#f.captured, 0)
		helpers.assert_eq(f.owner.set_paused(false), true)
		helpers.assert_eq(f.run(), true)
	end)

	helpers.it("hands the parser nil when capture raises", function()
		local f = fixture({ capture = function() error("probe") end })
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(#f.parsed, 1)
		helpers.assert_nil(f.parsed[1].value)
		helpers.assert_eq(#f.spawns, 0)
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("refuses a raised parse, even one raising a table", function()
		local f = fixture({ parse = function() error({ executable = "exe", arguments = {} }) end })
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(#f.spawns, 0)
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("refuses a non-table command or a missing admission before spawning", function()
		for _, capture in ipairs({
			function() return "command", function() return true end end,
			function() return { executable = "exe", arguments = {} }, true end,
			function() return { executable = "exe", arguments = {} } end,
		}) do
			local f = fixture({ capture = capture })
			helpers.assert_eq(f.run(), false)
			helpers.assert_eq(#f.spawns, 0)
			helpers.assert_eq(f.owner.has_pending(), false)
		end
	end)
end)

helpers.describe("native worker refused acquisitions (engine-native-worker)", function()
	helpers.it("never spawns when stopped during capture", function()
		local f = fixture({ capture = function(f)
			helpers.assert_eq(f.owner.stop(), false, "the acquisition is still owned")
			return { executable = "exe", arguments = {} }, function() return true end
		end })
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(#f.spawns, 0)
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("refuses a spawn that raises or answers an incomplete handle", function()
		local cases = { function(_, handle) error(handle) end, function() return nil end, function() return "handle" end }
		for _, name in ipairs({ "start", "isSettled", "terminate", "onSettled" }) do
			cases[#cases + 1] = function(_, handle) handle[name] = nil; return handle end
		end
		for index, spawn in ipairs(cases) do
			local f = fixture({ spawn = spawn })
			local called, answer = pcall(f.run)
			helpers.assert_true(called, tostring(answer))
			helpers.assert_eq(answer, false, "case " .. index)
			helpers.assert_eq(f.new_timers, 0, "case " .. index)
			helpers.assert_eq(f.owner.has_pending(), false, "case " .. index)
		end
	end)

	helpers.it("force-terminates a handle acquired after a stop and waits for its settlement", function()
		local f = fixture({ spawn = function(f, handle) f.owner.stop(); return handle end })
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(f.terminated, { true })
		helpers.assert_eq(f.new_timers, 0)
		helpers.assert_eq(f.starts, 0)
		helpers.assert_eq(f.owner.has_pending(), true)
		f.settled = true
		f.notify()
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("releases at once a settled handle acquired after a stop", function()
		local f = fixture({ spawn = function(f, handle) f.owner.stop(); f.settled = true; return handle end })
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(f.owner.has_pending(), false)
	end)
end)

helpers.describe("native worker arming and start (engine-native-worker)", function()
	helpers.it("retires the handle when the timer cannot be created", function()
		local f = fixture({ new_timer = function() return nil end })
		f.settled = true
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(#f.timer_starts, 0)
		helpers.assert_eq(f.starts, 0)
		helpers.assert_eq(f.terminated, { false })
		helpers.assert_eq(f.stops, 0)
		helpers.assert_eq(#f.closes, 0)
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("never arms a timer acquired after a stop, but retires it", function()
		local f = fixture({ new_timer = function(f) f.owner.stop(); f.settled = true; return {} end })
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(#f.timer_starts, 0)
		helpers.assert_eq(f.starts, 0)
		helpers.assert_eq({ f.stops, #f.closes }, { 1, 1 })
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("takes only zero or true as an armed timer", function()
		for _, result in ipairs({ 1, false, "0", "nil" }) do
			local f = fixture({ timer_start = function() if result ~= "nil" then return result end end })
			f.settled = true
			helpers.assert_eq(f.run(), false, tostring(result))
			helpers.assert_eq(f.starts, 0, tostring(result))
			helpers.assert_eq(f.owner.has_pending(), false, tostring(result))
		end
		local f = fixture({ timer_start = function() return true end })
		helpers.assert_eq(f.run(), true)
	end)

	helpers.it("cancels unless start, subscription and admission are all acknowledged", function()
		local cases = {
			{ start = function() return false end }, { start = function() return 1 end },
			{ start = function() error(true) end }, { on_settled = function() return 1 end },
			{ on_settled = function() return false end }, { on_settled = function() error(true) end },
			{ admission = function() return false end }, { admission = function() return 1 end },
			{ admission = function() error(true) end },
			{ start = function(f) f.owner.stop(); return true end },
		}
		for index, case in ipairs(cases) do
			local f = fixture(case)
			helpers.assert_eq(f.run(), false, "case " .. index)
			helpers.assert_true(#f.terminated > 0, "case " .. index)
			helpers.assert_eq(f.owner.has_pending(), true, "case " .. index)
		end
	end)

	helpers.it("publishes nothing for a refused start, even when the handle settles synchronously", function()
		local f = fixture({
			start = function(f) f.completed(0); f.settled = true; return false end,
			on_settled = function(_, callback) callback(); return true end,
		})
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(f.done, {})
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("releases a handle that settled during start without any later notification", function()
		local f = fixture({ start = function(f) f.completed(3); f.settled = true; return true end })
		helpers.assert_eq(f.run("x"), true)
		helpers.assert_eq(f.done, { { 3, "x" } })
		helpers.assert_eq(f.owner.has_pending(), false)
	end)
end)
