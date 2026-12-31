--- tests/unit/metrics/engine/storage/test_transfer_rules.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Rules (macOS)
--- DESCRIPTION:
--- Replays the shared rules of the daily copy, of the vault commands and of the
--- service that joins them, with this driver's own AES.
--- The Linux suite runs the same cases.
--- ==============================================================================

require("tests.lua.metrics.transfer.transfer_rules").register(require("tests.helpers"), require("core.crypto.aes_cbc"))
