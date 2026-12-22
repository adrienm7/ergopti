--- tests/support/shortcuts/window_switch_worker_fixture.lua

--- ==============================================================================
--- MODULE: Window Switch Worker With Stand-in Programs
--- DESCRIPTION:
--- Runs the production window switch worker, unchanged, with the programs the
--- fixture stands in for: a wrapper that delays or refuses a real xdotool
--- request. The worker still owns the resolver's init.
--- ==============================================================================

require("tests.support.core.system_commands_shim")
dofile("shortcuts/adapters/window_switch_worker.lua")
