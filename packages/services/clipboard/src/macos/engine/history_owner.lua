--- clipboard/engine/history_owner.lua

--- ==============================================================================
--- MODULE: Clipboard History Owner (macOS)
--- DESCRIPTION:
--- Runs the clipboard history on macOS: owns its settings, gives the shared
--- service (common/clipboard/engine/service.lua) its clock, files, Keychain and
--- cipher, and watches the clipboard while the history is on and the session is
--- the user's.
---
--- FEATURES & RATIONALE:
--- 1. The key is in the login Keychain, reached through the signed launcher as
---    the API keys are (ai/engine/api/token_crypto.lua). A Keychain that refuses
---    is not one without a key: the history then stays in memory.
--- 2. A lock, a sleep or another user's turn stops the watching and closes the
---    window. What is copied meanwhile is never recorded.
--- 3. A setting changed in the menu, restored or imported takes effect at once.
---    Turned off, the history is forgotten, its key included.
--- 4. Initialization is owned: start() runs once, from init.lua.
--- ==============================================================================

local M = {}

local Borrowers = require("clipboard.borrowers")
local Cipher = require("clipboard.engine.history_cipher")
local Codec = require("metrics.engine.privacy.vault_codec")
local Files = require("clipboard.adapters.history_files")
local FileSystem = require("core.fs.adapters.file_system")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.logger")
local Manifest = require("menu.engine.manifest_reader")
local OwnWrites = require("clipboard.adapters.own_writes")
local Pasteboard = require("clipboard.adapters.history_pasteboard")
local Paths = require("core.fs.engine.paths")
local Place = require("clipboard.engine.history_place")
local Random = require("core.crypto.engine.random_source")
local RemoteCopy = require("clipboard.adapters.remote_copy")
local Service = require("clipboard.engine.service")
local Identifiers = require("core.text._generated.identifiers")
local Settings = require("clipboard.engine.settings")
local Timings = require("core.timing.engine.timings")
local TimerScheduler = require("core.events.timer_scheduler")
local WakeWatcher = require("core.events.wake_watcher")
local Watcher = require("clipboard.engine.history_watcher")
local KEY = require("settings._generated.keys").KEY

local LOG = "clipboard.history"

--- The Keychain entry of its key, as token_crypto.lua names it.
M.KEY_ENTRY = Identifiers.clipboard_history.store

local SESSION_ENDS = { "screensDidLock", "systemWillSleep", "sessionDidResignActive" }
local SESSION_RETURNS = { "screensDidUnlock", "systemDidWake", "sessionDidBecomeActive" }
local USAGE_PAUSE_SEC = Timings.sec("adapters", "clipboard_history_usage_ms")

--- The menu-state key of each setting (settings/engine/preferences/preferences.lua).
M.STATE_KEYS = {
	[KEY.CLIPBOARD_HISTORY_ENABLED] = "clipboard_history_enabled",
	[KEY.CLIPBOARD_DAYS] = "clipboard_days",
	[KEY.CLIPBOARD_MOST] = "clipboard_most",
	[KEY.CLIPBOARD_LONGEST] = "clipboard_longest",
	[KEY.CLIPBOARD_HEAVIEST] = "clipboard_heaviest",
	[KEY.CLIPBOARD_CODE_MINUTES] = "clipboard_code_minutes",
	[KEY.CLIPBOARD_SENSITIVE_MINUTES] = "clipboard_sensitive_minutes",
	[KEY.CLIPBOARD_PRIVATE_WINDOWS] = "clipboard_private_windows",
	[KEY.CLIPBOARD_PICTURES_ENABLED] = "clipboard_pictures_enabled",
	[KEY.CLIPBOARD_PICTURES_MOST] = "clipboard_pictures_most",
	[KEY.CLIPBOARD_PICTURES_DAYS] = "clipboard_pictures_days",
	[KEY.CLIPBOARD_PICTURE_MEGABYTES] = "clipboard_picture_megabytes",
	[KEY.CLIPBOARD_PICTURES_MEGABYTES] = "clipboard_pictures_megabytes",
	[KEY.CLIPBOARD_CLEAN_LINKS] = "clipboard_clean_links",
}

--- The manifest defaults, which the menu folds into its first state.
M.DEFAULT_STATE = {}
for path, key in pairs(M.STATE_KEYS) do M.DEFAULT_STATE[key] = Manifest.default_for(path) end

-- The settings in force, by menu-state key.
local _values = {}
for key, value in pairs(M.DEFAULT_STATE) do _values[key] = value end
-- The rules, the service and the watcher once started.
local _rules, _service, _watcher = nil, nil, nil
-- The two session watchers, and whether the session is away.
local _ends, _returns, _away = nil, nil, false
-- Told of each change while the window is open.
local _observer = nil
-- Told that the menu's line of usage is out of date, and the refresh to come.
local _usage_observer, _usage_timer = nil, nil





-- ===========================
-- ===========================
-- ======= 1/ Settings =======
-- ===========================
-- ===========================

--- Reads one set of values as the shared settings do.
local function chosen(values)
	return Settings.read(function(path) return values[M.STATE_KEYS[path]] end)
end

--- Watches, or not, as the settings and the session say.
local function follow()
	if not _watcher then return end
	if _values[M.STATE_KEYS[KEY.CLIPBOARD_HISTORY_ENABLED]] and not _away then _watcher:start() else _watcher:stop() end
end

--- Applies the settings of a menu state. A state without them (built before this
--- owner's defaults) leaves those in force.
--- @param state table Menu state (flat keys).
--- @return boolean applied
function M.apply_state(state)
	local values = {}
	for _, key in pairs(M.STATE_KEYS) do
		values[key] = state[key]
		if values[key] == nil then values[key] = _values[key] end
		if type(values[key]) ~= type(M.DEFAULT_STATE[key]) then
			Logger.error(LOG, "Setting %s refused: its value has another type.", key)
			return false
		end
	end
	_values = values
	if _service then
		local enabled, settings = chosen(values)
		_service:configure(enabled, settings)
		follow()
	end
	return true
end

--- The settings in force, by menu-state key (a detached copy).
--- @return table values
function M.current_values()
	local copy = {}
	for key, value in pairs(_values) do copy[key] = value end
	return copy
end





-- ========================
-- ========================
-- ======= 2/ Ports =======
-- ========================
-- ========================

local function keychain()
	return require("ai.engine.api.token_crypto")
end

--- The key store of the service.
local KEYS = {
	get = function(done)
		keychain().decrypt_async("keychain:" .. M.KEY_ENTRY, function(ok, hex, reason)
			local key = ok and Codec.from_hex(hex) or nil
			if key and #key == Codec.KEY_BYTES then return done(key) end
			-- An unreadable key is not an absent one: a new key would orphan what it encrypted.
			done(nil, ok and "damaged" or reason or "refused")
		end)
	end,
	set = function(key, done)
		keychain().encrypt_async(M.KEY_ENTRY, Codec.to_hex(key), function(ok) done(ok == true) end)
	end,
	forget = function(done)
		keychain().delete_async(M.KEY_ENTRY, function(ok) done(ok == true) end)
	end,
}

--- The absolute folder of the history.
--- @return string
function M.folder()
	local home = os.getenv("HOME")
	if type(home) ~= "string" or home:sub(1, 1) ~= "/" then error("the clipboard history needs an absolute HOME", 0) end
	return home .. "/" .. require("core.fs._generated.app_dirs").macos.support_relative .. "/" .. Identifiers.clipboard_history.store
end

--- Reads the rules every system shares.
local function read_rules()
	local text, status = FileSystem.read_with_status(Paths.shared("clipboard/clipboard.json"))
	if status ~= "ok" then error("the rules of the clipboard history could not be read (" .. tostring(status) .. ")", 0) end
	return Json.decode(text)
end

--- The history changed: the window is told now, the menu later.
local function changed()
	if _observer then _observer() end
	if not _usage_observer or _usage_timer then return end
	_usage_timer = TimerScheduler.after(USAGE_PAUSE_SEC, function()
		_usage_timer = nil
		_usage_observer()
	end)
end

local function new_service()
	local enabled, settings = chosen(_values)
	local files = Files.new({ folder = M.folder(), pictures = Service.PICTURES, digest = Cipher.digest })
	return Service.new({
		rules = _rules, settings = settings, enabled = enabled,
		on_change = changed,
		now = function() return Service.milliseconds(TimerScheduler.now()) end,
		after = function(seconds, fn) return (TimerScheduler.after(seconds, fn)) end,
		cancel = TimerScheduler.cancel,
		random_bytes = function(count) return (Random.bytes(count)) end,
		digest = function(bytes) return Codec.to_hex(Cipher.digest(bytes)) end,
		read = files.read, write = files.write, delete = files.delete, pictures = files.pictures,
		keys = KEYS, cipher = Cipher.new,
	})
end

local function new_watcher()
	return Watcher.new({
		every = function(seconds, fn) return (TimerScheduler.every(seconds, fn)) end,
		cancel = TimerScheduler.cancel,
		count = Pasteboard.count,
		is_own = OwnWrites.is_own,
		holder = function() return Borrowers.foreign_holder(Identifiers.clipboard_history.store) end,
		front = Place.front,
		describe = Place.describe,
		read = Pasteboard.read,
		fetch = RemoteCopy.fetch,
		pictures = function() return _values[M.STATE_KEYS[KEY.CLIPBOARD_PICTURES_ENABLED]] == true end,
		copied = function(content, place)
			-- A pause suspends the history like every other function, as on Windows.
			if _paused() == true then return end
			if content.text then _service:copied(content.text, place) else _service:copied_picture(content, place) end
		end,
	})
end





-- ==========================
-- ==========================
-- ======= 3/ Session =======
-- ==========================
-- ==========================

--- Whether the screen is locked now; a session nobody can describe counts as locked.
local function screen_locked()
	local ok, properties = pcall(require("shortcuts.adapters.auto_click_native").session_properties)
	return not ok or type(properties) ~= "table" or properties.CGSSessionScreenIsLocked == true
end

--- The user is away: nothing is recorded and nothing stays on the screen.
local function leave()
	_away = true
	follow()
	local window = package.loaded["clipboard.ui.clipboard_history"]
	if window then window.close() end
end

--- The user may be back: a wake shows the lock screen first.
local function come_back()
	if screen_locked() then return end
	_away = false
	follow()
end

--- Whether the session is locked, asleep or another user's.
--- @return boolean
function M.is_away()
	return _away
end

--- Starts the history. A second start is a defect of the caller.
--- @param options table { paused() -> whether the driver is paused }
--- @return boolean started
function M.start(options)
	if _service then error("The clipboard history is already started.", 2) end
	if type(options) ~= "table" or type(options.paused) ~= "function" then
		error("The clipboard history needs to know whether a pause is on.", 2)
	end
	_paused = options.paused
	Logger.start(LOG, "Starting the clipboard history…")
	_rules = read_rules()
	_service = new_service()
	OwnWrites.install()
	_watcher = new_watcher()
	_ends, _returns = WakeWatcher.new(leave, SESSION_ENDS), WakeWatcher.new(come_back, SESSION_RETURNS)
	if not (_ends.start() and _returns.start()) then
		-- Without them, what is copied behind the lock would be recorded.
		_away = true
		Logger.error(LOG, "The lock and the sleep are not watched: no copy is recorded.")
	else
		_away = screen_locked()
	end
	_service:start()
	follow()
	Logger.success(LOG, "Clipboard history started.")
	return true
end

--- Stops watching and writes what is left. Nothing started is nothing to stop.
--- @return boolean stopped
function M.stop()
	if not _service then return true end
	_watcher:stop()
	local ends, returns = _ends.stop(), _returns.stop()
	_service:stop()
	if _usage_timer then TimerScheduler.cancel(_usage_timer) end
	_usage_timer = nil
	OwnWrites.uninstall()
	_service, _watcher, _observer, _paused = nil, nil, nil, nil
	return ends and returns
end





-- =============================
-- =============================
-- ======= 4/ For the UI =======
-- =============================
-- =============================

--- The running service, its rules and whether links lose their trackers.
--- @return table|nil service Nil when the history could not start.
--- @return table|nil rules
--- @return boolean clean
function M.service()
	return _service, _rules, _values[M.STATE_KEYS[KEY.CLIPBOARD_CLEAN_LINKS]] == true
end

--- Hears that the menu's line of usage is out of date.
--- @param observer function
function M.on_usage(observer)
	_usage_observer = observer
end

--- Hears each change of the history, until another observer or nil.
--- @param observer function|nil
function M.observe(observer)
	_observer = observer
end

return M
