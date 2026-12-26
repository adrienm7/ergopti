--- tests/unit/ai/engine/remote/api_remote/test_api_remote_base_url.lua

--- ==============================================================================
--- MODULE: Remote Provider Base URL Authorities (Linux)
--- DESCRIPTION:
--- Runs the shared base URL contract through this driver's own boundary, with
--- the vectors decoded by the decoder this driver uses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Normalize = helpers.load_module("ai.engine.api.api_remote").normalize_base_url

local handle = assert(io.open(helpers.driver_root()
	.. "/../_shared/tests/corpus/llm/remote_base_url_vectors.json", "rb"))
local corpus = assert(Json.decode(handle:read("*a")), "the base URL corpus must decode")
handle:close()

require("tests.lua.ai.remote_base_url_contract").register(helpers, { corpus = corpus, normalize = Normalize })
