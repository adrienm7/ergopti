--- tests/unit/core/lifecycle/engine/shared_modules/test_module_roots.lua

--- ==============================================================================
--- MODULE: Module Roots
--- DESCRIPTION:
--- The cases both drivers share, run with this driver's Lua.
--- ==============================================================================

require("tests.lua.core_lifecycle.module_roots_contract").register(require("tests.helpers"), "macos")
