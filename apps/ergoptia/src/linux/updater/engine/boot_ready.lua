--- updater/engine/boot_ready.lua

--- ==============================================================================
--- MODULE: Updater Boot Ready (Linux)
--- DESCRIPTION:
--- Tells the update watcher that started this daemon that it is ready: the
--- watcher keeps the updated installation only once its boot reports ready,
--- and otherwise puts the previous one back, as the Windows swap does with
--- its boot-ready event (updater/engine/restarter.lua).
---
--- FEATURES & RATIONALE:
--- 1. One-shot token: the watcher names a file in its own fresh folder through
---    ERGOPTI_UPDATER_BOOT_READY. The boot writes its pid there once,
---    atomically (temporary file, then rename), so a partial write can never
---    read as ready.
--- 2. Stale tokens are harmless: once the watcher decided it removes its
---    folder; a later start that still inherits the variable fails the write,
---    which is logged at info level.
--- 3. Only a token of the watcher's shape is written, so an inherited
---    variable cannot make the daemon create a file anywhere else.
--- 4. A Quit is no failed start: the watcher's wait is this daemon's startup,
---    so a user who quits it before the report (or during the probation) would
---    otherwise see the update rolled back and the previous daemon started. The
---    Quit writes `quit` to the token instead; the watcher then keeps the update
---    and starts nothing. A terminating signal (logout, a second launch's
---    restart, a service stop) reports the same, as on macOS.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local BootReadyToken = require("updater.engine.boot_ready_token")

local LOG = "updater.engine.boot_ready"

M.ENVIRONMENT = BootReadyToken.ENVIRONMENT
M.QUIT_REPORT = BootReadyToken.QUIT_REPORT

-- The watcher watches this daemon's own process.
--- @param _ function Environment reader (unused: the pid is this process's).
--- @param deps table|nil { pid } test double.
--- @return string|nil pid
local function daemon_pid(_, deps)
	local pid = deps and deps.pid or require("luv").os_getpid()
	if type(pid) ~= "number" or pid <= 0 or pid % 1 ~= 0 then return nil end
	return string.format("%.0f", pid)
end

local _token = BootReadyToken.new({
	logger = Logger, tag = LOG, pid = daemon_pid,
	getenv = os.getenv, io_open = io.open, rename = os.rename, remove = os.remove,
	words = {
		foreign = "Ignoring a boot-ready token outside the update watcher's folder.",
		absent = "No update watcher is waiting for this daemon (%s).",
		no_pid = "The daemon cannot report ready: its pid is unreadable.",
		ready = "Daemon reported ready to the update watcher (%s).",
		quit = "The update watcher was told that %s quit the updated daemon.",
	},
})

--- Reports this daemon as ready to the watcher that started it, at most once.
--- @param reason string What made the daemon ready, for the log.
--- @param deps table|nil { getenv, pid, io_open, rename } test doubles.
--- @return boolean reported True when the token was written by this call.
function M.report(reason, deps) return _token.report(reason, deps) end

--- Tells the update watcher that the user quit this daemon, at most once: it
--- keeps the update and starts nothing (header, point 4).
--- @param reason string What quit the daemon, for the log.
--- @param deps table|nil { getenv, io_open, rename } test doubles.
--- @return boolean reported True when the token was written by this call.
function M.report_quit(reason, deps) return _token.report_quit(reason, deps) end

--- Forgets the reports (tests only).
function M.reset_for_tests() _token.reset() end

return M
