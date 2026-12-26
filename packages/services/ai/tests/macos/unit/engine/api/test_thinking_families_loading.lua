--- tests/unit/ai/engine/api/test_thinking_families_loading.lua

--- ==============================================================================
--- MODULE: Thinking Families Loader Tests
--- DESCRIPTION:
--- Pins the single read of thinking_off.json, the refusal of an unreadable table
--- and the Ollama think value built from it.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")
local NativePaths = require("core.fs.engine.paths")
local REAL_TABLE = NativePaths.shared_llm_path("thinking_off.json")

--- Loads a fresh loader reading `path`, capturing its log lines.
local function with_families(path, check)
	helpers.with_fresh_modules({
		"ai.engine.api.thinking_families", "core.fs.engine.paths", "core.logger.engine.logger",
	}, function()
		local log = { reads = 0, errors = {}, debugs = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message, ...) log.errors[#log.errors + 1] = string.format(message, ...) end
		logger.debug = function(_, message, ...) log.debugs[#log.debugs + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared_llm_path = function(name)
			helpers.assert_eq(name, "thinking_off.json")
			log.reads = log.reads + 1
			return path
		end }
		check(require("ai.engine.api.thinking_families"), log)
	end)
end





-- =====================================
-- =====================================
-- ======= 1/ Loading ==================
-- =====================================
-- =====================================

helpers.describe("thinking families loader", function()
	helpers.it("reads the shared table once", function()
		with_families(REAL_TABLE, function(Families, log)
			local first = Families.families()
			helpers.assert_true(#first > 0)
			helpers.assert_true(Families.families() == first)
			helpers.assert_eq(log.reads, 1)
			helpers.assert_eq(#log.errors, 0)
		end)
	end)

	helpers.it("closes the table file after reading it", function()
		with_families(REAL_TABLE, function(Families)
			local native, handle = io.open, nil
			io.open = function(...)
				handle = native(...)
				return handle
			end
			local ok, err = pcall(Families.families)
			io.open = native
			assert(ok, err)
			helpers.assert_eq(io.type(handle), "closed file")
		end)
	end)

	local broken = os.tmpname()
	local fh = assert(io.open(broken, "wb"))
	fh:write("{ nope")
	fh:close()

	for label, path in pairs({
		["no path"] = false,
		["a missing file"] = "/nonexistent/thinking_off.json",
		["invalid JSON"] = broken,
	}) do
		helpers.it("logs once and turns nothing off for " .. label, function()
			with_families(path or nil, function(Families, log)
				helpers.assert_eq(Families.families(), {})
				helpers.assert_eq(Families.families(), {})
				helpers.assert_eq(log.reads, 1)
				helpers.assert_eq(#log.errors, 1)
				helpers.assert_true(log.errors[1]:find("unreadable", 1, true) ~= nil)
				helpers.assert_eq(Families.ollama_think("gpt-oss:20b"), false)
			end)
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 2/ Ollama Think =============
-- =====================================
-- =====================================

helpers.describe("thinking families: Ollama think value", function()
	helpers.it("sends false silently, and names a level it logs", function()
		with_families(REAL_TABLE, function(Families, log)
			helpers.assert_eq(Families.ollama_think("qwen3:8b"), false)
			helpers.assert_eq(#log.debugs, 0)
			local level = Families.ollama_think("gpt-oss:20b")
			helpers.assert_eq(level, "low")
			helpers.assert_eq(log.debugs, { "Ollama think for model gpt-oss:20b: low." })
		end)
	end)

	helpers.it("accepts a model id that is not a string", function()
		with_families(REAL_TABLE, function(Families)
			helpers.assert_eq(Families.ollama_think(nil), false)
		end)
	end)
end)
