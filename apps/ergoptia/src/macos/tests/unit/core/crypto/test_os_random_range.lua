--- tests/unit/core/crypto/test_os_random_range.lua

--- ==============================================================================
--- MODULE: Operating System Random Numbers Range Tests (macOS)
--- DESCRIPTION:
--- Replays the shared range contract of the kernel's random draw on the macOS
--- driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core_fs.os_random_range_contract").register(helpers, "macOS")
