--- common/onboarding/engine/import_request.lua

--- ==============================================================================
--- MODULE: Onboarding Import Request (Shared)
--- DESCRIPTION:
--- The answer of the wizard's import step (« import from another application? »): the
--- restarted driver opens the import dialog of the personal hotstrings editor
--- (pending_window.lua). Windows does the same in onboarding/engine/import_request.ahk;
--- {tools}/test/test-onboarding-import-step.cjs pins the key on both sides.
--- ==============================================================================

local M = {}

--- The Storage key of the pending request.
M.STORAGE_KEY = require("core.text.engine.identifiers").hotstring_import.request_key

return require("onboarding.engine.pending_window").new({ log = "onboarding.import_request", key = M.STORAGE_KEY,
	answer = "import_now", name = "import", window = "import dialog" })
