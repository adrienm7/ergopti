--- tests/unit/ai/engine/runtime/test_serversb_model_profile.lua

--- ==============================================================================
--- MODULE: Model-to-Profile Recommendation Edge Tests
--- DESCRIPTION:
--- Catalogue lookup, parameter thresholds, malformed entries and the classified
--- read of the two shared files behind the recommendation.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.local_servers.model_profile"
local Doubles = require("tests.support.ai.engine.module_doubles").new(MODULE)
local replace, restore = Doubles.replace, Doubles.restore
local POLICY = { advanced_min_parameters_b = 4, batch_min_parameters_b = 8 }

--- Runs one scenario over a fresh module and a recording logger.
--- @param scenario function Receives (Profile, logs).
--- @param doubles table|nil Extra module name -> double.
local function run(scenario, doubles)
	local logs = { warn = 0, error = 0 }
	replace("core.logger.engine.shim", {
		warn = function() logs.warn = logs.warn + 1 end,
		error = function() logs.error = logs.error + 1 end,
		info = function() end, debug = function() end,
	})
	for name, value in pairs(doubles or {}) do replace(name, value) end
	package.loaded[MODULE] = nil
	local ok, err = xpcall(function() scenario(require(MODULE), logs) end, debug.traceback)
	restore()
	if not ok then error(err, 0) end
end

--- One provider holding one family of models.
local function catalogue(...)
	return { { families = { { models = { ... } } } } }
end

--- @return string The recommendation under the fixture thresholds.
local function of(Profile, name, models, policy)
	return Profile.recommend_from(name, models or catalogue(), policy or POLICY)
end

helpers.describe("Model profile: thresholds", function()
	helpers.it("serversb-profile: each threshold belongs to the higher profile", function()
		run(function(Profile)
			helpers.assert_eq(of(Profile, "m:3.9b"), "basic")
			helpers.assert_eq(of(Profile, "m:4b"), "advanced")
			helpers.assert_eq(of(Profile, "m:7.9b"), "advanced")
			helpers.assert_eq(of(Profile, "m:8b"), "batch_advanced")
			helpers.assert_eq(of(Profile, "m:4b", nil,
				{ advanced_min_parameters_b = 4, batch_min_parameters_b = 4 }), "batch_advanced")
		end)
	end)

	helpers.it("serversb-profile: an unusable policy recommends basic whatever the size", function()
		run(function(Profile)
			for _, policy in ipairs({
				{ batch_min_parameters_b = 8 },
				{ advanced_min_parameters_b = 4 },
				{ advanced_min_parameters_b = 0, batch_min_parameters_b = 0 },
				{ advanced_min_parameters_b = -1, batch_min_parameters_b = 8 },
				{ advanced_min_parameters_b = 8, batch_min_parameters_b = 4 },
			}) do
				helpers.assert_eq(of(Profile, "m:70b", nil, policy), "basic")
			end
			helpers.assert_eq(Profile.recommend_from("m:70b", catalogue(), "none"), "basic")
		end)
	end)
end)

helpers.describe("Model profile: catalogue facts", function()
	helpers.it("serversb-profile: a completion model is served raw, a chat model is not", function()
		run(function(Profile)
			local models = catalogue({ name = "Alpha", type = "completion", parameters = { total = "70B" } },
				{ name = "Beta", type = "chat", parameters = { total = "70B" } })
			helpers.assert_eq(of(Profile, "alpha", models), "raw")
			helpers.assert_eq(of(Profile, "beta", models), "batch_advanced")
			helpers.assert_eq(of(Profile, "gamma:base", models), "raw")
			helpers.assert_eq(of(Profile, "gamma-base-q4", models), "raw")
		end)
	end)

	helpers.it("serversb-profile: active parameters win over total, total fills an absent active", function()
		run(function(Profile)
			local models = catalogue({ name = "moe", parameters = { active = 4, total = "30B" } },
				{ name = "dense", parameters = { total = "9 b" } },
				{ name = "unsized", parameters = { total = {} } })
			helpers.assert_eq(of(Profile, "moe", models), "advanced")
			helpers.assert_eq(of(Profile, "dense", models), "batch_advanced")
			helpers.assert_eq(of(Profile, "unsized", models), "basic")
		end)
	end)

	helpers.it("serversb-profile: matches spacing, case, :latest and the Ollama library tag", function()
		run(function(Profile, logs)
			local models = catalogue({ name = "Fine Model", parameters = { total = "8B" },
				urls = { ollama = "https://ollama.com/library/fine:4x?tab=1" } })
			helpers.assert_eq(of(Profile, "finemodel:latest", models), "batch_advanced")
			helpers.assert_eq(of(Profile, "FINE:4x", models), "batch_advanced")
			helpers.assert_eq(of(Profile, "other", models), "basic")
			helpers.assert_eq(of(Profile, 12, models), "basic")
			helpers.assert_eq(logs.warn, 0, "a well-formed catalogue is not reported")
		end)
	end)

	helpers.it("serversb-profile: malformed entries are skipped, reported, and never hide a valid one", function()
		local wanted = { name = "good", parameters = { total = "8B" } }
		for _, broken in ipairs({ { false, { families = { { models = { wanted } } } } },
			{ {}, { families = { { models = { wanted } } } } },
			{ { families = { false, { models = { wanted } } } } },
			{ { families = { {}, { models = { wanted } } } } },
			{ { families = { { models = { false, wanted } } } } } }) do
			run(function(Profile, logs)
				helpers.assert_eq(of(Profile, "good", broken), "batch_advanced")
				helpers.assert_eq(logs.warn, 1)
			end)
		end
	end)

	helpers.it("serversb-profile: a catalogue that is not a list is reported and matches nothing", function()
		run(function(Profile, logs)
			helpers.assert_eq(Profile.recommend_from("m:8b", "broken", POLICY), "batch_advanced")
			helpers.assert_eq(logs.warn, 1)
		end)
	end)
end)

--- A reader double serving `files[basename]`, with one scripted fault.
local function reader(files, fault)
	return { open_source = function(path)
		local body = files[path:match("[^/]+$")]
		if fault.open == "raise" then error("refused") end
		if fault.open == "nil" or body == nil then return nil end
		return {
			read = function() if fault.read then error("io") end return body end,
			close = function()
				if fault.close == "raise" then error("io") end
				if fault.close == "refused" then return false end
				return true
			end,
		}
	end }
end

local SHARED = {
	["models.json"] = '[{"families":[{"models":[{"name":"shared","parameters":{"total":"2B"}}]}]}]',
	["inference.json"] = '{"profile_recommendation":{"advanced_min_parameters_b":1,"batch_min_parameters_b":3}}',
}

helpers.describe("Model profile: shared files", function()
	helpers.it("serversb-profile: the first recommendation reads the catalogue and the policy", function()
		run(function(Profile, logs)
			helpers.assert_eq(Profile.recommend("shared"), "advanced")
			helpers.assert_eq(logs.error, 0)
		end, { ["core.fs.engine.regular_file_reader"] = reader(SHARED, {}) })
	end)

	for _, case in ipairs({ { "a refused open", { open = "nil" } }, { "a raising open", { open = "raise" } },
		{ "a failed read", { read = true } }, { "a raising close", { close = "raise" } },
		{ "an unacknowledged close", { close = "refused" } } }) do
		helpers.it("serversb-profile: " .. case[1] .. " recommends basic and is retried", function()
			local fault = case[2]
			run(function(Profile, logs)
				helpers.assert_eq(Profile.recommend("shared"), "basic")
				helpers.assert_eq(logs.error, 1)
				for key in pairs(fault) do fault[key] = nil end
				helpers.assert_eq(Profile.recommend("shared"), "advanced")
			end, { ["core.fs.engine.regular_file_reader"] = reader(SHARED, fault) })
		end)
	end

	for _, name in ipairs({ "models.json", "inference.json" }) do
		helpers.it("serversb-profile: a " .. name .. " that is not an object is not kept", function()
			local files = {}
			for key, value in pairs(SHARED) do files[key] = value end
			files[name] = "5"
			run(function(Profile, logs)
				helpers.assert_eq(Profile.recommend("shared"), "basic")
				helpers.assert_eq(logs.error, 1)
				files[name] = SHARED[name]
				helpers.assert_eq(Profile.recommend("shared"), "advanced")
			end, { ["core.fs.engine.regular_file_reader"] = reader(files, {}) })
		end)
	end
end)
