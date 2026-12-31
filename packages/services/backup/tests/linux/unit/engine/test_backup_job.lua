--- tests/unit/backup/engine/test_backup_job.lua

--- ==============================================================================
--- MODULE: Backup Job Contract (Linux)
--- DESCRIPTION:
--- Runs the shared backup contract with this driver's own AES. The
--- other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local function corpus(name)
	local handle = assert(io.open(helpers.driver_root() .. "/../common/tests/corpus/backup/" .. name, "rb"))
	local value = assert(Json.decode(handle:read("*a")), name .. " must decode")
	handle:close()
	return value
end
local vectors = corpus("backup_vectors.json")

require("tests.lua.backup.backup_job_contract").register(helpers, {
	aes = require("tests.support.metrics.native_aes"), json = Json, vectors = vectors,
	random = require("core.crypto.engine.random_source").bytes,
	decode_base64 = require("core.network.engine.openssl_cipher").decode_base64,
})
require("tests.lua.backup.backup_file_contract").register(helpers, vectors)
require("tests.lua.backup.backup_commands_contract").register(helpers, corpus("code_question_vectors.json").cases)
