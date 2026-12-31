# metrics-linux-fin: what the measures left open

Code measured: `d03c065f9b`. 18 files, {"killed":5101,"equivalent":135,"timeout":5,"survived":10}.
A mutant of a shared file runs on Linux, then on macOS when it is still alive.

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
