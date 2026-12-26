--- tests/unit/metrics/engine/storage/test_transfer_rules.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Rules (Linux)
--- DESCRIPTION:
--- Replays the shared refusals of the statistics transfer, of the daily copy and
--- of the vault commands around them, with this driver's own AES.
--- The macOS suite runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local aes = require("tests.support.metrics.native_aes")
local random = require("core.crypto.engine.random_source").bytes

require("tests.lua.metrics.transfer.transfer_ports_contract").register(helpers, { json = Json })
require("tests.lua.metrics.transfer.backup_ports_contract").register(helpers, { json = Json })
require("tests.lua.metrics.transfer.transfer_service_contract").register(helpers, { json = Json })
require("tests.lua.metrics.transfer.vault_refusals_contract").register(helpers)
require("tests.lua.metrics.transfer.vault_transfer_contract").register(helpers, { aes = aes, random = random })
