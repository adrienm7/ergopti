--- settings/engine/paths.lua

--- ==============================================================================
--- MODULE: Config Path Resolution
--- DESCRIPTION:
--- Resolves the single machine-specific configuration directory and every
--- personal file derived from it, and owns the paths.toml bootstrap that stores
--- the user's override.
---
--- FEATURES & RATIONALE:
--- 1. It lives in infra/ because infra/ depends on it. personal_hotstrings.lua
---    and personal_shortcuts.lua both resolve their file through get(key), and
---    while this code sat in ui/menu/ that made the infrastructure layer import
---    the menu — a dependency pointing exactly the wrong way, and one that made
---    the resolver unreachable from anything that must not draw a UI.
--- 2. ONE writer of paths.toml. Two lived here before, in two files: the
---    onboarding wizard's persist_config_dir_for_wizard and the path editor's
---    apply_and_reload, near-duplicates that differed in whether they reloaded
---    and in how they treated a value equal to the default. set_paths is the
---    single writer (set_config_dir is its configuration-only form); whether to
---    reload afterwards is the caller's business, which is the actual
---    difference between those two.
--- 3. Resolution works BEFORE init(). Modules requiring this during their own
---    load — keystats's init IIFE among them — must still get the
---    user-configured directory, so the default is computed at module load and
---    paths.toml is lazy-read on first use. A packaged launch exports its stable
---    user-writable bootstrap path; source-tree launches retain the adjacent
---    development file. init() only overrides the base directory and creates
---    what is missing.
--- 4. The failure mode this file exists to avoid is not a crash. A wrong-depth
---    path resolves to a directory that EXISTS and holds nothing, the write
---    succeeds against the wrong place, and nothing is logged. Five separate
---    bugs of that shape are recorded in this repo, which is why
---    tests/unit/menu/ui/paths/test_resolution_matrix.lua stats every answer
---    rather than comparing strings.
--- 5. User overrides are validated at this owner boundary, on both load and
---    save. Native pickers and typed webview fields therefore cannot disagree:
---    every persisted override is an absolute native path, never cwd-relative
---    or a literal tilde segment.
--- 6. The logs folder is the second key, LogsDirPath. Empty means
---    ~/Library/Logs/<app folder>/. A folder not named after the application
---    gets that subfolder appended: the native logger worker restricts its
---    folder to the owner and purges old logs there, which must never happen to
---    a folder such as ~/Documents that the user merely picked.
--- ==============================================================================

local M = {}
local hs         = hs
local Logger     = require("core.logger.engine.logger")
local NativePath = require("core.fs.engine.native_path")
local text_utils = require("core.text.engine.utils")
local FileSystem = require("core.fs.adapters.file_system")
local TomlCodec  = require("core.text.engine.toml.codec")
local AppDirs    = require("core.fs.engine.app_dirs")
local LogFolders = require("core.logger.engine.log_folders")
local LOG        = "config_paths"





-- ====================================
-- ====================================
-- ======= 1/ Constants + state =======
-- ====================================
-- ====================================






-- Bootstrap filename. In source-tree mode it remains next to init.lua
-- (gitignored); the packaged launcher exports a stable user-writable path because
-- its init.lua lives inside the signed application resources.
local PATHS_FILENAME = "paths.toml"

-- The file adapter's detail for a lookup through a folder that does not exist
local MISSING_PREFIX = "missing path prefix: "

-- Exact path exported by the native packaged launcher. Ignore a missing,
-- relative, or empty inherited value so standalone Hammerspoon development keeps
-- using the source-adjacent bootstrap and never writes through an ambiguous cwd.
local MANAGED_PATHS_ENV = "ERGOPTI_PATHS_FILE"
local _managed_paths_file = os.getenv(MANAGED_PATHS_ENV)
if type(_managed_paths_file) ~= "string"
		or _managed_paths_file == ""
		or _managed_paths_file:sub(1, 1) ~= "/" then
	_managed_paths_file = nil
end

-- The two keys stored in paths.toml: the configuration folder, and the logs
-- folder named by the shared application-folders registry.
local CONFIG_DIR_KEY = AppDirs.config.override_key
local LOGS_DIR_KEY   = AppDirs.override_key

-- Driver root — derived at module-load time so standalone source-tree launches
-- can read their adjacent paths.toml before M.init(). M.init() may override it.
local _src      = debug.getinfo(1, "S").source:sub(2)
local _base_dir = NativePath.directory_prefix(NativePath.dirname(_src) or "") or "./"

-- Computed at module load, not in init(), for the same reason: anything written
-- under the config dir must land outside the source tree by construction, even
-- for a consumer that required this module before init() ran.
local _home = os.getenv("HOME")
local _default_config_dir = (function()
	local home = os.getenv(AppDirs.config.macos_base_env)
	if type(home) == "string" and home ~= "" then
		return home .. "/" .. AppDirs.config.macos_relative .. "/"
	end
	return nil
end)()

-- The OS-default logs folder, from the one formula over the same home.
local _default_logs_dir = LogFolders.default_logs_dir(_home) or LogFolders.homeless_logs_dir()

-- In-memory cache: { ConfigDirPath = "...", LogsDirPath = "..." } or {}; nil = not yet loaded.
local _bootstrap = nil
local _bootstrap_status = nil
local _bootstrap_snapshot = nil

-- Module-load path discovery lets early consumers resolve read-only paths, but
-- it is not lifecycle initialization. Only M.init() may publish this sentinel.
local _initialized = false

-- Directories already ensured this session. get("ConfigTomlPath") runs through
-- file_in_driver_subdir on EVERY save_prefs() — i.e. on every menu toggle, on
-- the run loop that services the typing event tap — and used to fork /bin/sh for
-- a directory that exists from the first boot onwards.
local _ensured_dirs = {}

-- Paths get() resolved for the current configuration directory, by key. Every
-- answer used to cost a stat of its folder (ensure_dir rechecks a memoised
-- directory) and PersonalTomlPath re-read personal_hotstrings.toml, on callers
-- that run per keystroke (the physical-shortcut admission resolves
-- ConfigTomlPath on each key). On a configuration folder over a network share
-- each of those calls is one round trip on the thread that serves the event
-- taps. A path is kept only once its folder is proved to exist; a moved
-- configuration directory starts an empty table. A folder deleted by hand
-- during the session is not recreated by get(): the next write through it
-- fails and logs, and the next start recreates it.
local _resolved_dir = nil
local _resolved = {}





-- ====================================
-- ====================================
-- ======= 2/ Bootstrap helpers =======
-- ====================================
-- ====================================






--- Returns the absolute path to paths.toml.
--- @return string
local function paths_file()
	return _managed_paths_file or ((_base_dir or "") .. PATHS_FILENAME)
end

--- Returns the legacy source-adjacent bootstrap path. Packaged builds prior to
--- the managed-path contract could leave an override here when run from a
--- writable location; it is read once for migration, never preferred for writes.
--- @return string
local function legacy_paths_file()
	return (_base_dir or "") .. PATHS_FILENAME
end

--- True for the home-relative spelling dev.108 to dev.117 persisted.
--- @param value any Raw ConfigDirPath value.
--- @return boolean
local function is_home_relative(value)
	return type(value) == "string" and (value == "~" or value:sub(1, 2) == "~/")
end

--- Expands the home-relative value releases dev.108 to dev.117 persisted.
--- Only the paths.toml reader (and the default-folder check below) calls this:
--- M.init() then rewrites the file once, instead of aborting a boot the user
--- cannot repair from inside the app. New input (path editor, wizard) must
--- still be absolute and is never expanded.
--- @param value any Raw ConfigDirPath value read from paths.toml.
--- @param home string|nil Home folder; the process one by default.
--- @return string|nil expanded Unchanged unless home-relative.
--- @return string|nil error_detail
local function expand_legacy_home(value, home)
	if not is_home_relative(value) then return value end
	home = home or _home
	if type(home) ~= "string" or home:sub(1, 1) ~= "/" then
		return nil, "ConfigDirPath starts with ~ but HOME is not an absolute path"
	end
	return (home:gsub("/+$", "")) .. value:sub(2)
end

--- Validates and normalizes one folder override.
--- @param value string|nil Empty/nil clears the override.
--- @param key string|nil paths.toml key named in the refusal (ConfigDirPath by default).
--- @return string|nil normalized Absolute path with a trailing slash, or "".
--- @return string|nil error_detail
local function normalize_config_dir_override(value, key)
	key = key or CONFIG_DIR_KEY
	if value == nil or value == "" then return "" end
	if type(value) ~= "string" then
		return nil, key .. " must be a string or empty"
	end
	if value:find("\0", 1, true) then
		return nil, key .. " must not contain NUL"
	end
	if not NativePath.is_absolute(value) then
		return nil, key .. " must be an absolute path"
	end
	return NativePath.with_trailing_separator(value)
end

--- Whether a folder name is the application's, current or former: a logs
--- folder the user chose under such a name is used as it is, never given a
--- second application folder inside it (decided by the agent, 2026-12-16).
--- @param name string|nil Last component of a folder.
--- @return boolean
function M.is_app_folder_name(name)
	if name == AppDirs.macos.folder_name then return true end
	for _, former in ipairs(AppDirs.migration.former_macos) do
		if name == former then return true end
	end
	return false
end

--- Validates one logs-folder override and makes it a folder the application
--- owns: a folder whose last component is not the application folder name gets
--- that subfolder appended, so retention and the owner-only permission change
--- never reach a folder the user merely picked.
--- @param value string|nil Empty/nil clears the override.
--- @return string|nil normalized Absolute path with a trailing slash, or "".
--- @return string|nil error_detail
local function normalize_logs_dir_override(value)
	local normalized, err = normalize_config_dir_override(value, LOGS_DIR_KEY)
	if normalized == nil or normalized == "" then return normalized, err end
	local leaf = NativePath.basename(NativePath.without_trailing_separators(normalized))
	if not M.is_app_folder_name(leaf) then
		normalized = normalized .. AppDirs.macos.folder_name .. "/"
	end
	return normalized
end

--- Reads and parses one bootstrap file.
--- @param path string Absolute paths.toml path.
--- @return table|nil bootstrap Parsed table.
--- @return string status `ok`, `absent`, or `error`.
--- @return string|nil detail
--- @return string|nil raw Exact source bytes when status is `ok`.
local function read_bootstrap(path)
	-- The managed bootstrap lives in a folder the first save creates. The file
	-- adapter reports a missing folder as a missing path prefix, an error for a
	-- path that must exist; here it proves the file absent, so a first launch
	-- logs nothing. Every other failure is still logged as one.
	local failed_step = nil
	local raw, status, detail = FileSystem.read_with_status(path, function(step) failed_step = step end)
	if status == "error" and type(detail) == "string" and detail:find(MISSING_PREFIX, 1, true) == 1 then
		return nil, "absent"
	end
	if status == "error" then
		Logger.error(LOG, "Cannot read the path bootstrap '%s' (%s) — %s.",
			path, tostring(failed_step), tostring(detail))
	end
	if status ~= "ok" then return nil, status, detail end
	local parsed = TomlCodec.decode(raw)
	if not parsed then return nil, "error", "invalid paths.toml syntax" end
	if parsed[CONFIG_DIR_KEY] ~= nil then
		local expanded, expand_error = expand_legacy_home(parsed[CONFIG_DIR_KEY])
		if expanded == nil then return nil, "error", expand_error end
		local normalized, validation_error = normalize_config_dir_override(expanded)
		if normalized == nil then return nil, "error", validation_error end
		parsed[CONFIG_DIR_KEY] = normalized
	end
	if parsed[LOGS_DIR_KEY] ~= nil then
		local normalized, validation_error = normalize_logs_dir_override(parsed[LOGS_DIR_KEY])
		if normalized == nil then return nil, "error", validation_error end
		parsed[LOGS_DIR_KEY] = normalized ~= "" and normalized or nil
	end
	return parsed, "ok", nil, raw
end

--- Loads the primary bootstrap, falling back to the adjacent legacy file only
--- when a packaged launcher selected a different stable path.
--- @return table|nil bootstrap
--- @return string|nil source_path
--- @return string status
--- @return string|nil detail
--- @return table|nil target_snapshot Exact state of the primary write target.
local function load_bootstrap()
	local primary = paths_file()
	local parsed, status, detail, raw = read_bootstrap(primary)
	if status == "ok" then
		return parsed, primary, "ok", nil, { status = "ok", content = raw }
	end
	if status == "error" then return nil, primary, "error", detail end

	local legacy = legacy_paths_file()
	if _managed_paths_file and legacy ~= primary then
		parsed, status, detail = read_bootstrap(legacy)
		if status == "ok" then
			return parsed, legacy, "ok", nil, { status = "absent" }
		end
		if status == "error" then return nil, legacy, "error", detail end
	end
	return nil, nil, "absent", nil, { status = "absent" }
end

--- Returns the resolved config directory (with trailing slash).
--- Falls back to ~/.config/<app folder>/ when no override is set. Lazy-loads
--- paths.toml on first call so that modules requiring this before init() still
--- get the user-configured path.
--- @return string
local function config_dir()
	if _bootstrap == nil then
		local loaded, _, status, _, snapshot = load_bootstrap()
		_bootstrap = loaded or {}
		_bootstrap_status = status
		_bootstrap_snapshot = snapshot
	end
	local v = _bootstrap[CONFIG_DIR_KEY]
	if type(v) == "string" and v ~= "" then return v end
	return _default_config_dir or _base_dir or ""
end

--- Hands the resolved configuration directory to the log redactor, which masks
--- the names under it at write time; called whenever the resolution can move.
local function follow_config_dir_in_logs()
	Logger.follow_config_dir(config_dir())
end

--- Returns the resolved logs folder (with trailing slash): the LogsDirPath
--- override, or ~/Library/Logs/<app folder>/. Lazy-loads paths.toml like
--- config_dir(). Without a home folder the logger's early-boot fallback is the
--- only folder left.
--- @return string
local function logs_dir()
	config_dir()
	local v = _bootstrap[LOGS_DIR_KEY]
	if type(v) == "string" and v ~= "" then return v end
	return _default_logs_dir
end

--- Ensures a directory exists (idempotent), creating parents as needed.
--- Cached paths are rechecked in-process; creation prefers hs.fs over a shell fork.
--- @param path string Absolute path with trailing slash.
--- @return boolean ensured True only when the directory exists after the call.
local function ensure_dir(path)
	if not path or path == "" then return false end
	if _ensured_dirs[path] then
		local ok, attr = pcall(hs.fs.attributes, path)
		if ok and type(attr) == "table" and attr.mode == "directory" then return true end
		_ensured_dirs[path] = nil
	end

	-- hs.fs.mkdir creates a single level only, so walk the ancestors first to
	-- reproduce "mkdir -p" without leaving the process.
	local made = false
	if hs.fs and type(hs.fs.mkdir) == "function" then
		made = true
		local current = NativePath.is_rooted(path) and path:sub(1, 1) or ""
		for _, segment in ipairs(NativePath.components(path)) do
			current = current .. segment .. "/"
			local ok_attr, attr = pcall(hs.fs.attributes, current)
			if not (ok_attr and attr) then
				-- hs.fs.mkdir follows LuaFileSystem semantics: it RETURNS nil plus an
				-- error and does not raise, so the pcall status alone reports success
				-- for a create that never happened.
				local ok_mk, created = pcall(hs.fs.mkdir, current)
				if not ok_mk or not created then
					made = false
					break
				end
			end
		end
	end

	-- Only fall back to the subprocess when the filesystem API is unavailable or
	-- refused the create; the shell path stays correct but is no longer the norm.
	if not made then
		pcall(hs.execute, "mkdir -p " .. text_utils.shell_quote(path))
	end

	-- Memoise only a directory that now genuinely exists. A refused create is
	-- usually transient (volume still mounting, TCC access not yet granted), and
	-- remembering the failure would skip every later attempt — leaving the config
	-- directory missing for the whole session while every save silently no-ops.
	local ok_final, final_attr = pcall(hs.fs.attributes, path)
	if ok_final and type(final_attr) == "table" and final_attr.mode == "directory" then
		_ensured_dirs[path] = true
		return true
	else
		Logger.warn(LOG, "Could not create '%s' — not memoised, will retry on next use.", path)
		return false
	end
end

--- Serializes the bootstrap table to TOML.
--- The header mirrors the AutoHotkey driver's paths.toml so the two driver
--- bootstrap files stay visually identical, and is intentionally English — this
--- file is developer-facing (gitignored, manually edited when relocating the
--- config dir), not user-facing.
--- @return string
local function serialize_toml()
	local default_dir = _default_config_dir ~= "" and _default_config_dir
		or ("~/" .. AppDirs.config.macos_relative .. "/")
	local lines = { "# Custom paths — auto-generated by ErgoptiPlus." }
	lines[#lines + 1] = "# Edit this file to point to your personal configuration folder."
	lines[#lines + 1] = string.format(
		"# If absent or commented out, files are looked up in: %s",
		default_dir
	)
	lines[#lines + 1] = ""
	local v = _bootstrap[CONFIG_DIR_KEY]
	if type(v) == "string" and v ~= "" then
		lines[#lines + 1] = string.format('%s = %s', CONFIG_DIR_KEY, TomlCodec.encode_value(v))
	else
		lines[#lines + 1] = string.format('# %s = "%s"', CONFIG_DIR_KEY, default_dir)
	end
	lines[#lines + 1] = ""
	local default_logs = _default_logs_dir
	lines[#lines + 1] = string.format(
		"# Logs folder. If absent or commented out, logs are written to: %s", default_logs)
	local logs = _bootstrap[LOGS_DIR_KEY]
	if type(logs) == "string" and logs ~= "" then
		lines[#lines + 1] = string.format('%s = %s', LOGS_DIR_KEY, TomlCodec.encode_value(logs))
	else
		lines[#lines + 1] = string.format('# %s = "%s"', LOGS_DIR_KEY, default_logs)
	end
	lines[#lines + 1] = ""
	return table.concat(lines, "\n")
end

--- Replaces one file atomically on macOS. The Windows branch exists solely for
--- the portable Lua suite, whose CRT cannot rename over an existing target; it
--- keeps a rollback copy so even that fallback preserves the old file on error.
--- @param temporary string Complete sibling temporary file.
--- @param target string Final paths.toml file.
--- @return boolean replaced
--- @return string|nil err
local function replace_file(temporary, target)
	local ok_rename, renamed, rename_err = pcall(os.rename, temporary, target)
	if ok_rename and renamed then return true end
	local first_err = ok_rename and rename_err or renamed

	if package.config:sub(1, 1) ~= "\\" then
		return false, tostring(first_err or "rename failed")
	end

	local backup = target .. ".bak"
	pcall(os.remove, backup)
	local old_moved = os.rename(target, backup)
	local new_moved, new_err = os.rename(temporary, target)
	if new_moved then
		if old_moved then pcall(os.remove, backup) end
		return true
	end
	if old_moved then pcall(os.rename, backup, target) end
	return false, tostring(new_err or first_err or "rename failed")
end

--- Persists the current _bootstrap table to disk as TOML.
--- @return boolean saved True only after write, close, and atomic publish.
--- @return string|nil err Concrete I/O reason on failure.
local function save_bootstrap()
	local content = serialize_toml()
	local target = paths_file()
	local replaced = false
	local write_error = nil
	if type(_bootstrap_snapshot) ~= "table" then
		return false, "paths.toml source snapshot is unavailable"
	end
	if _bootstrap_snapshot.status == "absent" then
		local created, create_status, create_detail = FileSystem.create_if_absent(target, content)
		replaced = created == true
		if create_status == "exists" then
			return false, "paths.toml appeared concurrently"
		end
		write_error = create_detail or "create-only publication failed"
	else
		replaced, write_error = FileSystem.write_if_unchanged(
			target,
			content,
			_bootstrap_snapshot
		)
	end
	if not replaced then
		Logger.error(LOG, "Cannot publish paths file '%s'.", target)
		return false, write_error or "atomic write failed"
	end

	_bootstrap_status = "ok"
	_bootstrap_snapshot = { status = "ok", content = content }
	Logger.info(LOG, "Paths saved to '%s'.", target)
	return true
end

--- Adopts a target that demonstrably diverged from the snapshot used by the
--- refused transaction. An ordinary I/O failure against unchanged bytes keeps
--- the caller's in-memory rollback instead of fabricating a concurrent edit.
--- @return boolean adopted
local function adopt_changed_bootstrap_target()
	local expected = _bootstrap_snapshot
	if type(expected) ~= "table" then return false end
	local parsed, status, _, raw = read_bootstrap(paths_file())
	if status ~= "ok" and status ~= "absent" then return false end
	local changed = status ~= expected.status
		or (status == "ok" and raw ~= expected.content)
	if not changed then return false end
	if status == "ok" then
		_bootstrap = parsed
		_bootstrap_status = "ok"
		_bootstrap_snapshot = { status = "ok", content = raw }
	else
		_bootstrap = {}
		_bootstrap_status = "absent"
		_bootstrap_snapshot = { status = "absent" }
	end
	follow_config_dir_in_logs()
	return true
end





-- ==================================
-- ==================================
-- ======= 3/ Derived paths =========






--- Absolute path for a SHARED personal file at the root of config_dir(), readable
--- by either driver (hotstrings TOML, personal info).
--- @param filename string Bare filename (e.g. "personal_hotstrings.toml").
--- @return string
local function file_in_config(filename)
	return NativePath.with_trailing_separator(config_dir()) .. filename
end

--- Absolute path for a HS-specific file under the ``hammerspoon/`` subfolder of
--- config_dir(). Used for files whose semantics differ from the AHK side
--- (config.toml with macOS bundle IDs, the Mac-only remap config…). The subfolder
--- is auto-created on first call so callers need not guard ENOENT.
--- @param filename string Bare filename inside the hammerspoon/ folder.
--- @return string
--- @return boolean ensured Whether the subfolder exists after the call.
local function file_in_driver_subdir(filename)
	local sub = NativePath.with_trailing_separator(config_dir()) .. "hammerspoon/"
	local ensured = ensure_dir(sub)
	return sub .. filename, ensured
end

--- Absolute path to the user's personal hotstrings folder, auto-created on first
--- access so callers need not guard ENOENT.
--- @return string Absolute path with trailing slash.
--- @return boolean settled Whether the folder and its baseline file both exist.
local function personal_hotstrings_dir()
	local p = NativePath.with_trailing_separator(config_dir()) .. AppDirs.config.hotstrings_dir .. "/"
	local settled = ensure_dir(p)
	-- Bootstrap an empty personal_hotstrings.toml on first use so the user always
	-- has a file to open rather than a confusing ENOENT.
	local toml_path = p .. AppDirs.config.personal_hotstrings_file
	local _, read_status = FileSystem.read_with_status(toml_path)
	if read_status == "absent" then
		local _, create_status = FileSystem.create_if_absent(toml_path, "")
		if create_status ~= "created" and create_status ~= "exists" then
			settled = false
			Logger.error(LOG, "Personal hotstrings baseline did not commit.")
		end
	elseif read_status ~= "ok" then
		settled = false
		Logger.error(LOG, "Personal hotstrings path could not be read; baseline creation refused "
			.. "(failure content withheld).")
	end
	return p, settled
end

--- Answers one get() key from the table of the current configuration
--- directory, resolving it on first use. An unsettled resolution (a folder not
--- created yet, an unreadable baseline) is retried at the next call.
--- @param key string get() key.
--- @param resolve function Returns the path and whether it is settled.
--- @return string path
local function resolve_cached(key, resolve)
	local dir = config_dir()
	if _resolved_dir ~= dir then _resolved_dir, _resolved = dir, {} end
	local cached = _resolved[key]
	if cached ~= nil then return cached end
	local path, settled = resolve()
	if settled == true then _resolved[key] = path end
	return path
end





-- =============================
-- =============================
-- ======= 4/ Public API =======
-- =============================
-- =============================






--- Initializes the module with the driver base directory.
--- @param base_dir string Absolute path to the driver directory (trailing slash).
function M.init(base_dir)
	Logger.start(LOG, "Initializing config paths…")
	if type(base_dir) ~= "string" or base_dir == "" then
		Logger.error(LOG, "M.init(): base_dir must be a non-empty string — module non-functional.")
		return false
	end
	if _initialized then
		Logger.warn(LOG, "M.init() called more than once — ignoring duplicate call.")
		return false
	end
	_base_dir = base_dir
	ensure_dir(_base_dir)
	if _managed_paths_file then
		ensure_dir(NativePath.directory_prefix(paths_file()) or "")
	end

	-- Read paths.toml, migrating an adjacent legacy override when present, or
	-- creating a commented template when neither location exists.
	local loaded, source_path, load_status, load_detail, source_snapshot = load_bootstrap()
	if load_status == "error" then
		_bootstrap = {}
		_bootstrap_status = "error"
		_bootstrap_snapshot = nil
		Logger.error(LOG, "paths.toml is unreadable or malformed; default publication refused (%s).",
			tostring(load_detail))
		return false
	elseif load_status == "absent" then
		Logger.info(LOG, "paths.toml not found — generating with defaults at '%s'.", paths_file())
		_bootstrap = {}
		local initial_content = serialize_toml()
		local _, create_status, create_detail = FileSystem.create_if_absent(paths_file(), initial_content)
		if create_status == "exists" then
			loaded, _, load_status, load_detail, source_snapshot = load_bootstrap()
			if load_status ~= "ok" then
				Logger.error(LOG, "Concurrent paths.toml publication could not be loaded (%s).",
					tostring(load_detail))
				return false
			end
			_bootstrap = loaded
			_bootstrap_snapshot = source_snapshot
		elseif create_status ~= "created" then
			Logger.error(LOG, "paths.toml default publication failed (%s).", tostring(create_detail))
			return false
		else
			_bootstrap_snapshot = { status = "ok", content = initial_content }
		end
		_bootstrap_status = "ok"
	else
		_bootstrap = loaded
		_bootstrap_status = "ok"
		_bootstrap_snapshot = source_snapshot
		if source_path ~= paths_file() then
			Logger.info(LOG, "Migrating paths from '%s' to '%s'.", source_path, paths_file())
			local migrated_content = serialize_toml()
			local _, create_status, create_detail = FileSystem.create_if_absent(
				paths_file(),
				migrated_content
			)
			if create_status == "exists" then
				local concurrent, concurrent_source, concurrent_status, concurrent_detail,
					concurrent_snapshot = load_bootstrap()
				if concurrent_status ~= "ok" then
					Logger.error(LOG, "Concurrent paths.toml migration target could not be loaded (%s).",
						tostring(concurrent_detail))
					return false
				end
				_bootstrap = concurrent
				_bootstrap_snapshot = concurrent_snapshot
			elseif create_status ~= "created" then
				Logger.error(LOG, "paths.toml migration failed (%s).", tostring(create_detail))
				return false
			else
				_bootstrap_snapshot = { status = "ok", content = migrated_content }
			end
		elseif is_home_relative(TomlCodec.decode(source_snapshot.content)[CONFIG_DIR_KEY]) then
			-- Persist the expansion once so the file shows the folder actually used.
			local saved, save_err = save_bootstrap()
			if saved then
				Logger.info(LOG, "Expanded the legacy ~ ConfigDirPath to '%s'.", config_dir())
			else
				Logger.warn(LOG, "Legacy ~ ConfigDirPath expanded for this session only; "
					.. "rewriting '%s' failed (%s).", source_path, tostring(save_err))
			end
		else
			Logger.debug(LOG, "Paths loaded from '%s'.", source_path)
		end
	end

	-- Only create the default fallback directory when no custom path is
	-- configured; otherwise the user ends up with an unwanted
	-- ~/.config/<app folder>/ on every reload.
	local resolved = config_dir()
	if resolved == _default_config_dir and not ensure_dir(_default_config_dir) then
		Logger.error(LOG, "The default configuration directory is unavailable; initialization refused.")
		return false
	end
	_initialized = true
	follow_config_dir_in_logs()
	Logger.success(LOG, "Config paths initialized (base: '%s', config: '%s').", base_dir, resolved)
	return true
end

--- True when M.init() has already run.
--- @return boolean
function M.is_initialized()
	return _initialized
end

-- The Hammerspoon-specific files under <config_dir>/hammerspoon/, by get() key.
local DRIVER_SUBDIR_FILES = {
	ConfigTomlPath           = "config.toml",
	TapHoldConfigPath        = "tap_hold.toml",
	MlxActiveModelPath       = "mlx_active_model.txt",
	PersonalShortcutsLuaPath = "personal_shortcuts.lua",
}

--- Resolves a well-known personal file by name.
--- @param key string One of: "PersonalTomlPath", "PersonalInfoTomlPath",
---   "HotstringsDirPath", "PersonalHotstringsDir", "ConfigTomlPath",
---   "TapHoldConfigPath", "MlxActiveModelPath", "PersonalShortcutsLuaPath".
--- @return string The resolved absolute path, or "" for an unknown key.
function M.get(key)
	-- Shared at the root of config_dir (both drivers may read these):
	if key == "PersonalTomlPath"      then return M.get("PersonalHotstringsDir") .. AppDirs.config.personal_hotstrings_file end
	if key == "PersonalInfoTomlPath"  then return file_in_config("personal_info.toml")                    end
	if key == "HotstringsDirPath"     then return config_dir()                                            end
	if key == "PersonalHotstringsDir" then return resolve_cached(key, personal_hotstrings_dir)            end
	-- Hammerspoon-specific (under <config_dir>/hammerspoon/):
	local filename = DRIVER_SUBDIR_FILES[key]
	if filename then
		return resolve_cached(key, function() return file_in_driver_subdir(filename) end)
	end
	return ""
end

--- Current config directory (with trailing slash).
--- @return string
function M.get_config_dir()
	return config_dir()
end

--- Whether a raw ConfigDirPath value keeps the default configuration folder of
--- `home`: absent or empty, or a value that the paths.toml reader resolves to
--- that very folder (a home-relative spelling is expanded, a trailing slash is
--- added), which is the redundant override set_paths clears and the onboarding
--- wizard never writes. A value that names any other folder, the previous
--- defaults (the config folder of the old support root, ~/.config of the old name) included, is a custom one, and
--- so is a value the reader refuses (relative, NUL, not a string): the legacy
--- folder migration leaves such a user's folders untouched.
--- @param value any Raw ConfigDirPath value of paths.toml (nil when absent).
--- @param home string Absolute home folder, without a trailing slash.
--- @return boolean kept_default
function M.config_override_is_default(value, home)
	if value == nil or value == "" then return true end
	local expanded = expand_legacy_home(value, home)
	if expanded == nil then return false end
	local normalized = normalize_config_dir_override(expanded)
	if normalized == nil then return false end
	return normalized == (home:gsub("/+$", "")) .. "/" .. AppDirs.config.macos_relative .. "/"
end

--- The OS-default config directory (with trailing slash). Used by the onboarding
--- wizard to pre-fill the form and to detect "user kept the default", so a
--- redundant override is not written to paths.toml.
--- @return string
function M.get_default_config_dir()
	return _default_config_dir or _base_dir or ""
end

--- The configured logs folder (with trailing slash): LogsDirPath, or the OS
--- default. The logger is pointed at it once at boot; consumers ask the logger.
--- @return string
function M.get_logs_dir()
	return logs_dir()
end

--- The OS-default logs folder (with trailing slash), shown by the path editor.
--- @return string
function M.get_default_logs_dir()
	return _default_logs_dir
end

--- Persists the configuration and logs folders to paths.toml in one
--- publication. THE single writer.
---
--- Whether to reload afterwards is the caller's decision and the only real
--- difference between the two writers this replaces: the path editor reloads so
--- every module picks up the new location, while the onboarding wizard must NOT
--- — it writes config.toml right after and reloads once at the end, and a reload
--- here would restart the script mid-wizard and lose the remaining answers. On
--- this driver a new logs folder always needs that reload: the native logger
--- worker refuses a folder change inside a running session.
--- @param new_config_dir string|nil Absolute path (trailing slash optional), ""
---   for the OS default, or nil to keep the stored value.
--- @param new_logs_dir string|nil Same convention for LogsDirPath.
--- @return boolean changed True when a resolved folder actually moved.
--- @return string|nil error_message Validation or publication failure.
function M.set_paths(new_config_dir, new_logs_dir)
	if _bootstrap_status == "error" then
		return false, "paths.toml is unreadable or malformed"
	end
	local config_value, logs_value
	if new_config_dir ~= nil then
		local normalized, validation_error = normalize_config_dir_override(new_config_dir)
		if normalized == nil then return false, validation_error end
		config_value = normalized
	end
	if new_logs_dir ~= nil then
		local normalized, validation_error = normalize_logs_dir_override(new_logs_dir)
		if normalized == nil then return false, validation_error end
		logs_value = normalized
	end
	-- A logs override is created before anything changes: the native worker
	-- refuses a folder it cannot open and the start then stops, so a folder
	-- stored without existing would keep the application from booting until
	-- paths.toml is edited by hand.
	if logs_value ~= nil and logs_value ~= "" and logs_value ~= (_default_logs_dir or "")
		and not ensure_dir(logs_value) then
		return false, string.format("could not create logs directory '%s'", logs_value)
	end

	local old_dir, old_logs = config_dir(), logs_dir()
	local old_config_override = _bootstrap[CONFIG_DIR_KEY]
	local old_logs_override = _bootstrap[LOGS_DIR_KEY]
	-- An empty path or one equal to the default clears the override, so
	-- paths.toml keeps a commented-out template and a future reload follows the
	-- OS default.
	if config_value ~= nil then
		if config_value == "" or config_value == (_default_config_dir or "") then
			_bootstrap[CONFIG_DIR_KEY] = nil
		else
			if not ensure_dir(config_value) then
				return false, string.format("could not create config directory '%s'", config_value)
			end
			_bootstrap[CONFIG_DIR_KEY] = config_value
		end
	end
	if logs_value ~= nil then
		if logs_value == "" or logs_value == (_default_logs_dir or "") then
			_bootstrap[LOGS_DIR_KEY] = nil
		else
			_bootstrap[LOGS_DIR_KEY] = logs_value
		end
	end
	local saved, save_err = save_bootstrap()
	if not saved then
		_bootstrap[CONFIG_DIR_KEY] = old_config_override
		_bootstrap[LOGS_DIR_KEY] = old_logs_override
		adopt_changed_bootstrap_target()
		return false, save_err
	end
	follow_config_dir_in_logs()
	if config_dir() ~= old_dir then
		-- A folder on a network share slows typing: say so as soon as it is chosen.
		require("settings.engine.folder_locality").check(config_dir())
	end
	if logs_dir() ~= old_logs then
		Logger.info(LOG, "Logs folder set to '%s'; it takes effect at the next reload.", logs_dir())
	end
	return config_dir() ~= old_dir or logs_dir() ~= old_logs
end

--- Persists a new config directory to paths.toml, keeping LogsDirPath.
--- @param new_dir string|nil Absolute path (trailing slash optional), or "" / nil
---                           to mean "use the OS default".
--- @return boolean changed True when the stored value actually moved.
--- @return string|nil error_message Validation or publication failure.
function M.set_config_dir(new_dir)
	return M.set_paths(new_dir == nil and "" or new_dir, nil)
end

--- Metrics store directory of a configuration directory. The single rule shared
--- by the keystats (where keystrokes are written) and the onboarding consent
--- text (where the user is told they will be written).
--- @param dir string|nil Configuration directory; nil means the current one.
--- @return string <dir>/metrics, without trailing slash.
function M.metrics_dir(dir)
	if dir == nil then dir = config_dir() end
	if type(dir) ~= "string" or dir == "" then
		error("config_paths.metrics_dir: a configuration directory is required", 2)
	end
	return NativePath.with_trailing_separator(dir) .. "metrics"
end

--- Persistent cache folder of the keystats SQLite mirror. The mirror lived in
--- TMPDIR, which macOS empties at every reboot, so each reboot rebuilt it from
--- the whole durable ledger (field ledger L64); the user's Caches folder
--- survives a reboot and, like TMPDIR, is never synced nor shown in the
--- metrics folder. HOME is read at each call so an owned test home applies.
--- @return string ~/Library/Caches/<app folder>/metrics, without trailing slash.
function M.metrics_cache_dir()
	return M.cache_dir() .. "/metrics"
end

--- The user's Caches folder of the app, which macOS may purge at any time:
--- everything kept there is rebuilt on demand. HOME is read at each call so an
--- owned test home applies.
--- @return string ~/Library/Caches/<app folder>, without trailing slash.
function M.cache_dir()
	local home = os.getenv("HOME")
	if type(home) ~= "string" or home:sub(1, 1) ~= "/" then
		error("config_paths.cache_dir: an absolute HOME is required", 2)
	end
	return NativePath.with_trailing_separator(home) .. AppDirs.macos.cache_relative
end

--- Ensures a directory exists. Exposed because the path editor creates the
--- directory the user typed before it is stored.
--- @param path string Absolute path with trailing slash.
function M.ensure_dir(path)
	return ensure_dir(path)
end

return M
