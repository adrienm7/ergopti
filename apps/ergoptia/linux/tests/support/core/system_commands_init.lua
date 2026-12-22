--- tests/support/core/system_commands_init.lua

--- ==============================================================================
--- MODULE: Trusted Resolver for Fixture Processes
--- DESCRIPTION:
--- A fixture script runs production modules in a process of its own, without
--- the test helpers and without the daemon's entry. It owns the trusted
--- command resolver there, as the daemon's entry and each worker do, so a
--- production command resolves in the host's root-owned system folders. A
--- fixture that stands in for a program names its folder in the environment
--- (system_commands_shim.lua).
--- ==============================================================================

if os.getenv("ERGOPTI_FIXTURE_COMMANDS") then require("tests.support.core.system_commands_shim") end
local SystemCommands = require("core.process.engine.system_commands")
SystemCommands.init(SystemCommands.production_deps())

return SystemCommands
