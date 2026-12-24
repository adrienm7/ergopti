--- tests/unit/settings/migration/test_cleanup_session_closed.lua

--- ==============================================================================
--- MODULE: Cleanup Session Closed While It Cleans
--- DESCRIPTION:
--- Runs the shared contract of a session its own adoption closes.
--- ==============================================================================

require("tests.lua.settings.cleanup_session_closed_contract").register(require("tests.helpers"))
