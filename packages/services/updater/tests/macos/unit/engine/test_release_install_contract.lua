--- macos/tests/unit/updater/engine/test_release_install_contract.lua

--- ==============================================================================
--- MODULE: Release Install and Configuration Backup Contracts (macOS)
--- DESCRIPTION:
--- Runs the shared one-click release install and configuration backup
--- contracts with the real shared updater defaults, decoded by the shared
--- decoder. The Linux suite runs the same contracts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

--- A decoded file of the shared tree.
local function shared(path)
	local handle = assert(io.open(helpers.shared(path), "rb"))
	local value = assert(Json.decode(handle:read("*a")), path .. " must decode")
	handle:close()
	return value
end

require("tests.lua.settings.backup_contract").register(helpers, { defaults = shared("updater/data/defaults.json"),
	code_questions = shared("tests/corpus/backup/code_question_vectors.json").cases })
require("tests.lua.updater.release_install_contract").register(helpers)

local policy = shared("core/network/data/managed_network.json")
require("tests.lua.updater.release_install_network_contract").register(helpers, policy)
