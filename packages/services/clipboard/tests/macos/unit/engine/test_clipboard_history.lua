--- tests/unit/clipboard/engine/test_clipboard_history.lua

--- ==============================================================================
--- MODULE: Clipboard History (macOS)
--- DESCRIPTION:
--- Runs the shared contract of the clipboard history under this driver's runtime:
--- the vectors the phones and the page replay, the service and the page session.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.clipboard_history_contract").register(helpers)
