--- common/onboarding/engine/import_request.lua

--- ==============================================================================
--- MODULE: Onboarding Import Request (Shared)
--- DESCRIPTION:
--- The answer of the wizard's last step (« import from another application? »),
--- kept across the restart that applies the setup: the driver stores it when
--- the answers are saved, and the restarted driver takes it once and opens the
--- import dialog of the personal hotstrings editor.
---
--- FEATURES & RATIONALE:
--- 1. One-shot: take() deletes the request before it answers, so a dialog that
---    fails to open is never opened again at every start. A request that cannot
---    be deleted is refused for the same reason.
--- 2. The Storage port, not config.toml: it is a pending action, not a setting,
---    and must not follow a configuration shared between computers.
--- 3. Windows mirrors this module in onboarding/engine/import_request.ahk;
---    {tools}/test/test-onboarding-import-step.cjs pins the key on both sides.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")

local M = {}

local LOG = "onboarding.import_request"

--- The Storage key of the pending request.
M.STORAGE_KEY = require("core.text._generated.identifiers").hotstring_import.request_key

--- The import answer of a finish payload.
--- @param answers table The page's answers.
--- @return boolean|nil wanted Nil when the payload carries no usable answer.
--- @return string|nil refusal Why the payload is refused.
function M.wanted(answers)
	if type(answers) ~= "table" or type(answers.import_now) ~= "boolean" then
		return nil, "the import answer is not true or false"
	end
	return answers.import_now
end

--- Stores the request, or drops the one an earlier wizard left when the import
--- is declined.
--- @param storage table The driver's Storage adapter.
--- @param wanted boolean The import answer.
--- @return boolean recorded
function M.record(storage, wanted)
	assert(type(wanted) == "boolean", "the import answer is a boolean")
	local recorded
	if wanted then
		recorded = storage.set(M.STORAGE_KEY, true) == true
	else
		recorded = not storage.has(M.STORAGE_KEY) or storage.delete(M.STORAGE_KEY) == true
	end
	if not recorded then
		Logger.error(LOG, "The import answer could not be stored; the import stays available from the menu.")
	end
	return recorded
end

--- Takes the pending request, once.
--- @param storage table The driver's Storage adapter.
--- @return boolean pending
function M.take(storage)
	if storage.get(M.STORAGE_KEY, false) ~= true then return false end
	if storage.delete(M.STORAGE_KEY) ~= true then
		Logger.error(LOG, "The pending import could not be cleared, so it is not opened.")
		return false
	end
	return true
end

--- Opens the import dialog when the wizard asked for it before the restart.
--- @param storage table The driver's Storage adapter.
--- @param open function Opens the dialog; returns true when it did.
--- @param fail function Tells the user the dialog did not open.
--- @return boolean opened
function M.open_pending(storage, open, fail)
	if not M.take(storage) then return false end
	Logger.start(LOG, "Opening the import asked for in the setup wizard…")
	local called, opened = pcall(open)
	if called and opened == true then
		Logger.success(LOG, "Import dialog opened.")
		return true
	end
	Logger.error(LOG, "The import dialog could not be opened: %s.", tostring(opened))
	fail()
	return false
end

return M
