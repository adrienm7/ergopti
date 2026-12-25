--- tests/unit/ai/engine/local_servers/test_model_download_report_mutation.lua

--- ==============================================================================
--- MODULE: Ollama Model Download Report Tests
--- DESCRIPTION:
--- Observes what a pull reports: log lines, percentages told to the observer,
--- progress of odd frames, and the errors raised to a wrong caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ollama_pull_mutation_world")

local TAG = "ai.engine.local_servers.model_download"

--- Runs a scenario with one module replaced, then puts the previous one back.
local function with_module(name, value, scenario)
	local previous = package.loaded[name]
	package.loaded[name] = value
	local ok, err = pcall(scenario)
	package.loaded[name] = previous
	if not ok then error(err, 0) end
end

helpers.describe("Ollama model download: diagnostics", function()
	helpers.it("logs the start of a pull and a repeated digest failure under its own tag", function()
		World.run(function(world)
			helpers.assert_true(world.start())
			local started, tag = World.count(world.lines, "info", "Ollama model pull started for 'qwen:2b'.")
			helpers.assert_eq(started, 1)
			helpers.assert_eq(tag, TAG)
			for index = 1, 2 do
				world.pulls[index].chunk('{"error":"digest mismatch"}\n')
				world.answer({ ok = true }, index)
			end
			helpers.assert_eq(World.count(world.lines, "error", "failed its digest check again"), 1)
		end)
	end)

	helpers.it("refuses a pull whose shared error classes cannot be located", function()
		World.run(function(world)
			with_module("core.fs.engine.paths", { shared = function() return nil end }, function()
				helpers.assert_eq(world.start(), false)
				helpers.assert_eq(#world.pulls, 0)
				helpers.assert_eq(World.count(world.lines, "error", "ollama_pull_errors_unreadable"), 1)
			end)
		end)
	end)

	helpers.it("raises unavailable error classes at the line that asked for a class", function()
		World.run(function(world)
			with_module("core.fs.engine.paths", { shared = function() return nil end }, function()
				local line
				local ok, err = pcall(function()
					line = debug.getinfo(1, "l").currentline; local class = world.Download.error_class("x")
					return class
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(err:find("report_mutation.lua:" .. line .. ":", 1, true) ~= nil, err)
			end)
		end)
	end)

	helpers.it("names a wrong progress observer at the caller's line", function()
		World.run(function(world)
			local line
			local ok, err = pcall(function()
				line = debug.getinfo(1, "l").currentline; world.Download.set_progress_listener(42)
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(err:find("report_mutation.lua:" .. line .. ":", 1, true) ~= nil, err)
			helpers.assert_true(err:find("requires a function or nil", 1, true) ~= nil, err)
		end)
	end)
end)

helpers.describe("Ollama model download: odd progress frames", function()
	helpers.it("shows no percentage when the layer sizes overflow", function()
		World.run(function(world)
			helpers.assert_true(world.start())
			world.pulls[1].chunk('{"digest":"sha256:a","completed":1,"total":1e308}\n')
			world.pulls[1].chunk('{"digest":"sha256:b","completed":1,"total":1e308}\n')
			local update = world.window.updates[2]
			helpers.assert_eq(update[2], nil, "an unmeasurable size is not a percentage")
			helpers.assert_eq(update[5], nil, "nor a byte count")
		end)
	end)

	helpers.it("counts a layer without digest apart from any named layer", function()
		World.run(function(world)
			helpers.assert_true(world.start())
			world.pulls[1].chunk('{"completed":50,"total":100}\n')
			world.pulls[1].chunk('{"digest":"mutated","completed":0,"total":100}\n')
			helpers.assert_eq(world.window.updates[2][5].total, 200)
		end)
	end)

	helpers.it("reports any unterminated trailing text of a cut answer as malformed", function()
		World.run(function(world)
			helpers.assert_true(world.start())
			world.pulls[1].chunk("mutated")
			world.answer({ ok = false })
			helpers.assert_eq(World.count(world.lines, "warn", "malformed"), 1)
		end)
	end)

	helpers.it("tells a new pull's percentage even when an old signature reads alike", function()
		World.run(function(world)
			local told = {}
			world.Download.set_progress_listener(function(_, percent) told[#told + 1] = percent end)
			helpers.assert_true(world.start())
			world.pulls[1].chunk('{"completed":10,"total":100}\n')
			-- Nine silent pulls, so the eleventh attempt's "0" follows "1" and "10".
			for _ = 1, 9 do
				helpers.assert_true(world.Download.cancel())
				helpers.assert_true(world.start())
			end
			helpers.assert_true(world.Download.cancel())
			helpers.assert_true(world.start())
			world.pulls[#world.pulls].chunk('{"completed":0,"total":100}\n')
			helpers.assert_eq(told, { 10, 0 })
		end)
	end)
end)
