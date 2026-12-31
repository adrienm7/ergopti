--- common/onboarding/engine/pending_window.lua

--- ==============================================================================
--- MODULE: Onboarding Pending Window (Shared)
--- DESCRIPTION:
--- A window the wizard was asked to open (the import of hotstrings, the gallery of the
--- widgets), kept across the restart that applies the setup: the driver stores the
--- answer when the others are saved, and the restarted driver takes it once and opens
--- the window.
---
--- FEATURES & RATIONALE:
--- 1. One-shot: take() deletes the request before it answers, so a window that
---    fails to open is never opened again at every start. A request that cannot
---    be deleted is refused for the same reason.
--- 2. The Storage port, not config.toml: it is a pending action, not a setting,
---    and must not follow a configuration shared between computers.
--- 3. Windows mirrors this module in onboarding/engine/pending_window.ahk.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")

local M = {}

--- A window the wizard can ask for.
--- @param about table { log, key of the Storage port, answer of the finish payload, name in the logs, window }
--- @return table request { STORAGE_KEY, wanted, record, take, open_pending }
function M.new(about)
	local request = { STORAGE_KEY = about.key }
	local name, window = about.name, about.window
	local said = {
		lost = "The " .. name .. " answer could not be stored; the " .. name .. " stays available from the menu.",
		stuck = "The pending " .. name .. " could not be cleared, so it is not opened.",
		opening = "Opening the " .. name .. " asked for in the setup wizard…",
		opened = "The " .. window .. " opened.",
		failed = "The " .. window .. " could not be opened: %s.",
	}

	--- The answer of a finish payload.
	--- @param answers table The page's answers.
	--- @return boolean|nil wanted Nil when the payload carries no usable answer.
	--- @return string|nil refusal Why the payload is refused.
	function request.wanted(answers)
		if type(answers) ~= "table" or type(answers[about.answer]) ~= "boolean" then
			return nil, ("the %s answer is not true or false"):format(about.name)
		end
		return answers[about.answer]
	end

	--- Stores the request, or drops the one an earlier wizard left when it is declined.
	--- @param storage table The driver's Storage adapter.
	--- @param wanted boolean The answer.
	--- @return boolean recorded
	function request.record(storage, wanted)
		assert(type(wanted) == "boolean", ("the %s answer is a boolean"):format(about.name))
		local recorded
		if wanted then
			recorded = storage.set(about.key, true) == true
		else
			recorded = not storage.has(about.key) or storage.delete(about.key) == true
		end
		if not recorded then
			Logger.error(about.log, said.lost)
		end
		return recorded
	end

	--- Takes the pending request, once.
	--- @param storage table The driver's Storage adapter.
	--- @return boolean pending
	function request.take(storage)
		if storage.get(about.key, false) ~= true then return false end
		if storage.delete(about.key) ~= true then
			Logger.error(about.log, said.stuck)
			return false
		end
		return true
	end

	--- Opens the window when the wizard asked for it before the restart.
	--- @param storage table The driver's Storage adapter.
	--- @param open function Opens the window; returns true when it did.
	--- @param fail function Tells the user the window did not open.
	--- @return boolean opened
	function request.open_pending(storage, open, fail)
		if not request.take(storage) then return false end
		Logger.start(about.log, said.opening)
		local called, opened = pcall(open)
		if called and opened == true then
			Logger.success(about.log, said.opened)
			return true
		end
		Logger.error(about.log, said.failed, tostring(opened))
		fail()
		return false
	end

	return request
end

return M
