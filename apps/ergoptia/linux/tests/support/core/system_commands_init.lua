--- tests/support/core/system_commands_init.lua

--- ==============================================================================
--- MODULE: Trusted Resolver for Fixture Processes
--- DESCRIPTION:
--- A fixture script runs production modules in a process of its own, without
--- the test helpers and without the daemon's entry. It owns the trusted
--- command resolver there, as the daemon's entry and each worker do, so a
--- production command resolves in the host's root-owned system folders.
--- ==============================================================================

local SystemCommands = require("core.process.engine.system_commands")
SystemCommands.init(SystemCommands.production_deps())

return SystemCommands
