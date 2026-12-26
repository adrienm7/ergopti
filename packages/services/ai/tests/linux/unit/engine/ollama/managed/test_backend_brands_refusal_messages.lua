--- tests/unit/ai/engine/ollama/managed/test_backend_brands_refusal_messages.lua

--- ==============================================================================
--- MODULE: Backend Brand Table Refusal Messages
--- DESCRIPTION:
--- A brand table that cannot be used fails with exactly its own message, naming
--- the file or the backend and no source position.
--- ==============================================================================

local helpers = require("tests.helpers")

local BRANDS = "ai.engine.api.backend_brands"
local PATHS, WRITER = "core.fs.engine.paths", "core.text.engine.toml_codec.writer"

local function with_fakes(fakes, module, body)
	local saved = {}
	local names = { module }
	for name in pairs(fakes) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	for name, fake in pairs(fakes) do package.loaded[name] = fake end
	local ok, err = pcall(function() body(helpers.load_module(module)) end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	assert(ok, err)
end

helpers.describe("Backend brand table refusals", function()
	local function failure(paths, text, ask)
		local message
		with_fakes({ [PATHS] = paths,
			[WRITER] = { read_classified = function(path) return assert(path) and text, "ok" end } },
			BRANDS, function(brands)
				local ok, err = pcall(ask or brands.emoji, "ollama")
				helpers.assert_eq(ok, false)
				message = err
			end)
		return message
	end
	local found = { shared = function() return "/shared/backends.json" end }

	helpers.it("names no path when the shared tree has none", function()
		helpers.assert_eq(failure({ shared = function() return nil end }, ""),
			"backends.json is missing or malformed: nil")
	end)

	helpers.it("says exactly which file is malformed", function()
		helpers.assert_eq(failure(found, "[]"), "backends.json is missing or malformed: /shared/backends.json")
	end)

	helpers.it("says exactly which backend has no brand", function()
		helpers.assert_eq(failure(found, '{"backends":{"ollama":{"emoji":"x"}}}'),
			"backends.json: backend ollama has no brand or emoji")
	end)

	helpers.it("says exactly which backend the table does not name", function()
		helpers.assert_eq(failure(found, '{"backends":{}}'), "backends.json names no backend ollama")
	end)
end)
