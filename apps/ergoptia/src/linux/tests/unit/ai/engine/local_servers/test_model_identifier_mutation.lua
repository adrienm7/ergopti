--- tests/unit/ai/engine/local_servers/test_model_identifier_mutation.lua

--- ==============================================================================
--- MODULE: Model Identifier Boundaries
--- DESCRIPTION:
--- Replays the shared identifier corpus and pins the length, segment and tag
--- limits of ai.engine.local_servers.model_identifier.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local Identifier = require("ai.engine.local_servers.model_identifier")

--- Reads the shared corpus.
--- @return table
local function corpus()
	local file = assert(io.open(Paths.shared("tests/corpus/llm/model_identifiers.json"), "rb"))
	local root = assert(Json.decode(file:read("*a")))
	file:close()
	return root
end





-- =====================================
-- =====================================
-- ======= 1/ Shared corpus ============
-- =====================================
-- =====================================

helpers.describe("model identifier corpus", function()
	local vectors = corpus()
	for _, backend in ipairs({ "ollama", "mlx" }) do
		helpers.it("judges every " .. backend .. " vector", function()
			helpers.assert_true(#vectors[backend].valid > 0 and #vectors[backend].invalid > 0)
			for _, value in ipairs(vectors[backend].valid) do
				helpers.assert_eq(Identifier.valid(backend, value), true, value)
			end
			for _, value in ipairs(vectors[backend].invalid) do
				helpers.assert_eq(Identifier.valid(backend, value), false, value)
			end
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 2/ Boundaries ===============
-- =====================================
-- =====================================

helpers.describe("model identifier boundaries", function()
	helpers.it("accepts exactly 200 bytes and refuses 201", function()
		helpers.assert_eq(Identifier.MAX_LENGTH, 200)
		helpers.assert_eq(Identifier.valid_ollama(("a"):rep(200)), true)
		helpers.assert_eq(Identifier.valid_ollama(("a"):rep(201)), false)
		helpers.assert_eq(Identifier.valid_mlx("o/" .. ("a"):rep(198)), true)
		helpers.assert_eq(Identifier.valid_mlx("o/" .. ("a"):rep(199)), false)
	end)

	helpers.it("limits Ollama to three segments and one tag", function()
		local accepted = { "a", "9", "a/B/C_d.e-f", "a:T", "a:7" }
		for _, name in ipairs(accepted) do helpers.assert_eq(Identifier.valid_ollama(name), true, name) end
		local refused = { "a/b/c/d", "a:b:c", "a/", "/a", "a//b", ".a", "-a", "_a", "aB", "A", "a b",
			"a:-t", "a:_t", "a:.t", "a:t!", "a:t/u", "a/-b", "a/b!" }
		for _, name in ipairs(refused) do helpers.assert_eq(Identifier.valid_ollama(name), false, name) end
		helpers.assert_eq(Identifier.valid_ollama(nil), false)
		helpers.assert_eq(Identifier.valid_ollama(42), false)
	end)

	helpers.it("requires exactly owner and name for MLX", function()
		helpers.assert_eq(Identifier.valid_mlx("A/9"), true)
		for _, repo in ipairs({ "a", "a/b/c", "a/_b", "_a/b", "a/b:c", "a/b " }) do
			helpers.assert_eq(Identifier.valid_mlx(repo), false, repo)
		end
		helpers.assert_eq(Identifier.valid_mlx(nil), false)
		helpers.assert_eq(Identifier.valid_mlx(42), false)
	end)

	helpers.it("dispatches by backend and refuses any other", function()
		helpers.assert_eq(Identifier.valid("ollama", "qwen3"), true)
		helpers.assert_eq(Identifier.valid("mlx", "qwen3"), false)
		helpers.assert_eq(Identifier.valid("mlx", "Qwen/Q"), true)
		helpers.assert_eq(Identifier.valid("ollama", "Qwen/Q"), false)
		helpers.assert_eq(Identifier.valid("vllm", "Qwen/Q"), false)
		helpers.assert_eq(Identifier.valid(nil, "qwen3"), false)
	end)
end)
