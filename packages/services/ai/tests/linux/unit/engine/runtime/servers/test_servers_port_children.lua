--- tests/unit/ai/engine/runtime/servers/test_servers_port_children.lua

--- ==============================================================================
--- MODULE: Local Server Port Scan Child Ownership Tests
--- DESCRIPTION:
--- Proves what an owned scan does with each process and timer it starts: uncertain,
--- refused, closing, cancelled or answering late.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local World = require("tests.support.ai.engine.runtime.port_scan_world")
local run = World.run
local child = World.child
local begin = World.begin
local SLICE = World.SLICE
local SCAN_MS = Timings.ms("llm", "local_server_port_scan_timeout_ms")

helpers.describe("Owned local server scan children", function()
	helpers.it("each process has its own owner name, the scan deadline and a live authorization", function()
		run(function(Ports, world)
			local allowed = true
			local scope, starts = begin("process", Ports, world, function() return child() end, function() return allowed end)
			world.ports.list_listeners({ 1 }, function() end)
			local first, second = starts[1], starts[2]
			helpers.assert_eq(first[1], "ss")
			helpers.assert_eq(first[2], { "-Hltnp" })
			helpers.assert_eq(first[3].timeout_ms, SCAN_MS)
			helpers.assert_true(first[3].owner:match("^local%-server%-port:.") ~= nil)
			helpers.assert_true(first[3].owner ~= second[3].owner)
			helpers.assert_eq(first[3].authorized(), true)
			allowed = false
			helpers.assert_eq(first[3].authorized(), false)
			allowed = true
			scope:cancel()
			helpers.assert_eq(first[3].authorized(), false)
		end)
	end)

	helpers.it("a slice timer is due now and its callback resumes the walk", function()
		run(function(Ports, world)
			world.now = 4321
			local scope, starts, calls = begin("timer", Ports, world, function() return child({ closed = true }) end)
			helpers.assert_eq(starts[1][1], 4321)
			helpers.assert_eq(#calls, 0)
			starts[1][2]()
			helpers.assert_eq(calls, { { n = 1, "" } })
			helpers.assert_eq(#starts, 1)
			helpers.assert_eq(scope:is_settled(), false, "the policy has not concluded")
		end)
	end)
end)

helpers.describe("Owned local server scan children (2)", function()
	for _, kind in ipairs({ "process", "timer" }) do
		helpers.it("an uncertain " .. kind .. " child fails the scan and is never acknowledged", function()
			for index, build in ipairs({
				function() error("constructor") end, function() return nil end,
				function() return child({ cancel = "absent" }) end, function() return child({ is_settled = "absent" }) end,
			}) do
				run(function(Ports, world)
					local scope, _, calls = begin(kind, Ports, world, build)
					helpers.assert_eq(scope.failed, true, "case " .. index)
					helpers.assert_eq(scope:is_cancelled(), true)
					helpers.assert_eq(scope:is_settled(), false)
					helpers.assert_eq(scope:cancel(), false)
					helpers.assert_eq(#calls, 0, "no reading is invented")
					helpers.assert_eq(world.logged("error", "could not be acquired"), 1)
				end)
			end
		end)

		helpers.it("a " .. kind .. " child returned to a scan cancelled meanwhile is cancelled", function()
			run(function(Ports, world)
				local built, during = child(), nil
				local scope, _, calls = begin(kind, Ports, world, function() during = world.scope:cancel(); return built end)
				helpers.assert_eq(during, false, "the constructor has not returned its child")
				helpers.assert_eq(built.cancels > 0, true)
				helpers.assert_eq(scope:is_settled(), false)
				helpers.assert_eq(#calls, 0)
				built.closed = true
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end)

		helpers.it("dispatching a " .. kind .. " tells its caller whether an answer will come", function()
			run(function(Ports, world)
				local built
				local scope = begin(kind, Ports, world, function() return built or child() end)
				local function dispatch(next_child)
					built = next_child
					if kind == "timer" then return scope:defer(function() end, function() end) end
					return scope:run("ss", {}, { timeout_ms = 1 }, function() end)
				end
				helpers.assert_eq(dispatch(child()), true)
				helpers.assert_eq(dispatch(child({ started = false })), true, "its close will answer")
				helpers.assert_eq(dispatch(child({ started = false, closed = true })), false)
				helpers.assert_eq(dispatch(child({ started = false, on_settled = function() scope:cancel(); return true end })), false)
				helpers.assert_eq(dispatch(child()), false, "a cancelled scan dispatches nothing")
			end)
			run(function(Ports, world)
				local built = child()
				local scope = begin(kind, Ports, world, function() return built end)
				built = nil
				local answer
				if kind == "timer" then answer = scope:defer(function() end, function() end)
				else answer = scope:run("ss", {}, { timeout_ms = 1 }, function() end) end
				helpers.assert_eq(answer, false, "an uncertain child answers nothing")
			end)
			for _, observe in ipairs({ "absent", function() return false end }) do
				run(function(Ports, world)
					local built = child()
					local scope = begin(kind, Ports, world, function() return built end)
					built = child({ started = false, on_settled = observe })
					local answer
					if kind == "timer" then answer = scope:defer(function() end, function() end)
					else answer = scope:run("ss", {}, { timeout_ms = 1 }, function() end) end
					helpers.assert_eq(answer, false)
				end)
			end
		end)
	end
end)

helpers.describe("Owned local server scan children (3)", function()
	for _, kind in ipairs({ "process", "timer" }) do
		helpers.it("a refused and closed " .. kind .. " child is no reading, without cancelling the scan", function()
			run(function(Ports, world)
				local scope, _, calls = begin(kind, Ports, world, function() return child({ started = false, closed = true }) end)
				helpers.assert_eq(#calls, 1)
				helpers.assert_nil(calls[1][1])
				helpers.assert_eq(scope:is_cancelled(), false)
				helpers.assert_nil(scope.failed)
			end)
		end)

		helpers.it("a refused " .. kind .. " child still closing answers when its close is observed", function()
			run(function(Ports, world)
				local built = child({ started = false })
				local scope, _, calls = begin(kind, Ports, world, function() return built end)
				helpers.assert_eq(#calls, 0)
				helpers.assert_nil(scope.failed)
				built.closed = true
				built.observer()
				helpers.assert_eq(#calls, 1)
				helpers.assert_nil(calls[1][1])
				helpers.assert_eq(built.cancels, 0)
			end)
		end)

		helpers.it("a closing " .. kind .. " child that cannot be observed fails the scan", function()
			for index, observe in ipairs({ "absent", function() error("observer") end, function() return false end }) do
				run(function(Ports, world)
					local built = child({ started = false, on_settled = observe })
					local scope, _, calls = begin(kind, Ports, world, function() return built end)
					helpers.assert_eq(scope.failed, true, "case " .. index)
					helpers.assert_eq(scope:is_cancelled(), true)
					helpers.assert_eq(built.cancels, 1)
					helpers.assert_eq(#calls, 0)
					helpers.assert_eq(world.logged("error", index == 1 and "cannot observe" or "observer was refused"), 1)
					helpers.assert_eq(scope:is_settled(), false)
					built.closed = true
					helpers.assert_eq(scope:is_settled(), true, "its close is still a certain acknowledgement")
					helpers.assert_eq(scope:cancel(), true, "a later cancellation reports it")
					helpers.assert_eq(built.cancels, 2)
				end)
			end
		end)

		helpers.it("a withdrawn admission starts no " .. kind .. " and answers nothing", function()
			run(function(Ports, world)
				local asked, scope, starts, calls = 0, nil, nil, nil
				scope, starts, calls = begin(kind, Ports, world, function() return child() end, function()
					asked = asked + 1
					-- The walk itself is admitted once per slice and once per pid.
					return kind == "timer" and asked <= SLICE + 1
				end)
				helpers.assert_eq(#starts, 0)
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(scope:is_cancelled(), true)
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end)

		helpers.it("an admission withdrawn by the " .. kind .. " constructor cancels the new child", function()
			run(function(Ports, world)
				local allowed, built = true, child()
				local scope, _, calls = begin(kind, Ports, world, function() allowed = false; return built end,
					function() return allowed end)
				helpers.assert_eq(built.cancels, 1)
				helpers.assert_eq(scope:is_cancelled(), true)
				helpers.assert_eq(#calls, 0)
				built.closed = true
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end)
	end
end)

helpers.describe("Owned local server scan children (4)", function()
	for _, kind in ipairs({ "process", "timer" }) do
		helpers.it("a late " .. kind .. " callback of a cancelled scan is dropped", function()
			run(function(Ports, world)
				local scope, starts, calls = begin(kind, Ports, world, function() return child({ closed = true }) end)
				helpers.assert_eq(scope:cancel(), true)
				starts[1][kind == "process" and 4 or 2]({ exit_code = 0 })
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end)

		helpers.it("a " .. kind .. " callback after the consent is withdrawn cancels the scan", function()
			run(function(Ports, world)
				local allowed, built = true, child()
				local scope, starts, calls = begin(kind, Ports, world, function() return built end, function() return allowed end)
				allowed = false
				starts[1][kind == "process" and 4 or 2]({ exit_code = 0 })
				helpers.assert_eq(scope:is_cancelled(), true)
				helpers.assert_eq(built.cancels, 1)
				helpers.assert_eq(#calls, 0)
			end)
		end)
	end
end)

helpers.describe("Owned local server scan children (5)", function()
	helpers.it("the owner names of one scan never repeat, whatever the collector freed", function()
		run(function(Ports, world)
			local seen, count = {}, 0
			local shared = child()
			Ports._owned_process = function(_, _, options)
				helpers.assert_nil(seen[options.owner], "child " .. (count + 1))
				seen[options.owner], count = true, count + 1
				return shared
			end
			local scope = Ports.scan_owned({}, function() end)
			for _ = 1, 200 do
				world.ports.list_all_listeners(function() end)
				collectgarbage()
			end
			helpers.assert_eq(count, 200)
			helpers.assert_nil(scope.failed)
		end)
	end)

	helpers.it("a started process that carries an error waits for its close as a refused one", function()
		run(function(Ports, world)
			local built = child({ error = "exec refused" })
			local _, _, calls = begin("process", Ports, world, function() return built end)
			helpers.assert_eq(#calls, 0)
			helpers.assert_type(built.observer, "function")
			built.closed = true
			built.observer()
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(world.logged("warn", "ss failed (native process dispatch refused)"), 1)
		end)
	end)

	helpers.it("a child that cannot report its close keeps the scan unsettled", function()
		for _, observe in ipairs({ function() error("lost") end, function() return 1 end }) do
			run(function(Ports, world)
				local scope = begin("process", Ports, world, function() return child({ is_settled = observe }) end)
				helpers.assert_eq(scope:cancel(), false)
				helpers.assert_eq(scope:is_settled(), false)
			end)
		end
	end)

	helpers.it("a cancellation re-entered from a child cancels each child once", function()
		run(function(Ports, world)
			local nested, scope = {}, nil
			local first, second = child({ closed = true }), child({ closed = true })
			first.cancel = function(self) self.cancels = self.cancels + 1; nested[#nested + 1] = scope:cancel(); return true end
			local built = { first, second }
			scope = begin("process", Ports, world, function() return table.remove(built, 1) end)
			world.ports.list_listeners({ 1 }, function() end)
			helpers.assert_eq(scope:cancel(), true)
			helpers.assert_eq(nested, { false })
			helpers.assert_eq(first.cancels, 1)
			helpers.assert_eq(second.cancels, 1)
		end)
	end)
end)
