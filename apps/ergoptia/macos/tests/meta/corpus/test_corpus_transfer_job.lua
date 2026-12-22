--- tests/meta/corpus/test_corpus_transfer_job.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Job Contract (macOS)
--- DESCRIPTION:
--- Runs the shared statistics transfer contract with this driver's own AES. The
--- other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local aes = require("core.crypto.aes_cbc")

local function random(count)
	local handle = assert(io.open("/dev/urandom", "rb"))
	local bytes = handle:read(count)
	handle:close()
	return bytes
end

require("tests.lua.metrics.transfer_job_contract").register(helpers,
	{ aes = aes, json = require("core.text.engine.json"), random = random })
