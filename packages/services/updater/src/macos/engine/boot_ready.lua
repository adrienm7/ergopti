--- updater/engine/boot_ready.lua

--- ==============================================================================
--- MODULE: Updater Boot Ready
--- DESCRIPTION:
--- Tells the release swap that opened this build that it started: the swap
--- keeps the chosen app only once its boot reports ready, and otherwise puts
--- the previous app back, as the Windows swap does with its boot-ready event.
---
--- FEATURES & RATIONALE:
--- 1. One-shot token: the swap opens the app with ERGOPTI_UPDATER_BOOT_READY
---    naming a file in its own fresh folder. The boot writes the launcher's
---    pid there once, atomically (temporary file, then rename), so a partial
---    write can never read as ready.
--- 2. Ready means the boot runs: boot complete, or the boot handing over to
---    the user (the Accessibility wait a new signature needs, onboarding).
---    Waiting for the user is healthy; a crash or a hang before it is not.
--- 3. Stale tokens are harmless: the launcher restarts its runtime with the
---    same environment, and by then the swap has removed its folder; the write
---    then fails and is logged at info level, never as an error.
--- 4. Only a token of the swap's shape is written, so an inherited variable
---    cannot make the boot create a file anywhere else.
--- 5. A Quit is no failed start: the swap's wait is this boot, so a user who
---    quits before the report (or during the probation) would otherwise see
---    the update rolled back and the previous app opened. A controlled user
---    exit writes `quit` to the token instead; the swap then keeps the build
---    and opens nothing.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local BootReadyToken = require("updater.engine.boot_ready_token")

local LOG = "updater_boot_ready"

M.ENVIRONMENT = BootReadyToken.ENVIRONMENT
M.QUIT_REPORT = BootReadyToken.QUIT_REPORT

-- The launcher exports its pid; the swap watches that process.
--- @param getenv function Environment reader.
--- @return string|nil pid
local function launcher_pid(getenv)
	local pid = getenv("ERGOPTI_LAUNCHER_PID")
	if type(pid) ~= "string" or not pid:match("^[1-9]%d*$") then return nil end
	return pid
end

local _token = BootReadyToken.new({
	logger = Logger, tag = LOG, pid = launcher_pid,
	getenv = os.getenv, io_open = io.open, rename = os.rename, remove = os.remove,
	words = {
		foreign = "Ignoring a boot-ready token outside the release swap's folder.",
		absent = "No release swap is waiting for this boot (%s).",
		no_pid = "The boot cannot report ready: the launcher exported no pid.",
		ready = "Boot reported ready to the release swap (%s).",
		quit = "The release swap was told that %s quit the updated app.",
	},
})




-- ==============================
-- ======= 1/ Public API ========
-- ==============================

--- Reports this boot as ready to the swap that opened it, at most once.
--- @param reason string What made the boot ready, for the log.
--- @param deps table|nil { getenv, io_open, rename } test doubles.
--- @return boolean reported True when the token was written by this call.
function M.report(reason, deps) return _token.report(reason, deps) end

--- Tells the release swap that the user quit this boot, at most once: it
--- keeps the build and opens nothing (header, point 5).
--- @param reason string What quit the app, for the log.
--- @param deps table|nil { getenv, io_open, rename } test doubles.
--- @return boolean reported True when the token was written by this call.
function M.report_quit(reason, deps) return _token.report_quit(reason, deps) end

--- Forgets the reports (tests only).
function M.reset_for_tests() _token.reset() end

return M
