--- tests/unit/ai/engine/local_servers/test_ports_report_mutation.lua

--- ==============================================================================
--- MODULE: Port Scan Report And Ownership Tests
--- DESCRIPTION:
--- Proves what a scan reports when it gets no reading, which /proc folders it
--- reads, and how an owned scan retires and names its children.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local World = require("tests.support.ai.engine.runtime.port_scan_world")
local Tagged = require("tests.support.ai.local_server_tagged_log")

local SUBJECT = "ai.engine.local_servers.ports"
local TAG = "ai.engine.local_servers.ports_core"
local LOOKUP_MS = Timings.ms("llm", "local_server_process_lookup_timeout_ms")

--- Runs a scan up to the policy's readers over a tagged logger.
--- @param scenario function Receives (Ports, world, lines).
local function scanning(scenario)
	World.run(function(_, world)
		local Ports, lines = Tagged.reload(SUBJECT)
		Ports._home = function() return "/home/u" end
		scenario(Ports, world, lines)
	end)
end

--- Asserts the one warning of a scan without a reading.
local function assert_warning(lines, text)
	helpers.assert_eq(lines, { { level = "warn", tag = TAG, text = text } })
end

helpers.describe("Port scan report", function()
	helpers.it("ports-report: an unreadable /proc names its cause", function()
		scanning(function(Ports, world, lines)
			Ports._list_proc = function() return nil, "/proc is unreadable: EACCES" end
			Ports.scan({}, function() end)
			world.ports.list_processes(World.JAN_PATTERN, function() end)
			assert_warning(lines, "/proc is unreadable: EACCES: no reading this sweep.")
		end)
	end)

	helpers.it("ports-report: a walk past its deadline says which deadline", function()
		scanning(function(Ports, world, lines)
			Ports._list_proc = function() return { "1" } end
			Ports._read_cmdline = function() world.now = world.now + LOOKUP_MS + 1 end
			Ports.scan({}, function() end)
			world.ports.list_processes(World.JAN_PATTERN, function() end)
			assert_warning(lines, "/proc walk did not finish within " .. LOOKUP_MS
				.. " ms: no reading this sweep.")
		end)
	end)

	helpers.it("ports-report: a walk the loop refuses to resume is reported", function()
		scanning(function(Ports, world, lines)
			Ports._list_proc = function() return World.pid_names(World.SLICE + 1) end
			Ports._read_cmdline = function() return nil end
			Ports._defer = function() return false end
			Ports.scan({}, function() end)
			world.ports.list_processes(World.JAN_PATTERN, function() end)
			assert_warning(lines, "The /proc walk could not yield to the loop: no reading this sweep.")
		end)
	end)

	for _, method in ipairs({ "scan", "scan_owned" }) do
		helpers.it("ports-report: " .. method .. " without its arguments names itself", function()
			scanning(function(Ports)
				local ok, reason = pcall(Ports[method], nil, function() end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(reason),
					"local_server_ports." .. method .. ": entries and on_done are required")
			end)
		end)
	end
end)

helpers.describe("Port scan process folders", function()
	helpers.it("ports-report: only all-digit folder names are read as processes", function()
		scanning(function(Ports, world)
			local read = {}
			Ports._list_proc = function() return { "self", "0x10", "1e3", " 7", "12" } end
			Ports._read_cmdline = function(pid) read[#read + 1] = pid end
			Ports.scan({}, function() end)
			world.ports.list_processes(World.JAN_PATTERN, function() end)
			helpers.assert_eq(read, { 12 })
		end)
	end)
end)

helpers.describe("Owned port scan children", function()
	helpers.it("ports-report: a child of a canceled scan that refuses one cancel is asked again", function()
		scanning(function(Ports, world)
			local built = World.child()
			function built:cancel() self.cancels = self.cancels + 1; self.closed = self.cancels > 1 end
			local scope = World.begin("process", Ports, world, function() world.scope:cancel(); return built end)
			helpers.assert_eq(scope:is_settled(), true)
		end)
	end)

	helpers.it("ports-report: an unacquired child retries the cancel of earlier ones", function()
		scanning(function(Ports, world)
			local built = World.child()
			local answer = built
			World.begin("process", Ports, world, function() return answer end)
			answer = nil
			world.ports.list_all_listeners(function() end)
			helpers.assert_eq(built.cancels, 2)
		end)
	end)

	helpers.it("ports-report: a scan still running is not polled for settlement", function()
		scanning(function(Ports, world)
			local polls = 0
			local built = World.child()
			function built:is_settled() polls = polls + 1; return true end
			local scope = World.begin("process", Ports, world, function() return built end)
			helpers.assert_eq(scope:is_settled(), false)
			helpers.assert_eq(polls, 0)
		end)
	end)

	helpers.it("ports-report: a settlement question asked while one is running answers false", function()
		scanning(function(Ports, world)
			local nested, built = {}, World.child()
			local scope
			function built:is_settled()
				if scope and #nested == 0 then
					nested[1] = "asking"
					nested[1] = scope:is_settled()
				end
				return true
			end
			scope = World.begin("process", Ports, world, function() return built end)
			helpers.assert_eq(scope:cancel(), true)
			helpers.assert_eq(nested, { false })
		end)
	end)

	helpers.it("ports-report: a scan canceled while acquiring a child is not inspected until it returns", function()
		scanning(function(Ports, world)
			local polls, during = 0, {}
			local built = World.child()
			function built:is_settled() polls = polls + 1; return true end
			local acquiring = false
			World.begin("process", Ports, world, function()
				if not acquiring then return built end
				local before = polls
				during[1], during[2] = world.scope:cancel(), polls - before
				return World.child()
			end)
			acquiring = true
			world.ports.list_all_listeners(function() end)
			helpers.assert_eq(during, { false, 0 })
		end)
	end)
end)

helpers.describe("Owned port scan withdrawals", function()
	helpers.it("ports-report: one refusal as the /proc walk starts cancels the scan", function()
		scanning(function(Ports, world)
			local refused, reads = false, 0
			local scope = Ports.scan_owned({}, function() end, function()
				if refused then return true end
				refused = true
				return false
			end)
			Ports._list_proc = function() return { "1" } end
			Ports._read_cmdline = function() reads = reads + 1 end
			world.ports.list_processes(World.JAN_PATTERN, function() end)
			helpers.assert_eq(refused, true)
			helpers.assert_eq(reads, 0)
			helpers.assert_eq(scope:is_cancelled(), true, "a scan left waiting would never settle")
			helpers.assert_eq(scope:is_settled(), true)
		end)
	end)
end)
