--- tests/unit/metrics/engine/storage/test_transfer_rules.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Rules (macOS)
--- DESCRIPTION:
--- Replays the shared refusals of the statistics transfer, of the daily copy and
--- of the vault commands around them, with this driver's own AES.
--- The Linux suite runs the same cases.
--- ==============================================================================

require("tests.lua.metrics.transfer.transfer_rules").register(require("tests.helpers"), require("core.crypto.aes_cbc"))
