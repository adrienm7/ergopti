--- core/fs/engine/file_watchers.lua

--- ==============================================================================
--- MODULE: Auto-Reload File Watchers (Linux)
--- DESCRIPTION:
--- Inotify-based file watchers for the Linux daemon. Mirrors the macOS
--- core/fs/engine/file_watchers.lua contract: watches hotstring TOML files and project
--- .lua files, debounces rapid successive saves into a single reload callback.
---
--- When luv (libuv Lua binding) is available, uses luv.new_fs_event() which
--- wraps inotify(7) — callbacks fire within the existing luv event loop with
--- zero polling overhead. When luv is absent (pump fallback mode), falls back
--- to mtime polling via posix.stat(), driven by M.pump() from the daemon's
--- onPeriodic callback (250 ms interval).
---
--- FEATURES & RATIONALE:
--- 1. Dual backend: luv fs_event (inotify) when luv is present; mtime polling
---    via posix.stat() otherwise. Both paths share the same debounce timer
---    and callback contract.
--- 2. Debounced reload: rapid successive saves collapse into a single reload
---    via a 500 ms timer (matches macOS core/fs/engine/file_watchers.lua).
--- 3. Directory + per-file coverage: a directory-level watcher catches file
---    creation/deletion; per-file watchers catch in-place edits that some
---    filesystems may not propagate to the directory notification.
--- 4. Recursive personal-dir scan: watch_personal_dir recurses into sub-folders
---    and arms per-file watchers for each .toml (same guard depth as macOS).
--- 5. GC-safe: luv handles are pinned in a local table; M.stop() closes every
---    handle and clears the table.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")
local TextUtils = require("core.text.engine.utils_core")

local Logger = require("core.logger.engine.shim")
local Monotonic = require("core.logger.engine.monotonic")
local reload_gate = require("core.lifecycle.engine.reload.gate")
local FileSystem = require("core.fs.adapters.file_system")
local NativeDirectory = require("core.fs.engine.native_directory")
local SourceTree = require("core.fs.engine.source_tree")
local RuntimeLog = require("diagnostics.engine.runtime_log")
local Shell = require("core.process.adapters.shell_runner")
local NativePath = require("core.fs.engine.native_path")
local SystemCommands = require("core.process.engine.system_commands")
local LOG = "file_watchers"


-- =========================================
-- =========================================
-- ======= 1/ Capability Detection =========
-- =========================================
-- =========================================

--- Loads a native binding this machine may not have.
--- @param name string
--- @return table|nil module
local function optional(name)
	local found, module = pcall(require, name)
	return found and module or nil
end

local luv, posix = optional("luv"), optional("posix")

-- Hard cap on recursive personal-directory scan depth (matches macOS).
local SCAN_MAX_DEPTH = 16

-- Filesystem event flags for luv.fs_event_start (libuv inotify wrapper).
-- When luv is unavailable these are nil; the pump mode ignores them.
local FS_EVENT_FLAGS = {}
if luv and luv.constants then
	FS_EVENT_FLAGS.watch_entry = luv.constants.FS_EVENT_WATCH_ENTRY or 1
	-- FS_EVENT_STAT (0x2) polls; FS_EVENT_RECURSIVE (0x4) is Linux 5.10+.
	-- We use WATCH_ENTRY only — per-directory watchers give us everything.
end


-- =========================================
-- =========================================
-- ======= 2/ Internal State ===============
-- =========================================
-- =========================================

-- All active luv fs_event handles outside the personal folder.
local _luv_handles = {}
-- Every entry whose native handle libuv has not confirmed closed yet, as a set.
local _retiring = {}

-- Pump-mode entries: { path = string, last_mtime = number|nil }
local _pump_entries = {}

-- Personal coverage is an independent owner even when another root overlaps it.
local _personal_root, _personal_dirty, _personal_retry_at
local _personal_file
-- Identities, never counted: the session a watch belongs to, and the last event
-- that makes a reading of the tree obsolete.
local _personal_epoch, _personal_revision
local _personal_entries = {}
local _personal_anchor, _personal_rebind
-- Last refusal text and next identity check of the selected file (see section 8).
local _personal_last_refusal, _personal_verify_at
-- How often the selected file's path is resolved again, in milliseconds.
local _PERSONAL_VERIFY_MS = 1000
local _reconcile_personal
local _personal_metadata
local _verify_personal_file

-- Callback invoked on debounced change detection.
local _on_reload = nil

-- Wall-clock source (milliseconds) for the debounce deadline. Injectable via
-- M.start for tests; defaults to the monotonic clock. Deliberately not the CPU
-- clock: on Linux that barely advances in an I/O-bound daemon, so a deadline
-- derived from it never lines up with real elapsed time.
local _now_ms = Monotonic.now_ms

-- Whether the keyboard is quiet. The identity check, the coverage retry and the
-- mtime poll stat the configuration folder from the daemon's tick, which shares
-- its thread with the keyboard: on a network share each stat held the next key
-- for a round trip. They wait for a pause; a reload already due still runs.
local function _default_input_quiet()
	return require("core.events.input_activity").config_folder_quiet()
end
local _input_quiet = _default_input_quiet

-- Debounce deadline: monotonic wall-clock time (ms) after which the reload
-- fires. Set by _schedule_reload(); cleared after the callback fires.
local _reload_deadline = nil

-- Debounce window in seconds.
local _debounce_sec = 0.5

-- Absolute path of the driver source tree (opts.base_dir); used to probe whether
-- a git operation is currently rewriting it.
local _base_dir = nil

-- Developer run only (core/lifecycle/engine/dev_source.lua): the source trees whose saved .lua
-- edits call _on_source_change, a daemon restart, instead of _on_reload, which
-- re-reads the hotstrings and cannot load new code.
local _source_dirs = {}
local _on_source_change = nil

-- Adaptive-settle burst state: distinct source paths changed since the current
-- burst began, and the epoch (ms) of the last change. A BULK write (git pull,
-- OneDrive / Dropbox sync, rsync, mass save — many files) is held until activity
-- has been quiet for the shared bulk-settle window, so the daemon never re-scans
-- a half-written TOML; a lone edit still reloads after the short edit window.
local _burst_paths, _burst_count
local _last_change_ms

local function _forget_burst() _burst_paths, _burst_count = {}, 0 end
_forget_burst()

-- The current Git hold episode, advanced by reload_gate.step_git_hold. A live
-- marker holds the reload for as long as it exists: a stale index.lock is
-- reported once after reload_gate.GIT_HOLD_REPORT_SEC, never reloaded through,
-- because reloading mid-rebase re-scans a half-updated tree.
local _git_hold = {}


-- =========================================
-- =========================================
-- ======= 3/ File-system Helpers ==========
-- =========================================
-- =========================================

--- Removes directory separators without changing Linux filename identity.
--- Case and backslashes are literal; an all-slash path still names the root.
--- @param path string Directory path.
--- @return string path without trailing separators, or the filesystem root.
local function _directory_path(path)
	local normalized = path:gsub("/+$", "")
	return normalized == "" and "/" or normalized
end

--- Recognizes regular files as luv and GNU stat name them.
--- @param attributes table|nil
--- @return boolean|nil
local function _personal_regular_file(attributes)
	local kind = attributes and attributes.kind
	return kind == "file" or kind == "regular file" or kind == "regular empty file"
end

--- What a short program prints, nothing when it could not run.
--- @param command string
--- @return string
local function _answer_of(command)
	local started, pipe = pcall(io.popen, command .. " 2>/dev/null")
	if not started or not pipe then return "" end
	local answer = pipe:read("*a")
	pipe:close()
	return answer
end

--- Returns the mtime of a path as a number (epoch seconds), or nil on error.
--- Uses a complete posix timespec when available, otherwise GNU date.
--- @param path string Absolute or relative path.
--- @return number|nil mtime in seconds, or nil.
local function _mtime(path)
	if posix and posix.stat then
		local ok, st = pcall(posix.stat, path)
		-- Scalar receipts on luaposix builds contain only whole seconds.
		-- A missing nanosecond field cannot certify subsecond precision either.
		if ok and type(st) == "table" and type(st.mtime) == "table" then
			local seconds, nanoseconds = tonumber(st.mtime.sec), tonumber(st.mtime.nsec)
			if seconds and nanoseconds then return seconds + nanoseconds * 1e-9 end
		end
	end
	-- Fallback: date -r (GNU date), which reports fractional seconds via %N.
	-- `stat -c %Y` only has whole-second resolution, so two writes within the
	-- same wall-clock second are indistinguishable and a real edit can be
	-- missed entirely (file-watcher-mtime-subsecond-collision).
	return tonumber(_answer_of(SystemCommands.path("date") .. " -r " .. TextUtils.shell_quote(path) .. " +%s.%N"))
end

--- Lists directory entries: with luaposix, then libuv (no shell spawn either),
--- then ls. A folder that cannot be read has none.
--- @param dir string Directory path.
--- @return table List of entry names.
local function _list_dir(dir)
	if posix and posix.dir then
		local ok, entries = pcall(posix.dir, dir)
		if ok and type(entries) == "table" then return entries end
	end
	if luv and luv.fs_opendir then return NativeDirectory.visible_names(dir) end
	local entries = {}
	for name in _answer_of(SystemCommands.path("ls") .. " -1 " .. TextUtils.shell_quote(dir)):gmatch("[^\n]+") do table.insert(entries, name) end
	return entries
end

--- Checks if a path is a directory: through libuv, luaposix, or `test -d` in a
--- process of its own.
--- @param path string
--- @param nofollow boolean|nil Refuse a symbolic link to a directory.
--- @return boolean
local function _is_dir(path, nofollow)
	local read
	if luv then if nofollow then read = luv.fs_lstat else read = luv.fs_stat end end
	if read then
		local ok, stat = pcall(read, path)
		return ok and type(stat) == "table" and stat.type == "directory"
	end
	if posix and posix.stat then
		local ok, stat = pcall(posix.stat, path)
		local kind = ok and stat and (stat.type or stat.mode)
		if kind then return kind == "directory" end
	end
	local quoted = TextUtils.shell_quote(path)
	local link_guard = nofollow and (" && test ! -L " .. quoted) or ""
	return _answer_of("test -d " .. quoted .. link_guard .. " && echo directory") ~= ""
end


-- =========================================
-- =========================================
-- ======= 4/ Debounced Reload =============
-- =========================================
-- =========================================

--- Schedules a debounced reload. Safe to call many times in rapid succession —
--- only the final call within the debounce window fires. The reload is
--- executed in M.pump() after the deadline passes (luv mode includes a timer
--- fallback that calls pump via a fast poll).
--- @param reason string Human-readable reason logged at debug level.
--- @param paths table Changed absolute paths.
local function _schedule_reload(reason, paths)
	Logger.debug(LOG, "Change detected (%s) — settle armed (%.1fs).", reason, _debounce_sec)
	for _, path in ipairs(paths) do
		if not _burst_paths[path] then
			_burst_paths[path] = true
			_burst_count = _burst_count + 1
		end
	end
	_last_change_ms = _now_ms()
	_reload_deadline = _now_ms() + _debounce_sec * 1000
end

--- Whether a settled burst holds a saved .lua file of a developer source tree.
--- Test folders are excluded: their edits change nothing the daemon runs.
--- @param paths table Set of changed absolute paths.
--- @return boolean
local function _burst_has_source(paths)
	for path in pairs(paths) do
		if path:match("%.lua$") and not path:find("/tests/") then
			for _, root in ipairs(_source_dirs) do
				if path:sub(1, #root + 1) == root .. "/" then return true end
			end
		end
	end
	return false
end

--- Fires the reload callback if the deadline has passed AND the working tree has
--- settled. Called from M.pump().
local function _check_deadline()
	if not _reload_deadline then return end
	if _now_ms() < _reload_deadline then return end

	-- Deadline reached, but hold the reload while the tree is still being written
	-- FROM ANY SOURCE, so the daemon never re-scans a half-written config. Two
	-- signals shared with the macOS driver through reload_gate: quiescence for a
	-- bulk write of many files, and the precise git index.lock guard. (The Linux
	-- reload is an in-process TOML re-scan, so this prevents loading a partial file
	-- rather than a crash — macos-reload-during-git-pull.)
	local now_ms = _now_ms()
	local elapsed_sec = (now_ms - _last_change_ms) / 1000
	if not reload_gate.is_settled(elapsed_sec, _burst_count) then
		Logger.debug(LOG, "Reload held (filesystem settling) — re-polling.")
		_reload_deadline = now_ms + _debounce_sec * 1000
		return
	end
	local busy = reload_gate.git_operation_in_progress(FileSystem, _base_dir)
	local event, held_sec = reload_gate.step_git_hold(_git_hold, busy, now_ms / 1000)
	if event ~= "clear" then
		reload_gate.log_git_hold(Logger, LOG, event, held_sec, tostring(_base_dir))
		-- Git may have written the last files just before it released the lock.
		if event == "end" then _last_change_ms = now_ms end
		_reload_deadline = now_ms + _debounce_sec * 1000
		return
	end

	if _personal_dirty then
		_reconcile_personal()
		-- Coverage is observational: refusal never withholds an accepted source
		-- burst. Actual activity while staging still extends the shared settle,
		-- and a stop made meanwhile leaves nothing to reload.
		if not _reload_deadline or _now_ms() < _reload_deadline then return end
	end
	_reload_deadline = nil
	-- Name what changed. The paths were gathered for the settle heuristic and then
	-- thrown away, so a reload in the log could never be traced back to a file.
	local changed = RuntimeLog.describe_paths(_burst_paths)
	local source_edit = _on_source_change ~= nil and _burst_has_source(_burst_paths)
	_forget_burst()
	if source_edit then
		Logger.info(LOG, "Debounced source reload firing (%s).", changed)
		local ok, err = pcall(_on_source_change)
		if not ok then Logger.error(LOG, "on_source_change callback raised: %s", tostring(err)) end
		return
	end
	Logger.info(LOG, "Debounced reload firing (%s).", changed)
	if _on_reload then
		local ok, err = pcall(_on_reload)
		if not ok then Logger.error(LOG, "on_reload callback raised: %s", tostring(err)) end
	end
end


-- =========================================
-- =========================================
-- ======= 5/ File Filter ==================
-- =========================================
-- =========================================

--- Returns true when a filename matches the TOML watch filter.
--- @param fname string File basename.
--- @return boolean
local function _is_toml(fname)
	return fname:match("%.toml$") ~= nil
end

--- Returns the Lua watch filter of a directory's files.
--- @param dir string Absolute path.
--- @return function accept function(fname) → bool
local function _lua_of(dir)
	return function(fname)
		local path = dir .. "/" .. fname
		-- Ignore temporary / system paths.
		if path:find("^/tmp/") or path:find("^/dev/") then return false end
		if path:find("hs_hf_token_") or path:find("hs_hf_login_") then return false end
		return path:match("%.lua$") ~= nil
	end
end


-- =========================================
-- =========================================
-- ======= 6/ Luv Backend (inotify) ========
-- =========================================
-- =========================================

--- Asks libuv to close an entry's handle, once. The entry stays owned until the
--- native close callback confirms it; a refused close is asked again later.
--- @param entry table { path, label, handle, stop, close, started, must_stop }
local function _retire(entry)
	entry.active, entry.staging = nil, nil
	if not entry.handle or entry.close_requested then return end
	_retiring[entry] = true
	if entry.started and not entry.stopped then
		local called, status, detail = pcall(entry.stop, entry.handle)
		entry.stopped = called and status ~= nil and status ~= false
		-- Closing also ends a source watch whose stop was refused.
		if entry.must_stop and not entry.stopped then
			Logger.warn(LOG, "%s watcher stop remains owned for '%s': %s.", entry.label, entry.path, tostring(called and detail or status))
			return
		end
	end
	entry.close_requested = true
	local called, status, detail = pcall(entry.close, entry.handle, function() _retiring[entry] = nil end)
	if _retiring[entry] and (not called or status == false or detail ~= nil) then
		entry.close_requested = nil
		Logger.warn(LOG, "%s watcher close remains owned for '%s': %s.", entry.label, entry.path, tostring(called and detail or status))
	end
end

--- Asks again for every close libuv refused.
local function _retry_retirement()
	for entry in pairs(_retiring) do _retire(entry) end
end

--- Arms a single luv fs_event watcher on a path (file or directory).
--- @param path string Absolute path to watch.
--- @param accept_fn function|nil function(fname) → bool: which files of a watched
---   directory trigger a reload. Without it the path is a file, and any event does.
local function _arm_luv_watcher(path, accept_fn)
	local handle = luv.new_fs_event()
	if not handle then
		Logger.warn(LOG, "libuv could not make a watcher for '%s' — skipping.", path)
		return
	end
	local entry = { handle = handle, path = path, label = "Source", active = true,
		stop = luv.fs_event_stop, close = luv.close }

	local protected, activated, activation_error = pcall(function()
		return luv.fs_event_start(handle, path, FS_EVENT_FLAGS, function(err, fname, events)
			if not entry.active then return end
			if err then
				Logger.warn(LOG, "fs_event error on '%s': %s", path, tostring(err))
				return
			end
			-- luv supplies keyed flags; some backends supply an array of names.
			if accept_fn and type(fname) == "string" and fname ~= "" then
				if accept_fn(fname) then
					_schedule_reload(string.format("inotify: %s/%s", NativePath.basename(path), fname), { path .. "/" .. fname })
				end
			elseif type(events) == "table" and (events.change or events.rename or #events > 0) then
				local names = {}
				if events.change then names[#names + 1] = "change" end
				if events.rename then names[#names + 1] = "rename" end
				if #names == 0 then names = events end
				_schedule_reload(string.format("inotify: %s (%s)", NativePath.basename(path), table.concat(names, ",")), { path })
			end
		end)
	end)

	if not protected or not activated then
		local reason = protected and activation_error or activated
		_retire(entry)
		Logger.warn(LOG, "luv.fs_event_start() failed for '%s': %s — skipping.", path, tostring(reason))
		return
	end

	entry.started = true
	table.insert(_luv_handles, entry)
	Logger.debug(LOG, "luv fs_event armed on '%s'.", path)
end


-- =========================================
-- =========================================
-- ======= 7/ Pump Backend (mtime poll) ====
-- =========================================
-- =========================================

--- Registers a pump-mode entry.
--- @param path string Absolute path to watch.
local function _add_pump_entry(path)
	table.insert(_pump_entries, { path = path, last_mtime = _mtime(path) })
end

--- Checks all pump-mode entries for mtime changes. Called from M.pump().
local function _pump_check_all()
	local changed = {}
	for _, entry in ipairs(_pump_entries) do
		local mtime = _mtime(entry.path)
		if mtime and mtime ~= entry.last_mtime then
			-- File or directory mtime moved (a dir's mtime changes on any entry
			-- create / delete / rename); record the path so the adaptive settle
			-- can tell a lone edit from a bulk write. The first timestamp ever
			-- read is a baseline, not a change.
			if entry.last_mtime then table.insert(changed, entry.path) end
			entry.last_mtime = mtime
		end
	end
	for _, entry in pairs(_personal_entries) do
		local observed = not _personal_file or _personal_regular_file(_personal_metadata(entry.path))
		local mtime = observed and _mtime(entry.path) or nil
		if mtime ~= entry.last_mtime then
			entry.last_mtime = mtime
			table.insert(changed, entry.path)
			-- A selected file whose timestamp moved may be another file under the
			-- same name: resolve its identity again with the reload that follows.
			if entry.kind == "directory" or mtime == nil or _personal_file then _personal_dirty = true end
		end
	end
	if #changed > 0 then
		_schedule_reload("mtime poll", changed)
	end
end





-- ==========================================
-- ==========================================
-- ======= 8/ Recursive Personal Scan =======
-- ==========================================
-- ==========================================

--- Uses the shared checked command owner; partial failed output is never empty data.
--- @param command string
--- @return string|nil output
--- @return string|nil detail
local function _personal_command(command)
	local called, completed, output, detail = pcall(Shell.exec_checked, command .. " 2>/dev/null")
	if called and completed == true and type(output) == "string" then return output end
	return nil, "a program refused to read it: " .. tostring(called and detail or completed or "no answer")
end

--- Reads the identity and the kind of a path. The selected file is the user's
--- explicit choice: a symlink to it (a dotfile manager's layout) names the file it
--- points to, so it is judged by what it resolves to; every other link is itself.
--- @param path string
--- @return table|nil attributes { dev, ino, kind }
--- @return string|nil detail
--- @return string|nil code libuv's error code.
_personal_metadata = function(path)
	local selected = _personal_file and path == _personal_root
	-- luaposix's posix.stat reports a symlink itself, never what it points to, so
	-- without luv the selected file is read by the stat -L below instead: judged by
	-- the link, it is never a regular file and the poll never sees it change.
	local read
	if selected then read = luv and luv.fs_stat else read = posix and posix.stat or luv and luv.fs_lstat end
	if read then
		local called, attributes, _, code = pcall(read, path)
		if not called or type(attributes) ~= "table" or attributes.dev == nil or attributes.ino == nil then
			return nil, "metadata is unavailable: " .. path, code
		end
		return { dev = attributes.dev, ino = attributes.ino, kind = attributes.type or attributes.mode }
	end
	local follow = selected and "-L " or ""
	local content, detail = _personal_command("LC_ALL=C " .. SystemCommands.path("stat") .. " " .. follow .. "-c '%d:%i:%F' -- " .. Shell.quote(path))
	if not content then return nil, detail end
	local device, inode, kind = content:match("^(%d+):(%d+):([^\r\n]+)\n$")
	if not device then return nil, "metadata is malformed: " .. path end
	return { dev = device, ino = inode, kind = kind }
end

--- Lists every entry of a directory but "." and "..".
--- A refused directory listing retains all admitted coverage for explicit retry.
--- @param path string
--- @return table|nil names
--- @return string|nil detail
local function _personal_list(path)
	local entries
	if posix and posix.dir then
		local called, result = pcall(posix.dir, path)
		if not called or type(result) ~= "table" then return nil, "directory cannot be listed: " .. path end
		entries = result
	else
		local content, detail = _personal_command(SystemCommands.path("ls") .. " -1A --zero -- " .. Shell.quote(path))
		if not content then return nil, detail end
		if content ~= "" and content:sub(-1) ~= "\0" then return nil, "directory listing was cut: " .. path end
		entries = {}
		for name in content:gmatch("([^%z]*)%z") do entries[#entries + 1] = name end
	end
	local result, seen = {}, {}
	for _, name in ipairs(entries) do
		if type(name) ~= "string" or name == "" or name:find("/") or seen[name] then
			return nil, "directory listing holds an invalid entry: " .. path
		end
		seen[name] = true
		if name ~= "." and name ~= ".." then result[#result + 1] = name end
	end
	return result
end

local function _same_personal_binding(entry, attributes)
	return entry and entry.dev == attributes.dev and entry.ino == attributes.ino and entry.kind == attributes.kind
end

local function _personal_rename(events)
	if type(events) ~= "table" then return false end
	if events.rename == true then return true end
	for _, event in ipairs(events) do if event == "rename" then return true end end
	return false
end

--- Admits only this exact active lexical binding and its original session.
local function _personal_event(entry, err, filename, events)
	if entry.epoch ~= _personal_epoch or not (entry.active or entry.staging) then return end
	if filename == "" then filename = nil end
	if entry.anchor_name and err then
		Logger.warn(LOG, "Personal parent fs_event error on '%s': %s.", entry.path, tostring(err))
		if entry.active then
			_personal_anchor = nil
			_retire(entry)
			_personal_dirty, _personal_rebind, _personal_revision = true, true, {}
			_personal_retry_at = _now_ms() + _debounce_sec * 1000
		else
			entry.anchor_failed = true
		end
		return
	end
	if entry.anchor_name then
		-- Observe only this admitted lexical root, never its parent's siblings.
		-- The parent's own removal or rename is reported under its own basename
		-- (inotify IN_MOVE_SELF / IN_DELETE_SELF): the root's path then names
		-- another directory, so it is a topology change of the root as well.
		if filename then
			if filename ~= entry.anchor_name and not (filename == entry.parent_name and _personal_rename(events)) then return end
		elseif not _personal_rename(events) then
			return
		end
	end
	if not entry.active then
		_personal_revision = {}
		if not err then
			local changed = entry.path
			if entry.kind == "directory" and filename then changed = entry.path .. "/" .. filename end
			_schedule_reload("personal staging activity: " .. changed, { changed })
		end
		return
	end
	if err then
		Logger.warn(LOG, "Personal fs_event error on '%s': %s.", entry.path, tostring(err))
		return
	end
	local changed, topology = entry.path, nil
	if entry.anchor_name then
		changed, topology = _personal_root, true
		-- A deleted directory can reuse its inode before this event is drained.
		-- Rebind its sources rather than retaining watches on the old objects.
		if _personal_rename(events) then _personal_rebind = true end
	elseif entry.kind == "directory" then
		if filename then
			changed = entry.path .. "/" .. filename
			local previous = _personal_entries[changed]
			if _is_toml(filename) then
				topology = _personal_rename(events)
			elseif previous and previous.kind == "directory" then
				topology = true
			else
				local attributes = _personal_metadata(changed)
				if not attributes or attributes.kind ~= "directory" then return end
				topology = true
			end
		elseif type(events) == "table" and next(events) ~= nil then
			topology = true
		else
			return
		end
	else
		topology = _personal_rename(events)
	end
	if topology then
		_personal_dirty, _personal_revision = true, {}
	end
	_schedule_reload("personal source: " .. changed, { changed })
end

--- Arms new directories before enumerating them; queued events cannot fall into a gap.
local function _new_personal_entry(path, attributes, epoch, anchor_name)
	local entry = { path = path, dev = attributes.dev, ino = attributes.ino, kind = attributes.kind,
		epoch = epoch, staging = true, anchor_name = anchor_name, label = "Personal", must_stop = true }
	if not luv then
		entry.last_mtime = _mtime(path)
		if entry.last_mtime == nil then return nil, "polling timestamp is unavailable: " .. path end
		return entry
	end
	entry.stop, entry.close = luv.fs_event_stop, luv.close
	local called, handle = pcall(luv.new_fs_event)
	if not called or not handle then return nil, "libuv made no watcher for: " .. path end
	entry.handle = handle
	local protected, activated, detail = pcall(luv.fs_event_start, handle, path, FS_EVENT_FLAGS, function(err, filename, events)
		_personal_event(entry, err, filename, events)
	end)
	if not protected or not activated then
		_retire(entry)
		return nil, string.format("libuv refused to watch '%s': %s", path, tostring(protected and detail or activated))
	end
	entry.started = true
	if entry.anchor_failed then _retire(entry); return nil, "watcher failed during activation: " .. path end
	return entry
end

--- Keeps one native parent binding across removal/replacement of the admitted root.
--- Refusal remains retryable without discarding healthy recursive coverage.
local function _ensure_personal_anchor(epoch)
	if not luv or _personal_root == "/" then return true end
	local parent, name = _personal_root:match("^(.*)/([^/]+)$")
	if not parent then parent, name = ".", _personal_root elseif parent == "" then parent = "/" end
	local attributes = _personal_metadata(parent)
	if not attributes or attributes.kind ~= "directory" then return false end
	if _personal_anchor and _personal_anchor.path == parent and _same_personal_binding(_personal_anchor, attributes) then return true end
	local entry, detail = _new_personal_entry(parent, attributes, epoch, name)
	if not entry then
		Logger.warn(LOG, "Personal parent watcher admission refused for '%s': %s.", parent, tostring(detail))
		return false
	end
	entry.parent_name = NativePath.basename(parent)
	-- Stopped while it started: the caller sees the same change of session.
	if epoch ~= _personal_epoch then return _retire(entry) end
	if _personal_anchor then _retire(_personal_anchor) end
	_personal_anchor, entry.active = entry, true
	return true
end

--- Passes a reading on, or raises the reason it has none.
--- @param reading any
--- @param refusal string|nil
--- @return any reading
local function admitted(reading, refusal)
	if not reading then error(refusal, 0) end
	return reading
end

--- Produces a complete census, keeping ambiguous or refused subtrees unjudged.
--- Raises the reason when anything in it cannot be read or watched.
--- @param path string
--- @param depth number
--- @param desired table Receives the entry of every watched path.
--- @param staged table Receives the new entries.
--- @param previous table Entries that may be kept.
--- @param epoch table
local function _personal_census(path, depth, desired, staged, previous, epoch)
	if depth > SCAN_MAX_DEPTH then
		Logger.warn(LOG, "Personal hotstrings scan hit max depth %d at '%s' — not descending further (directory cycle?).", SCAN_MAX_DEPTH, path)
		return
	end
	local function admit(target, image)
		local entry = previous[target]
		if not _same_personal_binding(entry, image) then
			entry = admitted(_new_personal_entry(target, image, epoch))
			staged[#staged + 1] = entry
		end
		desired[target] = entry
	end
	--- Checks that a path still names what its watch was started on.
	local function confirm(target)
		if not _same_personal_binding(desired[target], admitted(_personal_metadata(target))) then
			error("replaced while its watch started: " .. target, 0)
		end
	end
	local attributes = admitted(_personal_metadata(path))
	if _personal_file then
		-- A selected file never authorizes its siblings or a replacement directory.
		if not _personal_regular_file(attributes) then error("not a regular file any more: " .. path, 0) end
		admit(path, attributes)
		return confirm(path)
	end
	if attributes.kind ~= "directory" then error("not a directory any more: " .. path, 0) end
	admit(path, attributes)
	for _, name in ipairs(admitted(_personal_list(path))) do
		local child = path .. "/" .. name
		local image = admitted(_personal_metadata(child))
		if image.kind == "directory" then
			_personal_census(child, depth + 1, desired, staged, previous, epoch)
		elseif _is_toml(name) then
			admit(child, image)
			confirm(child)
		end
	end
	confirm(path)
end

--- Reads the personal tree again and swaps its watches in one step, or keeps
--- the ones it had and asks again half a second later.
--- @return boolean|nil changed Whether the watched set is another one.
_reconcile_personal = function()
	local epoch, revision, previous = _personal_epoch, _personal_revision, _personal_entries
	local anchored = _ensure_personal_anchor(epoch)
	if epoch ~= _personal_epoch then return nil end
	_personal_retry_at = _now_ms() + _debounce_sec * 1000
	local desired, staged = {}, {}
	local called, detail = pcall(_personal_census, _personal_root, 1, desired, staged, _personal_rebind and {} or previous, epoch)
	if not called or epoch ~= _personal_epoch or revision ~= _personal_revision then
		for _, entry in ipairs(staged) do _retire(entry) end
		if epoch ~= _personal_epoch then return nil end
		-- The retry runs twice a second: name a refusal once, then keep it quiet
		-- until the cause changes or coverage is repaired.
		local message = called and "it changed while it was read" or tostring(detail)
		if message ~= _personal_last_refusal then
			Logger.warn(LOG, "Personal watcher coverage remains unchanged; reconciliation refused: %s.", message)
		else
			Logger.debug(LOG, "Personal watcher coverage still refused: %s.", message)
		end
		_personal_last_refusal = message
		return nil
	end
	_personal_last_refusal = nil
	_personal_entries, _personal_dirty, _personal_rebind = desired, not anchored, nil
	if anchored then _personal_retry_at = nil end
	local changed = #staged > 0
	for _, entry in pairs(desired) do entry.active = true end
	for path, entry in pairs(previous) do
		if desired[path] ~= entry then
			changed = true
			_retire(entry)
		end
	end
	return changed
end

--- Resolves the selected file's path again on a bounded cadence and rebinds when
--- it no longer names the admitted file. The kernel reports nothing to a watch
--- on the file or its parent when an ancestor directory is renamed or replaced,
--- when a symlink is retargeted from another directory, or (mtime polling) when
--- another file with the same timestamp takes the name: only the path's own
--- device and inode tell.
_verify_personal_file = function()
	if not _personal_file or _personal_root == nil or _personal_dirty then return end
	local now = _now_ms()
	if now < _personal_verify_at then return end
	_personal_verify_at = now + _PERSONAL_VERIFY_MS
	local attributes = _personal_metadata(_personal_root)
	if attributes and _same_personal_binding(_personal_entries[_personal_root], attributes) then return end
	_personal_dirty, _personal_rebind = true, true
	_schedule_reload("personal source identity changed: " .. _personal_root, { _personal_root })
end

--- Repairs coverage on a bounded independent deadline, never once per idle pump.
local function _retry_personal_coverage()
	if not _personal_retry_at or _now_ms() < _personal_retry_at or _reload_deadline then return end
	if _reconcile_personal() then
		-- A successful census may repair source coverage while the optional
		-- parent binding is still refused and retains its own retry deadline.
		-- Files could change while their refused bindings were unobserved. Admit
		-- one fresh consumer read through the existing settle/generation owner.
		_schedule_reload("personal coverage repaired", { _personal_root })
	end
end


-- =========================================
-- =========================================
-- ======= 9/ Public API ===================
-- =========================================
-- =========================================

--- Arms every auto-reload file watcher.
---
--- @param opts table
---   .hotstrings_dir  string  Absolute path to the main hotstrings TOML directory.
---   .base_dir        string  Absolute path to the project root (for .lua watching).
---   .personal_dir    string  Personal hotstrings directory or an existing selected TOML file.
---   .on_reload       function()  Called after the debounce window when a change is detected.
---   .source_dirs     table|nil   Developer run only: source trees watched recursively for .lua.
---   .on_source_change function|nil Called instead of on_reload when a settled change holds one of their .lua files.
---   .now_ms          function() → number  Optional wall-clock source (ms) for tests.
---   .input_quiet     function() → boolean  Optional keyboard-quiet predicate for tests
---                    (core/events/input_activity.lua by default).
function M.start(opts)
	opts = type(opts) == "table" and opts or {}
	local hotstrings_dir = opts.hotstrings_dir
	local base_dir       = opts.base_dir
	local personal_dir   = opts.personal_dir or ""
	assert(personal_dir == "" or _personal_root == nil, "Personal watchers are already armed")
	_on_reload           = opts.on_reload
	_base_dir            = base_dir
	if type(opts.now_ms) == "function" then _now_ms = opts.now_ms end
	if opts.input_quiet ~= nil then
		assert(type(opts.input_quiet) == "function", "file_watchers.start: input_quiet must be a function")
		_input_quiet = opts.input_quiet
	end

	if not hotstrings_dir and not base_dir and personal_dir == "" then
		Logger.warn(LOG, "start() called with no directories to watch — no-op.")
		return
	end

	local backend_label = luv and "luv (inotify)" or "pump (mtime poll)"
	Logger.info(LOG, "Arming file watchers (%s, debounce=%.1fs)…", backend_label, _debounce_sec)

	-- ── 9.1) Hotstrings directory ──
	if hotstrings_dir and _is_dir(hotstrings_dir) then
		-- Directory-level: catches creation, deletion, rename (luv only —
		-- pump mode uses per-file entries below; a dir-level mtime check
		-- can't filter by file type so it would fire on any change).
		if luv then _arm_luv_watcher(hotstrings_dir, _is_toml) end

		-- Per-file safety net: catches in-place edits (both backends).
		local watch_file = luv and _arm_luv_watcher or _add_pump_entry
		for _, fname in ipairs(_list_dir(hotstrings_dir)) do
			if _is_toml(fname) then watch_file(hotstrings_dir .. "/" .. fname) end
		end
		Logger.debug(LOG, "Hotstrings dir watched: %s", hotstrings_dir)
	elseif hotstrings_dir then
		Logger.debug(LOG, "Hotstrings dir not found — skipping: %s", hotstrings_dir)
	end

	-- ── 9.2) Personal hotstrings (recursive .toml scan) ──
	if personal_dir ~= "" then
		local clean_dir = _directory_path(personal_dir)
		local is_directory = _is_dir(clean_dir, true)
		-- A selected TOML file is the user's explicit choice (--config FILE.toml):
		-- a missing one is waited for, a symlink to one is followed, and any other
		-- object under that name is refused loudly instead of silently unwatched.
		local selected = not is_directory and _is_toml(clean_dir)
		_personal_file, _personal_root = selected, clean_dir
		local attributes, detail, code = _personal_metadata(clean_dir)
		if selected and attributes == nil then
			if code == "ENOENT" then
				Logger.info(LOG, "Selected TOML file '%s' is absent; waiting for it to appear.", clean_dir)
			else
				Logger.warn(LOG, "Selected TOML file metadata is unavailable: %s; retrying.", tostring(detail))
			end
		elseif selected and not _personal_regular_file(attributes) then
			Logger.warn(LOG, "Selected TOML path '%s' is not a regular file; it is not watched.", clean_dir)
		end
		-- A missing or temporarily uninspectable root can appear later.
		-- A known non-directory never grants directory traversal authority.
		if attributes == nil or is_directory or selected and _personal_regular_file(attributes) then
			_personal_dirty = true
			_personal_verify_at = _now_ms() + _PERSONAL_VERIFY_MS
			local epoch = _personal_epoch
			_reconcile_personal()
			if epoch ~= _personal_epoch then return false end
		else
			_personal_root = nil
		end
	end

	-- ── 9.3) Project .lua files ──
	-- Luv mode: directory-level fs_event with filename filter — inotify fires
	-- on in-place edits to files inside the watched directory even though the
	-- directory's own mtime does not change for those edits.
	-- Pump mode: a directory-level mtime poll only catches entry creation/
	-- deletion/rename (the only changes that touch the directory's own
	-- mtime), so an edit to an already-present .lua file would otherwise go
	-- undetected. Add a per-file pump entry for each .lua file found at start
	-- time, mirroring the hotstrings_dir per-file safety net above.
	if base_dir and _is_dir(base_dir) then
		if luv then
			_arm_luv_watcher(base_dir, _lua_of(base_dir))
		else
			_add_pump_entry(base_dir)
			for _, fname in ipairs(_list_dir(base_dir)) do
				if _lua_of(base_dir)(fname) then _add_pump_entry(base_dir .. "/" .. fname) end
			end
		end
		Logger.debug(LOG, "Base dir watched for .lua: %s", base_dir)
	end

	-- ── 9.4) Developer source trees (recursive .lua, developer run only) ──
	if opts.source_dirs ~= nil then
		assert(type(opts.source_dirs) == "table" and type(opts.on_source_change) == "function",
			"source_dirs needs a list of folders and an on_source_change callback")
		assert(#_source_dirs == 0, "Developer source watchers are already armed")
		_on_source_change = opts.on_source_change
		for _, root in ipairs(opts.source_dirs) do
			assert(type(root) == "string" and _is_dir(root), "Developer source tree is not a folder: " .. tostring(root))
			_source_dirs[#_source_dirs + 1] = root
			local dirs = SourceTree.list(root, "d")
			if luv then
				for _, dir in ipairs(dirs) do _arm_luv_watcher(dir, _lua_of(dir)) end
			else
				for _, dir in ipairs(dirs) do _add_pump_entry(dir) end
				for _, file in ipairs(SourceTree.list(root, "f")) do _add_pump_entry(file) end
			end
			Logger.info(LOG, "Developer source tree watched: %s (%d folder(s)).", root, #dirs)
		end
	end

	local watcher_count = (luv and #_luv_handles or #_pump_entries) + TableUtil.count(_personal_entries)
	if _personal_anchor then watcher_count = watcher_count + 1 end
	Logger.success(LOG, "File watchers armed: %d handle(s) (%s).", watcher_count, backend_label)
end

--- Drives both the debounce deadline check AND pump-mode mtime polling.
---
--- Call this from the daemon's onPeriodic callback (every ~250 ms).
--- In luv mode (inotify), only the deadline check runs — fs_event callbacks
--- fire within the luv event loop automatically. In pump mode, both the
--- deadline check AND mtime polling run.
function M.pump()
	_retry_retirement()
	-- Always check the debounce deadline (both backends).
	_check_deadline()
	if not _input_quiet() then return end
	_retry_personal_coverage()
	_verify_personal_file()

	-- Pump-mode mtime polling (no-op when luv handles the watching).
	if luv then return end
	_pump_check_all()
end

--- Stops all file watchers and clears state. Safe to call at any time,
--- including before start() or after a prior stop(). Idempotent.
--- @return boolean retired True after every owned native close callback.
function M.stop()
	-- Revoke source callbacks before any native owner can deliver during teardown.
	for _, entry in ipairs(_luv_handles) do entry.active = nil end
	_personal_epoch = {}
	_retry_retirement()
	for _, entry in pairs(_personal_entries) do _retire(entry) end
	for _, entry in ipairs(_luv_handles) do _retire(entry) end
	if _personal_anchor then _retire(_personal_anchor) end
	_personal_root, _personal_dirty, _personal_retry_at, _personal_rebind = nil, nil, nil, nil
	_personal_anchor, _personal_last_refusal = nil, nil
	_personal_entries, _luv_handles, _pump_entries = {}, {}, {}

	-- Clear pending debounce deadline and adaptive-settle burst state.
	_reload_deadline = nil
	_forget_burst()
	if _git_hold.since ~= nil then
		Logger.warn(LOG, "File watchers stopped while a Git operation held their reload.")
	end
	_git_hold = {}
	_source_dirs, _on_source_change = {}, nil
	_input_quiet = _default_input_quiet
	local retired = next(_retiring) == nil
	Logger.debug(LOG, retired and "All file watchers stopped." or "File watchers deactivated; native retirement remains owned.")
	return retired
end

--- Returns true when luv (inotify) backend is active.
--- @return boolean
function M.has_inotify()
	return luv ~= nil
end

return M
