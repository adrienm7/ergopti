# metrics-linux-fin: what the measures left open

Code measured: `d03c065f9b`. 37 files, {"killed":17483,"equivalent":403,"timeout":54,"survived":41,"invalid":3}.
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
- `packages/services/metrics/src/linux/engine/journal/device_ledger.lua` line 184, occurrence 1: `Logger.info(LOG, "The metrics store lost the rows of data.sql; reading them back.")` -> `do end`: survived
- `packages/services/metrics/src/linux/engine/journal/ledger_proof.lua` line 67, occurrence 1: `"failed"` -> `nil`: survived
- `packages/services/metrics/src/linux/engine/journal/ledger_proof.lua` line 67, occurrence 1: `"failed"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 58, occurrence 1: `1` -> `2`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 60, occurrence 1: `"\n"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 73, occurrence 1: `not stat or mark == nil or not offset` -> `false`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 73, occurrence 1 or 2: `or` -> `and`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 73, occurrence 1 or 2: `or` -> `and`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 73, occurrence 1: `"failed"` -> `nil`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 73, occurrence 1: `"failed"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 79, occurrence 1: `"failed"` -> `nil`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 79, occurrence 1: `"failed"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 82, occurrence 1: `offset, digest = 0, nil` -> `do end`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 82, occurrence 1: `0` -> `1`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 85, occurrence 1: `state == "replay"` -> `false`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 85, occurrence 1: `"replay"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 87, occurrence 1: `offset, state = 0, steps.proof.restart(device_id, path, stat)` -> `do end`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 87, occurrence 1: `0` -> `1`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 89, occurrence 1: `state ~= "proved"` -> `false`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 89, occurrence 1: `state` -> `nil`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 91, occurrence 1: `slice` -> `nil`: survived
- `packages/services/metrics/src/linux/engine/journal/own_ledger.lua` line 92, occurrence 1: `"failed"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/keystats.lua` line 963, occurrence 2: `not may_record()` -> `false`: survived
- `packages/services/metrics/src/linux/engine/ledger_import.lua` line 251, occurrence 1: `+` -> `-`: survived
- `packages/services/metrics/src/linux/engine/ledger_import.lua` line 455, occurrence 1: `"idle"` -> `nil`: survived
- `packages/services/metrics/src/linux/engine/ledger_import.lua` line 455, occurrence 1: `"idle"` -> `""`: survived
- `packages/services/metrics/src/linux/engine/ledger_import.lua` line 457, occurrence 1: `"the mark of the rows read back is a row number"` -> `""`: survived
- `apps/ergoptia/src/linux/metrics/ui/wpm/tray_readout.lua` line 245, occurrence 1: `_state.last_key = nil` -> `do end`: survived
- `apps/ergoptia/src/linux/metrics/ui/wpm/tray_readout.lua` line 246, occurrence 1: `_state.presentation = nil` -> `do end`: survived
- `apps/ergoptia/src/linux/metrics/ui/wpm/tray_readout.lua` line 247, occurrence 1: `_state.pending = nil` -> `do end`: survived
