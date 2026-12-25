--- tests/unit/ai/engine/ollama/test_backend_brands_file_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Backend Brands File Outcomes
--- DESCRIPTION:
--- Reads the brand table over a scripted shared file: a missing or malformed
--- file fails with its reason, a read file is kept until reset, and an unknown
--- backend is named.
--- ==============================================================================

local helpers = require("tests.helpers")

local GOOD = '{"backends":{"ollama":{"brand":"Oll","emoji":"L","kind":"local"}}}'

--- Runs one case over a fresh module and a scripted reader.
--- @param body function Receives (brands, file).
local function scenario(body)
	local names = { "ai.engine.api.backend_brands", "core.fs.engine.paths", "core.text.engine.toml_codec.writer" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	local file = { text = GOOD, status = "ok", path = "/shared/backends.json", reads = 0 }
	package.loaded["core.fs.engine.paths"] = { shared = function() return file.path end }
	package.loaded["core.text.engine.toml_codec.writer"] = { read_classified = function()
		file.reads = file.reads + 1
		return file.text, file.status
	end }
	local ok, err = xpcall(function() body(require("ai.engine.api.backend_brands"), file) end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- Requires the lookup to fail with a reason.
local function fails(lookup, reason)
	local ok, err = pcall(lookup)
	helpers.assert_eq(ok, false)
	helpers.assert_contains(tostring(err), reason)
end

helpers.describe("Linux AI backend brand file", function()
	helpers.it("reads once, answers the kind, and reads again after a reset", function()
		scenario(function(brands, file)
			helpers.assert_eq(brands.kind("ollama"), "local")
			helpers.assert_eq(brands.label("ollama"), "Oll L")
			helpers.assert_eq(file.reads, 1)
			file.text = GOOD:gsub("Oll", "New")
			brands._reset()
			helpers.assert_eq(brands.brand("ollama"), "New")
			helpers.assert_eq(file.reads, 2)
		end)
	end)

	for label, change in pairs({
		["an unknown path"] = function(file) file.path, file.status = nil, "missing" end,
		["a failed read"] = function(file) file.status = "io_error" end,
		["a file that is not an object"] = function(file) file.text = "5" end,
		["an object without backends"] = function(file) file.text = "{}" end,
		["backends that are not a table"] = function(file) file.text = '{"backends":"all"}' end,
	}) do
		helpers.it("fails as missing or malformed on " .. label, function()
			scenario(function(brands, file)
				change(file)
				fails(function() return brands.emoji("ollama") end, "backends.json is missing or malformed")
			end)
		end)
	end

	for label, entry in pairs({ ["is not a table"] = '"Oll"', ["has no brand"] = '{"emoji":"L"}',
		["has no emoji"] = '{"brand":"Oll"}' }) do
		helpers.it("fails every lookup when one entry " .. label, function()
			scenario(function(brands, file)
				file.text = '{"backends":{"ollama":{"brand":"Oll","emoji":"L"},"bad":' .. entry .. '}}'
				fails(function() return brands.emoji("ollama") end, "backend bad has no brand or emoji")
			end)
		end)
	end

	helpers.it("names an unknown backend", function()
		scenario(function(brands)
			fails(function() return brands.brand("kanata") end, "backends.json names no backend kanata")
		end)
	end)
end)
