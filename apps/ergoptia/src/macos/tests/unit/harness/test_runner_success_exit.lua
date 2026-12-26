--- tests/unit/harness/test_runner_success_exit.lua

--- ==============================================================================
--- MODULE: A Test Cannot End The Runner As Green (macOS)
--- DESCRIPTION:
--- Registers the shared contract: a test module that exits with a success status
--- once ended the suite there, and the modules left never ran.
--- ==============================================================================

require("tests.lua.core_lifecycle.runner_success_exit_contract")(require("tests.helpers"))
