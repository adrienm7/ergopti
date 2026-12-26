--- tests/unit/hotstrings/engine/expander/test_rest_a_output_tokens.lua

--- ==============================================================================
--- MODULE: When the key vocabulary is read (Linux)
--- DESCRIPTION:
--- A plain output reads nothing, a braced one reads the shared vocabulary once,
--- and a missing or malformed vocabulary raises instead of letting the tokens
--- be typed as text.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")

local MODULE = "hotstrings.engine.output_tokens"
local WRITER = "core.text.engine.toml_codec.writer"
local PATHS = "core.fs.engine.paths"

--- Runs `body` with a fresh reader over a vocabulary file the case describes.
--- @param world table { path, body, status }; absent fields keep the real ones.
--- @param body function body(Tokens, reads)
local function with_vocabulary(world, body)
	local real_writer, real_paths = require(WRITER), require(PATHS)
	local reads = {}
	local writer = setmetatable({ read_classified = function(path, ...)
		reads[#reads + 1] = tostring(path)
		if world.status then return world.body, world.status end
		return real_writer.read_classified(path, ...)
	end }, { __index = real_writer })
	local paths = setmetatable({ shared = function(relative)
		if world.path == false then return nil end
		return real_paths.shared(relative)
	end }, { __index = real_paths })
	Seams.with_modules({ [WRITER] = writer, [PATHS] = paths }, function()
		body(helpers.fresh_module(MODULE), reads)
	end)
end

--- The refusal of a braced output.
local function refusal(Tokens)
	local ok, problem = pcall(Tokens.parse, "{Enter}")
	helpers.assert_true(not ok, "the tokens must not be typed as text")
	return tostring(problem)
end

helpers.describe("the key vocabulary of an output (linux-output-tokens)", function()
	helpers.it("is not read for a plain output", function()
		with_vocabulary({}, function(Tokens, reads)
			helpers.assert_eq(Tokens.parse("bonjour").text, "bonjour")
			helpers.assert_eq(Tokens.parse("").tokens, {})
			helpers.assert_eq(#reads, 0)
		end)
	end)

	helpers.it("is read once for every braced output after it", function()
		with_vocabulary({}, function(Tokens, reads)
			helpers.assert_true(Tokens.parse("{Enter}").has_keys)
			helpers.assert_true(Tokens.parse("a{Tab}").has_keys)
			helpers.assert_eq(#reads, 1)
		end)
	end)

	helpers.it("raises on a file that could not be read, whatever it holds", function()
		with_vocabulary({ status = "error", body = '{"keys":{}}' }, function(Tokens, reads)
			local problem = refusal(Tokens)
			helpers.assert_contains(problem, "output_tokens: cannot read " .. reads[1])
		end)
	end)

	helpers.it("asks for no file on a build without a shared folder", function()
		with_vocabulary({ path = false }, function(Tokens, reads)
			helpers.assert_contains(refusal(Tokens), "output_tokens: cannot read nil")
			helpers.assert_eq(#reads, 0)
		end)
	end)

	helpers.it("raises on a body that is not a vocabulary", function()
		for _, text in ipairs({ "{torn", "3", '{"keys":1}', "{}" }) do
			with_vocabulary({ status = "ok", body = text }, function(Tokens, reads)
				local problem = refusal(Tokens)
				helpers.assert_contains(problem,
					"output_tokens: " .. reads[1] .. " is not a send-input vocabulary", text)
			end)
		end
	end)
end)

return helpers
