--- tests/unit/metrics/engine/lifecycle/test_host_signature_records.lua

--- ==============================================================================
--- MODULE: Host Signature Records
--- DESCRIPTION:
--- What the hardware UUID probe writes in the log for each of its ends, what
--- a line of ioreg gives in the shapes awk would accept, and that nothing of
--- an abandoned probe reaches the next one.
--- ==============================================================================

local helpers = require("tests.helpers")

local PROBE = "metrics.engine.capture.host_signature"
local UUID, OTHER_UUID = "ABCDEFGH", "STALE-UUID"

local function line(uuid) return '  "IOPlatformUUID" = "' .. uuid .. '"' end

--- Loads a fresh probe over a scripted child process and a recording logger.
--- @param armed boolean Whether the bound of the probe can be armed.
--- @param body function Receives the module and its world { runs, records, expire, owner }.
local function with_probe(armed, body)
	helpers.with_fresh_modules({ PROBE, "core.logger.engine.logger", "core.process.adapters.shell_runner",
		"core.timing.engine.deferred_work" }, function()
		local world = { runs = {}, records = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "warn", "error", "info" }) do
			logger[level] = function(tag, message, ...)
				helpers.assert_eq(tag, "keystats.host_signature")
				world.records[#world.records + 1] = { level = level, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = {
			run = function(_, _, done) world.runs[#world.runs + 1] = done; return true, {} end }
		package.loaded["core.timing.engine.deferred_work"] = {
			after = function(_, expire, owner) world.expire, world.owner = expire, owner; return armed end }
		world.levels = function()
			local levels = {}
			for index, record in ipairs(world.records) do levels[index] = record.level end
			return levels
		end
		body(require(PROBE), world)
	end)
end

helpers.describe("host signature records", function()
	helpers.it("pairs its start with a success, and is idle before", function()
		with_probe(true, function(probe, world)
			helpers.assert_eq(probe.status(), "idle")
			probe.prefetch()
			world.runs[1](true, line(UUID))
			helpers.assert_eq(world.levels(), { "start", "success" })
			helpers.assert_eq(world.owner, "keystats.host_signature.timeout")
		end)
	end)

	helpers.it("says why no UUID was read, and does not probe again", function()
		local ends = {
			{ "ioreg failed", function(world) world.runs[1](false, line(UUID)) end },
			{ "no IOPlatformUUID in the output", function(world) world.runs[1](true, "nothing") end },
			{ "no answer within the bound", function(world) world.expire() end },
			{ "the bound could not be armed", nil },
		}
		for _, case in ipairs(ends) do
			with_probe(case[2] ~= nil, function(probe, world)
				probe.prefetch()
				if case[2] then case[2](world) end
				helpers.assert_eq(world.levels(), { "start", "warn" })
				helpers.assert_contains(world.records[2].text, "(" .. case[1] .. ")")
				local runs = #world.runs
				helpers.assert_eq({ probe.prefetch(), probe.status(), #world.runs, probe.value() }, { true, "failed", runs })
			end)
		end
	end)

	helpers.it("reports the waiter that raised, and only that one", function()
		with_probe(true, function(probe, world)
			probe.prefetch(function() end)
			probe.prefetch(function() error("broken waiter") end)
			world.runs[1](true, line(UUID))
			helpers.assert_eq(world.levels(), { "start", "success", "error" })
			helpers.assert_contains(world.records[3].text, "broken waiter")
		end)
	end)

	helpers.it("points at the caller that gives no function", function()
		with_probe(true, function(probe)
			local caller = assert(load("(...).prefetch(true)", "@careless_caller.lua"))
			local ok, failure = pcall(function() caller(probe) end)
			helpers.assert_eq({ ok, failure },
				{ false, "careless_caller.lua:1: host signature prefetch callback must be a function" })
		end)
	end)
end)

helpers.describe("host signature lines", function()
	helpers.it("reads the fourth quoted field wherever the name stands", function()
		with_probe(true, function(probe)
			helpers.assert_eq(probe.parse('IOPlatformUUID "a" "' .. UUID .. '"'), UUID)
			helpers.assert_eq(probe.parse('"IOPlatformUUID" = "' .. UUID), UUID, "a cut last quote")
		end)
	end)

	helpers.it("takes nothing from a line with too few fields", function()
		with_probe(true, function(probe)
			helpers.assert_nil(probe.parse("IOPlatformUUID\nIOPlatformUUID\n"))
			helpers.assert_eq(probe.parse("IOPlatformUUID\n" .. line(UUID)), UUID)
		end)
	end)
end)

helpers.describe("host signature abandoned probe", function()
	helpers.it("wakes no waiter of an abandoned probe", function()
		with_probe(true, function(probe, world)
			local woken = {}
			probe.prefetch(function() woken[#woken + 1] = "abandoned" end)
			probe.cancel()
			helpers.assert_eq(world.levels(), { "start", "info" })
			probe.prefetch(function() woken[#woken + 1] = "current" end)
			world.runs[2](true, line(UUID))
			helpers.assert_eq(woken, { "current" })
		end)
	end)

	helpers.it("takes no late answer from before a reset, which forgets the value", function()
		with_probe(true, function(probe, world)
			probe.prefetch()
			probe._reset_for_tests()
			probe.prefetch()
			world.runs[1](true, line(OTHER_UUID))
			helpers.assert_eq(probe.status(), "pending")
			world.runs[2](true, line(UUID))
			helpers.assert_eq(probe.value(), UUID)
			probe._reset_for_tests()
			helpers.assert_eq({ probe.status(), probe.value() }, { "idle" })
		end)
	end)
end)
