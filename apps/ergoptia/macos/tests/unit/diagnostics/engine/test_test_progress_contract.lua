--- tests/unit/diagnostics/engine/test_test_progress_contract.lua

--- ==============================================================================
--- MODULE: Test Progress Contract (macOS)
--- DESCRIPTION:
--- Replays the shared progress vectors: the « Test 3/8 — about 6 s left » line
--- of a timed Debug test counts down from the plan its announcement used, as
--- on Linux and Windows.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.test_progress_contract")(helpers, require("core.text.engine.json"), helpers.shared(""))
