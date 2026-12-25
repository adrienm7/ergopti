--- tests/unit/ai/engine/api/test_common_config_loading.lua

--- ==============================================================================
--- MODULE: llm.api_common Config Loading Tests
--- DESCRIPTION:
--- Loads ai.engine.api.common over real JSON files in a scratch location and
--- pins which value wins: the file's, or the hardcoded mirror when the file or
--- one of its keys cannot be read.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")

local INFERENCE = "ai/data/inference.json"
local DEFAULTS = "ai/data/defaults.json"

--- Loads a fresh common module whose two shared files hold the given contents.
--- @param files table rel -> file content; false = empty path, absent = nil path,
---     true = a path naming no file.
--- @param check function Receives the module and the captured warnings.
local function with_common(files, check)
	helpers.with_fresh_modules({
		"ai.engine.api.common", "core.fs.engine.paths", "core.logger.engine.logger",
	}, function()
		local paths, written = {}, {}
		for rel, content in pairs(files) do
			if content == false then
				paths[rel] = ""
			else
				local path = os.tmpname()
				written[#written + 1] = path
				if content == true then
					os.remove(path)
				else
					local fh = assert(io.open(path, "wb"))
					fh:write(content)
					fh:close()
				end
				paths[rel] = path
			end
		end
		local warnings = {}
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, message, ...) warnings[#warnings + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(rel) return paths[rel] end }
		local ok, err = pcall(function() check(require("ai.engine.api.common"), warnings) end)
		for _, path in ipairs(written) do os.remove(path) end
		if not ok then error(err, 0) end
	end)
end

local CUSTOM_INFERENCE = [[{
	"diversity_temperature": { "step_when_base_le_0_15": 0.5, "step_when_base_le_0_35": 0.25,
		"step_default": 0.05, "effective_base_floor": 0.3, "max_temperature": 0.9 },
	"dedup": { "enabled_by_default": false },
	"retry": { "max_multiplier": 7, "retry_temperature_step": 0.5, "retry_extra_tokens": 9 },
	"stop_sequences": { "batch": ["B"], "line": ["L"] },
	"candidates": { "backend_overlaps": { "mlx": true } }
}]]

local CUSTOM_DEFAULTS = [[{ "llm_temperature": "0.7", "llm_ollama_keep_alive": "5m",
	"llm_test_prediction_temperature": "0.4" }]]

local FALLBACK_BATCH = { "<|eot_id|>", "<|im_end|>", "[/INST]", "PREFIX:", "TAIL:" }
local FALLBACK_LINE = { "<|eot_id|>", "<|im_end|>", "[/INST]", "PREFIX:", "TAIL:", "\n\n", "===",
	"\n", "\r", "</", "Suite finale", "SUITE", "NEXT_WORDS:" }

local function near(actual, expected, label)
	helpers.assert_true(math.abs(actual - expected) < 1e-9,
		label .. ": expected " .. expected .. ", got " .. tostring(actual))
end

local function assert_mirrors(Common)
	local multiplier, step, extra = Common.get_retry_policy()
	helpers.assert_eq(multiplier, 2)
	helpers.assert_eq(step, 0.18)
	helpers.assert_eq(extra, 5)
	helpers.assert_eq(Common.DEFAULT_DEDUPLICATION_ENABLED, true)
	helpers.assert_eq(Common.get_stop_sequences("batch"), FALLBACK_BATCH)
	helpers.assert_eq(Common.get_stop_sequences("line"), FALLBACK_LINE)
	helpers.assert_nil(Common.candidates_policy())
	near(Common.get_diversity_temperature(0.1, 2), 0.44, "low base")
	near(Common.get_diversity_temperature(0.3, 2), 0.48, "medium base")
	near(Common.get_diversity_temperature(0.5, 2), 0.62, "high base")
	near(Common.get_diversity_temperature(0.5, 50), 1.30, "ceiling")
end





-- ======================================
-- ======================================
-- ======= 1/ Inference Constants =======
-- ======================================
-- ======================================

helpers.describe("api_common: inference.json wins over the mirror", function()
	helpers.it("serves every section from the file", function()
		with_common({ [INFERENCE] = CUSTOM_INFERENCE, [DEFAULTS] = CUSTOM_DEFAULTS }, function(Common, warnings)
			local multiplier, step, extra = Common.get_retry_policy()
			helpers.assert_eq(multiplier, 7)
			helpers.assert_eq(step, 0.5)
			helpers.assert_eq(extra, 9)
			helpers.assert_eq(Common.DEFAULT_DEDUPLICATION_ENABLED, false)
			helpers.assert_eq(Common.get_stop_sequences("batch"), { "B" })
			helpers.assert_eq(Common.get_stop_sequences("line"), { "L" })
			helpers.assert_eq(Common.candidates_policy(), { backend_overlaps = { mlx = true } })
			near(Common.get_diversity_temperature(0.1, 2), 0.8, "file floor and step")
			near(Common.get_diversity_temperature(0.5, 50), 0.9, "file ceiling")
			helpers.assert_eq(#warnings, 0)
		end)
	end)

	for label, content in pairs({
		["no path"] = {},
		["an empty path"] = { [INFERENCE] = false },
		["a missing file"] = { [INFERENCE] = true },
		["invalid JSON"] = { [INFERENCE] = "{ nope" },
		["a JSON scalar"] = { [INFERENCE] = "5" },
	}) do
		helpers.it("uses the mirror and warns for " .. label, function()
			with_common(content, function(Common, warnings)
				assert_mirrors(Common)
				helpers.assert_true(table.concat(warnings, "\n"):find("inference.json not found", 1, true) ~= nil)
			end)
		end)
	end

	helpers.it("falls back key by key on a partial file", function()
		with_common({ [INFERENCE] = [[{ "retry": { "max_multiplier": 4 }, "dedup": 3 }]] }, function(Common)
			local multiplier, step, extra = Common.get_retry_policy()
			helpers.assert_eq(multiplier, 4)
			helpers.assert_eq(step, 0.18)
			helpers.assert_eq(extra, 5)
			helpers.assert_eq(Common.DEFAULT_DEDUPLICATION_ENABLED, true)
		end)
	end)

	helpers.it("enables dedup only for a JSON true", function()
		with_common({ [INFERENCE] = [[{ "dedup": { "enabled_by_default": "true" } }]] }, function(Common)
			helpers.assert_eq(Common.DEFAULT_DEDUPLICATION_ENABLED, false)
		end)
	end)

	helpers.it("mirrors a missing stop list, naming the variant", function()
		with_common({ [INFERENCE] = [[{ "stop_sequences": { "batch": ["B"], "line": "x" } }]] },
			function(Common, warnings)
				helpers.assert_eq(Common.get_stop_sequences("line"), FALLBACK_LINE)
				helpers.assert_true(table.concat(warnings, "\n"):find("stop_sequences.line", 1, true) ~= nil)
			end)
	end)

	helpers.it("mirrors the stop lists when the section is not a table", function()
		with_common({ [INFERENCE] = [[{ "stop_sequences": 1 }]] }, function(Common)
			helpers.assert_eq(Common.get_stop_sequences("batch"), FALLBACK_BATCH)
		end)
	end)

	helpers.it("raises for a variant nobody defines", function()
		with_common({ [INFERENCE] = CUSTOM_INFERENCE }, function(Common)
			local ok, err = pcall(Common.get_stop_sequences, "paragraph")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("stop_sequences.paragraph and no fallback", 1, true) ~= nil)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Shared Defaults ==========
-- =====================================
-- =====================================

helpers.describe("api_common: defaults.json values", function()
	helpers.it("reads the temperature, keep-alive and test temperature", function()
		with_common({ [DEFAULTS] = CUSTOM_DEFAULTS }, function(Common)
			helpers.assert_eq(Common.DEFAULT_TEMPERATURE, 0.7)
			helpers.assert_eq(Common.OLLAMA_KEEP_ALIVE, "5m")
			helpers.assert_eq(Common.test_prediction_temperature(), 0.4)
			helpers.assert_eq(Common.get_diversity_temperature("warm", 1), 0.7,
				"a non-numeric base takes the configured default")
			helpers.assert_eq(Common.get_diversity_temperature(nil, nil), 0.7,
				"a missing index is the first variant")
		end)
	end)

	for label, content in pairs({
		["no path"] = {},
		["an empty path"] = { [DEFAULTS] = false },
		["a missing file"] = { [DEFAULTS] = true },
		["invalid JSON"] = { [DEFAULTS] = "{ nope" },
		["a JSON scalar"] = { [DEFAULTS] = "5" },
		["unusable values"] = { [DEFAULTS] = [[{ "llm_temperature": "warm", "llm_ollama_keep_alive": 30 }]] },
	}) do
		helpers.it("mirrors 0.1 and 30m for " .. label, function()
			with_common(content, function(Common, warnings)
				helpers.assert_eq(Common.DEFAULT_TEMPERATURE, 0.1)
				helpers.assert_eq(Common.OLLAMA_KEEP_ALIVE, "30m")
				local text = table.concat(warnings, "\n")
				helpers.assert_true(text:find("llm_temperature unreadable", 1, true) ~= nil)
				helpers.assert_true(text:find("llm_ollama_keep_alive unreadable", 1, true) ~= nil)
			end)
		end)
	end

	for label, content in pairs({
		["a missing file"] = true,
		["a JSON scalar"] = "5",
		["a missing key"] = [[{ "llm_temperature": 0.7 }]],
	}) do
		helpers.it("refuses to test a prediction with " .. label, function()
			with_common({ [DEFAULTS] = content }, function(Common)
				local ok, err = pcall(Common.test_prediction_temperature)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err, "defaults.json has no llm_test_prediction_temperature")
			end)
		end)
	end
end)
