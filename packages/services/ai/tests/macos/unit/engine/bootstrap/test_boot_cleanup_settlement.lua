--- tests/unit/ai/engine/bootstrap/test_boot_cleanup_settlement.lua

--- ==============================================================================
--- MODULE: MLX Boot Cleanup Settlement
--- DESCRIPTION:
--- The first backend probe waits for the cleanup's terminal callback. Every way
--- the child can be refused must therefore publish exactly one failure, and the
--- log must say which edge refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

--- Runs one cleanup over an injected spawn.
--- @param spawn function ShellRunner.spawn replacement.
--- @param callback function|nil fn(results, records) while the module is loaded.
--- @return table outcome { started, results, records }.
local function run(spawn, callback)
	local outcome = { results = {} }
	Fixture.with_module("ai.engine.bootstrap.boot_cleanup", {
		["ai.engine.api.mlx"] = { DEFAULT_PORT = 3460 },
		["core.process.adapters.shell_runner"] = { spawn = spawn },
	}, function(cleanup, records)
		outcome.records = records
		outcome.started = cleanup.run_selective_cleanup(function(...)
			outcome.results[#outcome.results + 1] = table.pack(...)
		end)
		if callback then callback(outcome) end
	end)
	return outcome
end

local FAILED = { { n = 1, false } }

helpers.describe("MLX boot cleanup settlement", function()
	helpers.it("refuses a missing completion callback before spawning anything", function()
		local spawned = 0
		Fixture.with_module("ai.engine.bootstrap.boot_cleanup", {
			["ai.engine.api.mlx"] = {},
			["core.process.adapters.shell_runner"] = { spawn = function() spawned = spawned + 1 end },
		}, function(cleanup)
			local ok, failure = pcall(cleanup.run_selective_cleanup, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "on_done must be a function")
		end)
		helpers.assert_eq(spawned, 0)
	end)

	helpers.it("publishes one failure when the task cannot be constructed", function()
		local refusals = {
			["a throw"] = function() error("no task") end,
			["a thrown startable table"] = function() error({ start = function() return true end }) end,
			["no handle"] = function() return nil end,
			["a boolean"] = function() return true end,
			["a handle without start"] = function() return {} end,
		}
		for label, spawn in pairs(refusals) do
			local outcome = run(spawn)
			helpers.assert_eq(outcome.started, false, label)
			helpers.assert_eq(outcome.results, FAILED, label)
			local errors = Fixture.texts(outcome.records, "error")
			helpers.assert_eq(#errors, 1, label)
			helpers.assert_contains(errors[1], "Could not construct")
		end
	end)

	helpers.it("publishes one failure when the task cannot start", function()
		local refusals = {
			["a throw"] = function() error("no fork") end,
			["a thrown true"] = function() error(true, 0) end,
			["false"] = function() return false end,
			["nothing"] = function() end,
			["a truthy handle"] = function() return {} end,
		}
		for label, start in pairs(refusals) do
			local outcome = run(function() return { start = start } end)
			helpers.assert_eq(outcome.started, false, label)
			helpers.assert_eq(outcome.results, FAILED, label)
			local errors = Fixture.texts(outcome.records, "error")
			helpers.assert_eq(#errors, 1, label)
			helpers.assert_contains(errors[1], "Could not start")
		end
	end)
end)

helpers.describe("MLX boot cleanup result of the child", function()
	helpers.it("logs a completed cleanup on one line", function()
		local outcome = run(function(_, _, done)
			return { start = function() done(0, "first\nsecond", "ignored"); return true end }
		end)
		helpers.assert_eq(outcome.started, true)
		helpers.assert_eq(outcome.results, { { n = 1, true } })
		helpers.assert_eq(#Fixture.texts(outcome.records, "error"), 0)
		local infos = Fixture.texts(outcome.records, "info")
		helpers.assert_eq(#infos, 1)
		helpers.assert_contains(infos[1], "completed: first | second")
	end)

	helpers.it("logs the status and both streams of a failed cleanup as an error", function()
		local outcome = run(function(_, _, done)
			return { start = function() done(137, "out\nput", "err\nor"); return true end }
		end)
		helpers.assert_eq(outcome.results, FAILED)
		local errors = Fixture.texts(outcome.records, "error")
		helpers.assert_eq(#errors, 1)
		helpers.assert_contains(errors[1], "(exit=137): out | put | err | or")
		helpers.assert_eq(#Fixture.texts(outcome.records, "info"), 0)
	end)

	helpers.it("settles a child that reports neither stream", function()
		for _, code in ipairs({ 0, 1 }) do
			local outcome = run(function(_, _, done)
				return { start = function() done(code, nil, nil); return true end }
			end)
			helpers.assert_eq(outcome.results, { { n = 1, code == 0 } })
		end
	end)

	helpers.it("warns about a second terminal instead of publishing it", function()
		local finish
		local outcome = run(function(_, _, done)
			finish = done
			return { start = function() return false end }
		end, function() finish(0, "late", "") end)
		helpers.assert_eq(outcome.results, FAILED)
		helpers.assert_eq(#Fixture.texts(outcome.records, "warn"), 1)
	end)
end)
