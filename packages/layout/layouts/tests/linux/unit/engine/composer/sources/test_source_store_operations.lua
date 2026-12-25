--- tests/unit/layouts/engine/composer/sources/test_source_store_operations.lua

--- ==============================================================================
--- MODULE: Shared Layout Source Store Operations
--- DESCRIPTION:
--- Holds the operations of the layout editor's file store to the
--- contract this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.sources.source_store_operations_contract").register(helpers)
