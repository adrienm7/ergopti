--- tests/unit/ai/engine/runtime/test_serversb_inference.lua

--- ==============================================================================
--- MODULE: Shared Inference Policy Read Tests
--- DESCRIPTION:
--- Serves scripted inference.json texts: one read per cache lifetime, malformed
--- files, the attempt budget and the refused request counts.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.local_servers.inference"
local Doubles = require("tests.support.ai.engine.module_doubles").new(MODULE)
local replace, restore = Doubles.replace, Doubles.restore

local function policy_text(multiplier)
	return '{"diversity_temperature":{"max_temperature":1},"retry":{"max_multiplier":' .. multiplier .. '}}'
end

--- Runs one scenario over a scripted policy file.
--- @param file table { text, status, path, reads }
--- @param scenario function Receives (Inference).
local function run(file, scenario)
	file.reads = 0
	replace("core.logger.engine.shim", { debug = function() end, info = function() end,
		warn = function() end, error = function() end })
	replace("core.fs.engine.paths", { shared = function() return file.path end })
	replace("core.text.engine.toml_codec.writer", { read_classified = function(path)
		file.reads = file.reads + 1
		file.asked = path
		return file.text, file.status
	end })
	package.loaded[MODULE] = nil
	local ok, err = xpcall(function() scenario(require(MODULE)) end, debug.traceback)
	restore()
	if not ok then error(err, 0) end
end

local function file(text, status)
	return { path = "/shared/inference.json", text = text, status = status or "ok" }
end

helpers.describe("Inference policy: the shared file", function()
	helpers.it("serversb-inference: one read serves until the cache is cleared", function()
		local served = file(policy_text(3))
		run(served, function(Inference)
			helpers.assert_eq(Inference.max_attempts(2), 6)
			served.text = policy_text(5)
			helpers.assert_eq(Inference.max_attempts(2), 6)
			helpers.assert_eq(served.reads, 1)
			helpers.assert_eq(served.asked, "/shared/inference.json")
			Inference._reset_for_test()
			helpers.assert_eq(Inference.max_attempts(2), 10)
			helpers.assert_eq(served.reads, 2)
		end)
	end)

	for _, case in ipairs({ { "a file without the diversity section", file('{"retry":{"max_multiplier":2}}') },
		{ "a text that is not an object", file("5") },
		{ "an unreadable file", file(policy_text(2), "error") } }) do
		helpers.it("serversb-inference: " .. case[1] .. " is refused by path", function()
			run(case[2], function(Inference)
				for _ = 1, 2 do
					local ok, reason = pcall(Inference.max_attempts, 1)
					helpers.assert_eq(ok, false)
					helpers.assert_contains(tostring(reason), "inference.json is missing or malformed: /shared/inference.json")
				end
			end)
		end)
	end

	helpers.it("serversb-inference: no resolved path reads nothing and is refused", function()
		local served = file(policy_text(2))
		served.path = nil
		run(served, function(Inference)
			local ok, reason = pcall(Inference.max_attempts, 1)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(reason), "inference.json is missing or malformed: nil")
			helpers.assert_eq(served.reads, 0)
		end)
	end)
end)

helpers.describe("Inference policy: attempt budget", function()
	helpers.it("serversb-inference: at least one attempt per requested prediction", function()
		for _, case in ipairs({ { 0, 4 }, { 2.9, 8 } }) do
			run(file(policy_text(case[1])), function(Inference)
				helpers.assert_eq(Inference.max_attempts(4), case[2])
			end)
		end
		run(file(policy_text(3)), function(Inference) helpers.assert_eq(Inference.max_attempts(1), 3) end)
	end)

	helpers.it("serversb-inference: refuses a count that is not a whole number from 1, naming the caller", function()
		run(file(policy_text(3)), function(Inference)
			for _, requested in ipairs({ "3", 0, -2, 1.5 }) do
				local ok, reason = pcall(function()
					local attempts = Inference.max_attempts(requested)
					return attempts
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(reason), "requested must be a whole number from 1")
				helpers.assert_contains(tostring(reason), "test_serversb_inference.lua")
			end
		end)
	end)
end)
