--- tests/unit/layouts/engine/composer/sources/test_source_emulation_session.lua

--- ==============================================================================
--- MODULE: Shared Layout Source Emulation Session
--- DESCRIPTION:
--- Holds the session of the layout source emulation engine to the
--- contract this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.sources.source_emulation_session_contract").register(helpers)
