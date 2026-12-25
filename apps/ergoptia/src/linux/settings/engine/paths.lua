--- settings/engine/paths.lua

--- ==============================================================================
--- MODULE: Linux User-Directory Resolver
--- DESCRIPTION:
--- Single source of truth for the user's home, config and data directories,
--- mirroring the macOS core/fs/engine/paths.lua config helpers.
---
--- WHY THIS EXISTS:
--- Fifteen files derived `$HOME` themselves, across nineteen call sites, with
--- SIX different answers for what to do when it is unset:
---
---     os.getenv("HOME") or "/tmp"          -- crash reporter, updater
---     os.getenv("HOME") or "~"             -- hotstrings, kanata, keystats…
---     os.getenv("HOME") or ""              -- gestures
---     os.getenv("HOME") or "."             -- logger sink
---     os.getenv("HOME") or "/home/user"    -- five webview bridges
---     os.getenv("HOME") .. "/…"            -- menu_builder: no fallback at all
---
--- Two of those are actively wrong rather than merely inconsistent. The bare
--- concatenation THROWS on a nil HOME, taking the menu build down. And `"~"` is
--- not expanded by io.open — Lua does no tilde expansion — so every path built
--- on that fallback silently addresses a literal directory named `~` in the
--- current folder, creating it on write and reading nothing on load.
---
--- `"/home/user"` deserves its own mention: it is a plausible-looking path that
--- belongs to nobody. Writing a user's personal hotstrings there is worse than
--- failing, because it looks like it worked.
---
--- FEATURES & RATIONALE:
--- 1. ONE policy for a missing HOME, applied everywhere: fall back to TMPDIR (or
---    /tmp). A temp path is honest — it is obviously not the user's home, it is
---    writable, and nothing there is mistaken for durable state.
--- 2. XDG-aware: XDG_CONFIG_HOME, XDG_DATA_HOME and XDG_STATE_HOME (the logs)
---    are honoured where the spec says they should be, so containerised and
---    sandboxed installs work.
--- 3. No tilde, ever. Every path returned is absolute.
--- ==============================================================================

local M = {}

local AppDirs = require("core.fs.engine.app_dirs")
local NativePath = require("core.fs.engine.native_path")
local SystemCommands = require("core.process.engine.system_commands")

local CONFIG_DIR_STORAGE_KEY = "paths.config_dir"
-- Bootstrap storage key of the LogsDirPath override, from the shared registry.
local LOGS_DIR_STORAGE_KEY = AppDirs.linux_storage_key

--- The bootstrap storage keys that hold a folder the user chose; the legacy
--- folder migration follows them when it moves the folder.
M.LOCATOR_STORAGE_KEYS = { CONFIG_DIR_STORAGE_KEY, LOGS_DIR_STORAGE_KEY }

--- Admits native absolute bases; XDG requires relative values to be ignored.
--- @param value any Environment-provided directory.
--- @return string|nil normalized
local function absolute_directory(value)
	if type(value) ~= "string" or value:sub(1, 1) ~= "/" then return nil end
	return value:match("^/+$") and "/" or value:gsub("/+$", "")
end

--- Joins a child without giving the filesystem root a second leading slash.
--- @param base string Absolute parent directory.
--- @param child string Relative child path.
--- @return string path
local function child_directory(base, child)
	return (base == "/" and "" or base) .. "/" .. child
end




-- =========================================
-- =========================================
-- ======= 1/ Base directories =============
-- =========================================
-- =========================================

--- Returns the configured account home without a temporary-directory fallback.
--- Privacy identity needs the real account root, while file placement can use
--- home()'s existing temporary-directory policy when HOME is absent.
--- @return string|nil Account home, or nil when unavailable.
function M.account_home()
	return absolute_directory(os.getenv("HOME"))
end

--- The user's home directory.
---
--- When HOME is unset — a bare systemd unit, a container without a passwd entry
--- — the answer is a temp directory rather than a guess. `"~"` would be taken
--- literally by io.open, and `"/home/user"` is somebody else's path.
--- @return string Absolute path, no trailing slash.
function M.home()
	local home = M.account_home()
	if home ~= nil then return home end
	return absolute_directory(os.getenv("TMPDIR")) or "/tmp"
end

--- The XDG config root ($XDG_CONFIG_HOME, or ~/.config).
--- @return string Absolute path, no trailing slash.
function M.config_home()
	return absolute_directory(os.getenv(AppDirs.linux.config_env))
		or child_directory(M.home(), AppDirs.linux.config_fallback)
end

--- The XDG data root ($XDG_DATA_HOME, or ~/.local/share).
--- @return string Absolute path, no trailing slash.
function M.data_home()
	return absolute_directory(os.getenv(AppDirs.linux.data_env))
		or child_directory(M.home(), AppDirs.linux.data_fallback)
end

--- The XDG cache root ($XDG_CACHE_HOME, or ~/.cache).
--- @return string Absolute path, no trailing slash.
function M.cache_home()
	return absolute_directory(os.getenv(AppDirs.linux.cache_env))
		or child_directory(M.home(), AppDirs.linux.cache_fallback)
end

--- The default driver configuration directory, without a user override.
--- @return string Absolute path, no trailing slash.
function M.default_config_dir()
	return child_directory(M.config_home(), AppDirs.linux.folder_name)
end

--- The effective driver configuration directory.
---
--- The override lives in the bootstrap storage, whose own location depends only
--- on config_home(). It therefore remains discoverable after the directory it
--- points at changes and cannot recurse through M.config().
--- @return string Absolute path, no trailing slash.
function M.get_config_dir()
	local ok, Storage = pcall(require, "core.fs.adapters.storage")
	if not ok or type(Storage) ~= "table" or type(Storage.get) ~= "function" then
		return M.default_config_dir()
	end
	local configured = Storage.get(CONFIG_DIR_STORAGE_KEY, nil)
	if type(configured) ~= "string" or configured:sub(1, 1) ~= "/" or configured:find("%z") then
		return M.default_config_dir()
	end
	if configured:match("^/+$") then return "/" end
	-- Something other than slashes remains, so trimming never empties the path.
	return (configured:gsub("/+$", ""))
end

--- Normalizes a bootstrap configuration override without storing it.
--- @param path any Candidate path.
--- @return string|nil normalized
local function normalize_config_override(path)
	if type(path) ~= "string" or path:find("%z") then return nil end
	local normalized = path:match("^/+$") and "/" or path:gsub("/+$", "")
	if normalized ~= "" and normalized:sub(1, 1) ~= "/" then return nil end
	return normalized
end

--- Requires a real directory before publishing its bootstrap locator.
--- mkdir acknowledges existing directories and directory symlinks, creates
--- missing ancestors, and refuses files or failed creates without a probe file.
--- @param normalized string Absolute override, or empty for the default.
--- @return boolean prepared
local function make_directory(target)
	-- A folder already there is what mkdir -p would acknowledge: every start but
	-- the first one, before the keyboard is served.
	if require("core.fs.engine.native_directory").target_kind(target) == "directory" then return true end
	local Shell = require("core.process.adapters.shell_runner")
	local called, ready = pcall(Shell.run, SystemCommands.path("mkdir") .. " -p -- " .. Shell.quote(target) .. " 2>/dev/null")
	return called and ready == true
end

local function prepare_config_directory(normalized)
	if make_directory(normalized == "" and M.default_config_dir() or normalized) then return true end
	require("core.logger.engine.shim").error("settings.engine.paths", "Configuration directory could not be prepared; bootstrap settings are unchanged.")
	return false
end

--- Creates the configuration directory when it is the default one, so a
--- locale chosen before any config.toml exists is written (maintainer
--- decision of 2026-11-22). A custom directory is never created here: a
--- missing one may be an unmounted volume, and its write refuses the change.
--- @return boolean ready False only when the default directory could not be made.
function M.prepare_default_config_dir()
	local target = M.get_config_dir()
	if target ~= M.default_config_dir() then return true end
	if make_directory(target) then return true end
	require("core.logger.engine.shim").error("settings.engine.paths", "The default configuration directory could not be created.")
	return false
end

--- Hands the resolved configuration directory to the log redactor, which masks
--- the names under it at write time. Required lazily: the sink reads this module
--- when it installs, so neither may require the other at load.
local function follow_config_dir_in_logs()
	require("core.logger.engine.sink").follow_config_dir(M.get_config_dir())
end

--- Persists a configuration-directory override.
--- @param path string Empty/default resets the override; custom paths must be absolute.
--- @return boolean True only when bootstrap storage confirms the mutation.
function M.set_config_dir(path)
	local normalized = normalize_config_override(path)
	if normalized == nil then return false end

	local ok, Storage = pcall(require, "core.fs.adapters.storage")
	if not ok or type(Storage) ~= "table" then return false end
	if not prepare_config_directory(normalized) then return false end
	local committed
	if normalized == "" or normalized == M.default_config_dir() then
		committed = type(Storage.delete) == "function"
			and Storage.delete(CONFIG_DIR_STORAGE_KEY) == true
	else
		committed = type(Storage.set) == "function"
			and Storage.set(CONFIG_DIR_STORAGE_KEY, normalized) == true
	end
	if committed then follow_config_dir_in_logs() end
	return committed
end




-- =========================================
-- =========================================
-- ======= 2/ Driver directories ===========
-- =========================================
-- =========================================

--- The driver's config directory, optionally with a path appended.
--- @param rel string|nil Path relative to the driver config dir.
--- @return string Absolute path, no trailing slash.
function M.config(rel)
	local base = M.get_config_dir()
	if type(rel) ~= "string" or rel == "" then return base end
	return ((base == "/" and "" or base) .. "/" .. (rel:gsub("^/+", "")))
end

--- The driver's data directory, optionally with a path appended.
--- @param rel string|nil Path relative to the driver data dir.
--- @return string Absolute path, no trailing slash.
function M.data(rel)
	local base = child_directory(M.data_home(), AppDirs.linux.folder_name)
	if type(rel) ~= "string" or rel == "" then return base end
	return (base .. "/" .. (rel:gsub("^/+", "")))
end

--- The driver's cache directory, optionally with a path appended. Everything
--- here may be deleted at any time and is rebuilt on demand.
--- @param rel string|nil Path relative to the driver cache dir.
--- @return string Absolute path, no trailing slash.
function M.cache(rel)
	local base = child_directory(M.cache_home(), AppDirs.linux.folder_name)
	if type(rel) ~= "string" or rel == "" then return base end
	return (base .. "/" .. (rel:gsub("^/+", "")))
end

--- The driver's state directory (beside the logs), optionally with a path
--- appended: machine state that is neither configuration nor a cache.
--- @param rel string|nil Path relative to the driver state dir.
--- @return string Absolute path, no trailing slash.
function M.state(rel)
	local base = child_directory(M.state_home(), AppDirs.linux.folder_name)
	if type(rel) ~= "string" or rel == "" then return base end
	return (base .. "/" .. (rel:gsub("^/+", "")))
end

--- The keystats's metrics store. It lives in the data directory, so it does not
--- move with the configuration directory; the onboarding consent text and the
--- keystats both read it here so they cannot name different files.
--- @return string Absolute path of metrics.sqlite.
function M.metrics_path()
	return M.data("metrics.sqlite")
end




-- =========================================
-- =========================================
-- ======= 3/ Logs directory ===============
-- =========================================
-- =========================================

--- The XDG state root ($XDG_STATE_HOME, or ~/.local/state): logs are state.
--- @return string Absolute path, no trailing slash.
function M.state_home()
	return absolute_directory(os.getenv(AppDirs.linux.base_env))
		or child_directory(M.home(), AppDirs.linux.base_fallback)
end

--- The default logs folder, ${XDG_STATE_HOME:-~/.local/state}/<app folder>/logs.
--- @return string Absolute path, no trailing slash.
function M.default_logs_dir()
	return child_directory(M.state_home(), AppDirs.linux.relative)
end

--- Validates a logs-folder override and makes it a folder the application
--- owns: the default folder, or one whose last component is the application
--- folder name. Anything else gets that subfolder appended, so retention never
--- deletes in a folder the user merely picked.
--- @param path any Candidate override.
--- @return string|nil normalized Absolute path without trailing slash, or "".
--- @return string|nil error_message
function M.normalize_logs_dir(path)
	if type(path) ~= "string" then return nil, "the logs folder must be a string" end
	if path:find("%z") then return nil, "the logs folder must not contain NUL" end
	if path == "" then return "" end
	local normalized = path:match("^/+$") and "/" or path:gsub("/+$", "")
	if normalized:sub(1, 1) ~= "/" then
		return nil, "the logs folder must be an absolute path"
	end
	if normalized ~= M.default_logs_dir() and not M.is_app_folder_name(NativePath.basename(normalized)) then
		normalized = child_directory(normalized, AppDirs.linux.folder_name)
	end
	return normalized
end

--- Whether a folder name is the application's, current or former: a logs
--- folder the user chose under such a name is used as it is, never given a
--- second application folder inside it (decided by the agent, 2026-12-16).
--- @param name string|nil Last component of a folder.
--- @return boolean
function M.is_app_folder_name(name)
	return require("core.fs.engine.app_folder_name").is(name, "linux")
end

--- The effective logs folder: the LogsDirPath override from bootstrap storage,
--- or the default. Resolved per call, like the configuration folder, so a
--- reload after the path editor saved a new folder needs no other hand-off.
--- @return string Absolute path, no trailing slash.
function M.get_logs_dir()
	local ok, Storage = pcall(require, "core.fs.adapters.storage")
	if not ok or type(Storage) ~= "table" or type(Storage.get) ~= "function" then
		return M.default_logs_dir()
	end
	local configured = Storage.get(LOGS_DIR_STORAGE_KEY, nil)
	local normalized = type(configured) == "string" and M.normalize_logs_dir(configured) or nil
	if type(normalized) ~= "string" or normalized == "" then return M.default_logs_dir() end
	return normalized
end

--- Persists a logs-folder override.
--- @param path string Empty/default resets the override; a custom folder must be absolute.
--- @return boolean True only when bootstrap storage confirms the mutation.
--- @return string|nil error_message Why a folder was refused.
function M.set_logs_dir(path)
	local normalized, err = M.normalize_logs_dir(path)
	if normalized == nil then return false, err end
	local ok, Storage = pcall(require, "core.fs.adapters.storage")
	if not ok or type(Storage) ~= "table" then return false, "bootstrap storage is unavailable" end
	if normalized == "" or normalized == M.default_logs_dir() then
		return type(Storage.delete) == "function"
			and Storage.delete(LOGS_DIR_STORAGE_KEY) == true
	end
	return type(Storage.set) == "function"
		and Storage.set(LOGS_DIR_STORAGE_KEY, normalized) == true
end

--- Persists the paths editor's related overrides in one bootstrap publication.
--- A missing logs value preserves its current override; defaults remove keys.
--- @param config_dir string Configuration override, empty for the default.
--- @param logs_dir string|nil Logs override, empty for the default.
--- @return boolean saved Strict acknowledgement for the entire batch.
function M.set_paths(config_dir, logs_dir)
	local config = normalize_config_override(config_dir)
	if config == nil then return false end
	local logs = logs_dir ~= nil and M.normalize_logs_dir(logs_dir) or nil
	if logs_dir ~= nil and logs == nil then return false end
	local values, deletions = {}, {}
	local function append(key, value, default)
		if value == "" or value == default then deletions[#deletions + 1] = key
		else values[key] = value end
	end
	append(CONFIG_DIR_STORAGE_KEY, config, M.default_config_dir())
	-- A missing logs value is nil, which adds neither a value nor a deletion.
	append(LOGS_DIR_STORAGE_KEY, logs, M.default_logs_dir())
	local ok, Storage = pcall(require, "core.fs.adapters.storage")
	if not ok or type(Storage) ~= "table" or type(Storage.set_many) ~= "function" then return false end
	if not prepare_config_directory(config) then return false end
	local called, saved = pcall(Storage.set_many, values, deletions)
	local committed = called and saved == true
	if committed then follow_config_dir_in_logs() end
	return committed
end

return M
