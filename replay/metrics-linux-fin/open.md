# metrics-linux-fin: what the measures left open

Code measured: `d03c065f9b`. 29 files, {"killed":9991,"equivalent":329,"timeout":52,"survived":17,"invalid":2}.
A mutant of a shared file runs on Linux, then on macOS when it is still alive.

- STALE equivalent: packages/services/metrics/src/common/capture/physical_history_coordinator.lua: conjunction -> false
- STALE equivalent: packages/services/metrics/src/common/capture/physical_history_coordinator.lua: conjunction.stop() -> do end
- STALE equivalent: packages/services/metrics/src/common/capture/physical_history_coordinator.lua: assert(plain(capture_token) and plain(clock_token) and current(
- STALE equivalent: packages/services/metrics/src/common/capture/physical_history_coordinator.lua: assert(active and accepted == true and current(), "History sour
- `packages/services/metrics/src/common/journal/ledger_rewrite.lua` line 303, occurrence 1: `80` -> `81`: survived
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 79, occurrence 1: `M.utf16_length(word) == nil` -> `true`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 79, occurrence 1: `M.utf16_length(word) == nil` -> `false`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 79, occurrence 1: `==` -> `~=`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 81, occurrence 1: `or` -> `and`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 82, occurrence 1: `lower_key(mapping.trigger) == key` -> `true`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 82, occurrence 1: `lower_key(mapping.trigger) == key` -> `false`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 82, occurrence 1: `==` -> `~=`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 82, occurrence 1: `true` -> `false`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 84, occurrence 1: `false` -> `true`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/common/privacy/trigger_roi.lua` line 200, occurrence 1: `append(0xDC00 + cp % 0x400)` -> `do end`: survived (older code: 23c61e35ff or before)
- `packages/services/metrics/src/linux/engine/journal/ledger_proof.lua` line 67, occurrence 1: `"failed"` -> `nil`: survived
- `packages/services/metrics/src/linux/engine/journal/ledger_proof.lua` line 67, occurrence 1: `"failed"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/ledger_import.lua` line 251, occurrence 1: `+` -> `-`: survived
- `packages/services/metrics/src/linux/engine/ledger_import.lua` line 455, occurrence 1: `"idle"` -> `nil`: survived
- `packages/services/metrics/src/linux/engine/ledger_import.lua` line 455, occurrence 1: `"idle"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/ledger_import.lua` line 457, occurrence 1: `"the mark of the rows read back is a row number"` -> `""`: survived
