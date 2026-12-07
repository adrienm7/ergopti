--- tests/unit/diagnostics/engine/test_test_progress_contract.lua

--- ==============================================================================
--- MODULE: Test Progress Contract (Linux)
--- DESCRIPTION:
--- Replays the shared progress vectors: the « Test 3/8 — about 6 s left » line
--- of a timed Debug test counts down from the plan its announcement used, as
--- on macOS and Windows. No Linux Debug test announces a duration: the
--- network and composed-layout checks run as long as their system calls do,
--- so the line has no plan to count down from on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.test_progress_contract")(helpers, require("core.text.engine.json"), helpers.driver_root() .. "/../_shared")
