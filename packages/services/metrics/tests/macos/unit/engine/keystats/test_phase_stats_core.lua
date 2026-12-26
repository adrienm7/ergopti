--- tests/unit/metrics/engine/keystats/test_phase_stats_core.lua

--- ==============================================================================
--- MODULE: Phase Stats Core
--- DESCRIPTION:
--- Replays the shared cases of the phase figures, their attribution and their
--- summary.
--- ==============================================================================

require("tests.lua.metrics.typing.phase_stats_core_contract").register(require("tests.helpers"))
require("tests.lua.metrics.readers.perf_rules_contract").register(require("tests.helpers"))
