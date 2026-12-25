--- _shared/keyboard/engine/runtime_install_names.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Progress Names (shared)
--- DESCRIPTION:
--- The event kinds, step notes and failure reasons of the remap engine install
--- progress, held once (structure plan, Rule A). The reasons also name the
--- translated texts karabiner.install_progress.<reason>. With them, what the
--- capture's identity proof refused: that names which reinstall mends it. Only
--- macOS installs the remap engine today. An unknown name raises instead of reading as nil.
--- ==============================================================================

local M = {}

--- Raises on a name the table does not hold: a typo would otherwise compare
--- against nil and never match.
--- @param kind string What the table names, for the error.
--- @param values table Name to value.
--- @return table The same table, closed.
local function closed(kind, values)
	return setmetatable(values, {
		__index = function(_, name) error("unknown remap install " .. kind .. " " .. tostring(name), 2) end,
		__newindex = function(_, name) error("the remap install " .. kind .. " names are fixed: " .. tostring(name), 2) end,
	})
end

--- The kinds of event the progress observers receive.
M.EVENT = closed("event", {
	STEP = "step",
	-- One action inside a step (the administrator password, the file copy, …).
	NOTE = "note",
	DONE = "done",
	FAILED = "failed",
	CANCELLED = "cancelled",
	RELEASED = "released",
})

--- The parts of the install that report progress, each one session origin.
M.ORIGIN = closed("origin", {
	ARTIFACT_FETCH = "artifact_fetch",
	INSTALL = "install",
	DRIVER_UPDATE = "driver_update",
	-- The in-place admission that continues the install's session.
	ADMISSION = "admission",
	APPROVAL = "approval",
})

--- The actions a step may note inside itself, in the order the install takes
--- them; each also names its step-log line (install_step_log.lua).
M.NOTE = closed("note", {
	ADMIN_PASSWORD = "admin_password",
	OLD_RUNTIME_RETIRED = "old_runtime_retired",
	FILES_COPIED = "files_copied",
	SERVICES_STARTED = "services_started",
	-- The readmitted owner checking and starting the installed runtime in place
	-- (ai/ui/owned_runtime_install.lua), after the install's own steps.
	OWNER_ADMISSION = "owner_admission",
})

--- The reasons an approval watch ends without the approval.
M.APPROVAL_REASON = closed("approval reason", {
	TIMEOUT = "approval_timeout",
	STOPPED = "approval_watch_stopped",
})

--- What the capture's identity proof refused, as the runtime owner reports it.
M.IDENTITY_REFUSAL = closed("identity refusal", {
	-- The installed runtime (an older or damaged install): its reinstall
	-- retires and replaces it.
	RUNTIME = "capture_identity_refused",
	-- This copy of the app (its signature, its embedded module or its running
	-- process): only reinstalling the app mends it.
	APP = "capture_app_identity_refused",
})

--- The native module's name of the installed runtime's own proof; every other
--- proof it names belongs to the app bundle or its running process.
M.IDENTITY_PROOF = closed("identity proof", { RUNTIME = "runtime" })

return M
