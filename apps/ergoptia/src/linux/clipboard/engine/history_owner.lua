--- clipboard/engine/history_owner.lua

--- ==============================================================================
--- MODULE: Clipboard History Owner (Linux)
--- DESCRIPTION:
--- Runs the history of copies for the daemon's life: gives the shared service
--- (clipboard/engine/service.lua) its clock, files, key store and cipher, watches
--- the clipboard while the history is on, and follows the settings.
---
--- FEATURES & RATIONALE:
--- 1. Turned off, nothing watches and what was kept is forgotten, its key too.
--- 2. A setting changed in the menu, restored or imported takes effect at the
---    next reading of the settings, without a restart. The same settings read
---    again change nothing: the menu reads them each time it is built.
--- 3. A session that locks or sleeps closes the window. Whether it is locked is
---    asked of logind at each copy, since no signal says that it was unlocked.
--- 4. Explicit lifecycle: the daemon starts it once and stops it once.
--- ==============================================================================

local M = {}

local Cipher = require("clipboard.adapters.history_cipher")
local Files = require("clipboard.adapters.history_files")
local FileSystem = require("core.fs.adapters.file_system")
local Identifiers = require("core.text.engine.identifiers")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Native = require("luv")
local OwnUse = require("clipboard.adapters.own_use")
local Paths = require("core.fs.engine.paths")
local PrivateWindow = require("metrics.engine.view.private_window")
local Reader = require("clipboard.adapters.selection_reader")
local Recorder = require("clipboard.engine.recorder")
local SecureApps = require("apps.engine.secure_apps")
local Service = require("clipboard.engine.service")
local Settings = require("clipboard.engine.clipboard_settings")
local ShellRunner = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local TimerScheduler = require("core.events.timer_scheduler")
local Timings = require("core.timing.engine.timings")
local Watch = require("clipboard.adapters.selection_watch")

local LOG = "clipboard.history"
local PLATFORM = "linux"
local LOCK_TIMEOUT_MS = Timings.ms("adapters", "clipboard_history_lock_timeout_ms")
-- The user's session on the seat, then what logind says of its lock.
local LOCK_COMMAND = '@{loginctl} show-session "$(@{loginctl} show-user USER -p Display --value)" -p LockedHint --value' -- system-api: logind's command line

-- What runs: { service, files, rules, foreground, recorder?, refusal?, away, clean, applied,
-- app_named, app_missed, on_notice, noticed }.
local _run = nil
-- Told of each change while the window is open.
local _observer = nil





-- ======================================
-- ======================================
-- ======= 1/ Where It Was Copied =======
-- ======================================
-- ======================================

--- Asks for the menu to be drawn again when what it warns of changed: it is
--- drawn on request only, and too costly to draw at each copy.
local function tell_notice()
	local notice = M.refusal() and "unwatched" or M.names_no_app() and "unnamed" or nil
	if notice == _run.noticed then return end
	_run.noticed = notice
	_run.on_notice()
end

--- The last part of an application's identity, for a person: its name.
local function label_of(app)
	return app:match("([^%.]+)$") or app
end

--- Where the user is now.
--- @return table place For the recorder.
local function place()
	local app, title, spoken = _run.foreground()
	app = app or ""
	if app == "" then _run.app_missed = true else _run.app_named = true end
	tell_notice()
	-- An unanswered field check is not « no password »: it is kept as a sensitive copy.
	local verdict = require("platform.focus.secure_field_detector").getVerdict()
	return { app = app, label = label_of(app), secure = app ~= "" and SecureApps.is_secure_app(PLATFORM, app),
		password = verdict ~= "insecure", private = PrivateWindow.matches(title or "") or PrivateWindow.matches(spoken or "") }
end

--- The question to logind, for the user the daemon runs as.
local function lock_command()
	return SystemCommands.fill((LOCK_COMMAND:gsub("USER", tostring(Native.getuid()))))
end

--- What logind answered. One that cannot say is no lock: the user is copying,
--- or opening the window, which a locked screen does not let them do.
local function locked_from(text)
	return (text or ""):match("%S+") == "yes"
end

--- Asks whether the session is locked, without waiting for the answer.
--- @param done function Receives a boolean.
local function ask_locked(done)
	local run = _run
	local function answer(text)
		run.away = locked_from(text)
		-- A pause suspends the history like every other function, as on Windows.
		done(run.away or run.paused() == true)
	end
	if not ShellRunner.has_command("loginctl") then return answer(nil) end
	local handle = ShellRunner.run_async("/bin/sh", { "-c", lock_command() }, { timeout_ms = LOCK_TIMEOUT_MS },
		function(result) answer(result.stdout) end)
	if not handle then answer(nil) end
end

--- Whether the session is locked, for the window that is about to open.
--- @return boolean
function M.is_away()
	if not _run then return true end
	if _run.away then
		local text = ShellRunner.has_command("loginctl") and ShellRunner.exec(lock_command() .. " 2>/dev/null") or nil
		_run.away = locked_from(text)
	end
	return _run.away
end

--- The session locked or sleeps: nothing stays on the screen.
function M.session_left()
	if not _run then return end
	_run.away = true
	local window = package.loaded["clipboard.ui.clipboard_history"]
	if window then window.close() end
end





-- ===========================
-- ===========================
-- ======= 2/ Watching =======
-- ===========================
-- ===========================

local function stop_watching()
	Watch.stop()
	if _run.recorder then _run.recorder:stop() end
	_run.recorder, _run.watching, _run.refusal = nil, false, nil
	tell_notice()
end

local function start_watching()
	local run = _run
	run.watching, run.refusal = true, nil
	Watch.start({
		on_begin = function(tool)
			run.recorder = Recorder.new({ service = run.service, reader = Reader.new(tool), place = place,
				locked = ask_locked, after = TimerScheduler.after, cancel = TimerScheduler.cancel })
			run.recorder:begin()
		end,
		on_change = function() run.recorder:changed() end,
		on_end = function(reason)
			run.refusal = reason
			if run.recorder then run.recorder:stop() end
			run.recorder = nil
			tell_notice()
		end,
	})
	tell_notice()
end

--- Whether two readings of the settings say the same.
local function same(a, b)
	for name, value in pairs(a) do
		if b[name] ~= value then return false end
	end
	return true
end

--- Applies the settings in force.
local function apply()
	local enabled, settings, clean = Settings.current()
	_run.clean = clean
	if _run.applied and _run.applied.enabled == enabled and same(_run.applied.settings, settings) then return end
	local first = _run.applied == nil
	_run.applied = { enabled = enabled, settings = settings }
	if not first then _run.service:configure(enabled, settings) end
	if enabled and not _run.watching then start_watching() elseif not enabled and _run.watching then stop_watching() end
end

--- Reads the settings again and applies them. A file that cannot be read
--- changes nothing of what runs.
function M.refresh()
	if Settings.refresh() and _run then apply() end
end





-- ============================
-- ============================
-- ======= 3/ Lifecycle =======
-- ============================
-- ============================

--- Reads the rules every system shares.
local function read_rules()
	local text, status = FileSystem.read_with_status(Paths.shared("clipboard/clipboard.json"))
	assert(status == "ok", "the rules of the clipboard history could not be read")
	return Json.decode(text)
end

--- The ports of the service.
local function new_service(rules, files, keys)
	local enabled, settings = Settings.current()
	return Service.new({
		rules = rules, settings = settings, enabled = enabled,
		on_change = function() if _observer then _observer() end end,
		now = function()
			return Service.milliseconds(Native.gettimeofday())
		end,
		after = TimerScheduler.after, cancel = TimerScheduler.cancel,
		random_bytes = Cipher.random_bytes, digest = OwnUse.digest,
		read = files.read, write = files.write, delete = files.delete, pictures = files.pictures,
		keys = keys, cipher = Cipher.new,
	})
end

--- The history's folder, beside the logs: never in the configuration, which a
--- backup, an export or a synchronized folder takes.
--- @return string
function M.folder()
	return require("settings.engine.paths").state(Identifiers.clipboard_history.store)
end

--- Starts the history.
--- @param opts table { foreground = fn() -> application id or nil, window title or nil,
---   the title it gives to screen readers or nil,
---   paused = fn() -> whether the driver is paused, on_notice = fn() called when what
---   the menu warns of changed (refusal, names_no_app), keys? = the key's port, for tests }
function M.start(opts)
	if _run then error("the clipboard history is already started", 2) end
	Logger.start(LOG, "Starting the clipboard history…")
	local rules = read_rules()
	local files = Files.new({ folder = M.folder(), pictures = Service.PICTURES, cipher = Cipher.new })
	local keys = opts.keys or require("clipboard.adapters.history_key").new()
	Settings.refresh()
	_run = { rules = rules, files = files, foreground = opts.foreground, paused = opts.paused,
		on_notice = opts.on_notice, away = false, watching = false,
		service = new_service(rules, files, keys) }
	_run.service:start()
	apply()
	Logger.success(LOG, "Clipboard history started (%s).", _run.applied.enabled and "on" or "off")
end

--- Stops watching and writes what is left.
function M.stop()
	local run = _run
	if not run then return end
	stop_watching()
	run.files.finish()
	run.service:stop()
	_run, _observer = nil, nil
	Logger.info(LOG, "Clipboard history stopped.")
end

--- What the window shows.
--- @return table|nil service, table|nil rules, boolean|nil clean
function M.service()
	if not _run then return nil end
	return _run.service, _run.rules, _run.clean
end

--- Why nothing new is recorded although the history is on.
--- @return string|nil reason
function M.refusal() return _run and _run.refusal or nil end

--- Whether a copy was made while the desktop has never named an application: a
--- password manager that marks nothing is then not recognized. One name is
--- enough to say that the desktop does, since an empty screen has none either.
--- @return boolean
function M.names_no_app()
	return _run ~= nil and _run.watching and _run.app_missed == true and not _run.app_named
end

--- Tells the open window of each change; nil when it closes.
--- @param fn function|nil
function M.observe(fn) _observer = fn end

return M
