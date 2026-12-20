--- tests/unit/ai/engine/remote/test_api_remote_base_url.lua

--- ==============================================================================
--- MODULE: Remote Provider Base URL Authorities
--- DESCRIPTION:
--- Replays _shared/tests/corpus/llm/remote_base_url_vectors.json through the
--- public URL boundary, which the Windows twin replays too: bracketed IPv6
--- hosts stay separate from their ports, and schemes, paths, credentials and
--- malformed addresses keep their policies. These pure boundary tests do not
--- simulate native networking.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Remote = helpers.load_module("ai.engine.api.api_remote")

local CORPUS = helpers.driver_root() .. "/../_shared/tests/corpus/llm/remote_base_url_vectors.json"

--- Reads and decodes the shared corpus.
--- @return table corpus
local function read_corpus()
	local fh = assert(io.open(CORPUS, "rb"), "cannot open " .. CORPUS)
	local raw = fh:read("*a")
	fh:close()
	return assert(Json.decode(raw), "the base URL corpus is not valid JSON")
end

local corpus = read_corpus()

helpers.describe("Remote bracketed IPv6 base URL admission", function()
	assert(#corpus.accepted >= 13 and #corpus.refused >= 29, "every independent base URL vector executes")
	for _, row in ipairs(corpus.accepted) do
		helpers.it("IPv6 URL boundary accepts " .. row.raw, function()
			local url, reason = Remote.normalize_base_url(row.raw)
			helpers.assert_eq(url, row.url)
			helpers.assert_eq(reason, "ok")
		end)
	end
	for index, row in ipairs(corpus.refused) do
		helpers.it("IPv6 URL boundary refuses invalid input " .. index, function()
			local url, reason = Remote.normalize_base_url(row.raw)
			helpers.assert_nil(url)
			helpers.assert_eq(reason, row.reason)
		end)
	end
end)
