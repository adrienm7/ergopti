--- core/fs/adapters/legacy_folder_migration.lua

--- ==============================================================================
--- MODULE: macOS Legacy Folder Migration
--- DESCRIPTION:
--- Moves, once at boot, what the builds before the single folder name kept
--- outside the Ergopti folders: every entry of the old support folder, the old
--- default configuration folders (now ~/.config/ergopti), and every entry of
--- the old logs, cache and reload control folders. An entry whose destination is taken goes to the backup folder of
--- the support root. A paths.toml that named an old default logs folder is
--- rewritten to the new one, after a backup of its previous text. The old names
--- are those of app_dirs `migration.macos`.
---
--- FEATURES & RATIONALE:
--- 1. Before paths.toml: init.lua runs this before infra/config_paths reads
---    paths.toml (the launcher already exports the new path), so the first read
---    finds the moved file and the new configuration folder.
--- 2. Shared Rules: what moves and what is refused is _shared/
---    legacy_folder_migration.lua; this adapter resolves the folders from
---    app_dirs and owns the native effects (hs.fs and os.rename), none of
---    which replaces an existing destination.
--- 3. One User Folder (maintainer decision, 2026-12-14): the whole old support
---    folder empties into the Ergopti root and is removed, stale locks, lease
---    guardian and PTY sources included (no build writes them there any more),
---    so ~/Library/Application Support never holds Ergopti and ErgoptiPlus side
---    by side. The one entry left is the owned Karabiner runtime's per-user
---    configuration home while that runtime is still compiled with the old
---    folder (app_dirs owned_runtime); it follows on its own once the rebuilt
---    runtime names the Ergopti root.
--- 4. Maintainer Machines Only: no build was published with the old folders;
---    this goes once the maintainer's machines are moved.
--- 5. Configuration Moves Only for the Default (maintainer decision,
---    2026-12-01): the configuration folders (Application Support/Ergopti/config
---    and the older ~/.config/ergopti_plus) move to ~/.config/ergopti only when
---    paths.toml keeps the default, decided by the owner of that rule
---    (config_paths.config_override_is_default, the redundant-override rule the
---    onboarding wizard uses). A user with any custom ConfigDirPath, or one
---    whose paths.toml cannot be read, sees nothing: no move, no copy, no
---    marker, no new ~/.config/ergopti, and the old folders stay. The move is
---    one rename (atomic, idempotent: a second boot finds nothing to move),
---    never over a taken destination (the old folder goes to the backup
---    folder, with a warning), and leaves config_moved_marker in the support
---    root naming where the configuration went. A refused rename (for example
---    ~/.config on another volume) keeps the old folder and warns; the next
---    boot retries.
--- ==============================================================================

local M = {}

local AppDirs = require("core.fs.engine.app_dirs")
local Core = require("settings.engine.migration.legacy_folder_migration_core")
local NativePath = require("core.fs.engine.native_path")

local LOG = "legacy_folder_migration"




-- ================================
-- ================================
-- ======= 1/ Native ports ========
-- ================================
-- ================================

--- The real file-system ports of the shared core.
--- @return table ports
function M.native_ports()
	local fs = hs.fs
	local function exists(path) return fs.symlinkAttributes(path, "mode") ~= nil end
	return {
		exists = exists,
		-- fs.dir raises on a folder it cannot open (no permission, gone after the
		-- stat): the refusal is returned to the core, which reports it, instead
		-- of escaping the migration and aborting init.lua.
		list = function(dir)
			if fs.attributes(dir, "mode") ~= "directory" then return nil, "not a folder" end
			local names = {}
			local listed, list_error = pcall(function()
				for name in fs.dir(dir) do
					if name ~= "." and name ~= ".." then names[#names + 1] = name end
				end
			end)
			if not listed then return nil, tostring(list_error) end
			return names
		end,
		-- os.rename replaces an existing destination file or empty folder, so a
		-- name published after the core's check would be lost. A folder first
		-- reserves its destination with mkdir, which fails on any existing name,
		-- and rename over that empty reservation fails once anything arrives in
		-- it. Anything else is hard linked, which never replaces, then unlinked.
		rename = function(from, to)
			if fs.symlinkAttributes(from, "mode") == "directory" then
				local reserved, reserve_err = fs.mkdir(to)
				if not reserved then return nil, tostring(reserve_err or "destination exists") end
				local moved, move_err = os.rename(from, to)
				if not moved then
					fs.rmdir(to)
					return nil, move_err
				end
				return true
			end
			local linked, link_err = fs.link(from, to, false)
			if linked ~= true then return nil, tostring(link_err or "hard link refused") end
			local removed, remove_err = os.remove(from)
			if not removed then
				os.remove(to)
				return nil, remove_err
			end
			return true
		end,
		make_dir = function(path)
			local current = ""
			for part in path:gmatch("[^/]+") do
				current = current .. "/" .. part
				local mode = fs.attributes(current, "mode")
				if mode == nil then
					if not fs.mkdir(current) then return false end
				elseif mode ~= "directory" then
					return false
				end
			end
			return true
		end,
		remove_empty_dir = function(path) return fs.rmdir(path) == true end,
		-- fs.attributes follows links: a legacy folder linked to the new one has
		-- the new one's device and inode.
		same_object = function(a, b)
			local left, right = fs.attributes(a), fs.attributes(b)
			return type(left) == "table" and type(right) == "table" and left.dev == right.dev and left.ino == right.ino
		end,
		read = function(path)
			local file = io.open(path, "rb")
			if not file then return nil end
			local text = file:read("*a")
			file:close()
			return text
		end,
		-- Only the core's private stage files are written; they reach their
		-- final name through rename or replace.
		write = function(path, text)
			local file = io.open(path, "wb")
			if not file then return false end
			local written = file:write(text) ~= nil
			return file:close() and written
		end,
		replace = function(from, to) return os.rename(from, to) == true end,
		remove = function(path) return os.remove(path) == true end,
	}
end




-- ================================
-- ================================
-- ======= 2/ Plan ================
-- ================================
-- ================================

--- The entries of the old support folder that stay: the owned runtime's
--- configuration home, only while that runtime is compiled with the old folder.
--- @return table|nil names
function M.support_entries_left()
	local owned = AppDirs.owned_runtime
	if owned.macos_folder_name ~= NativePath.basename(AppDirs.migration.macos.legacy_support_relative) then return nil end
	return { owned.macos_user_config_folder }
end

--- The moves of one home folder. An old entry whose destination is taken goes
--- to <support>/<backup folder>/<its path below the home folder>.
--- @param home string Absolute home folder, without a trailing slash.
--- @param move_config boolean|nil True when the user kept the default configuration
---   folder, so its old folders move too (see M.config_decision).
--- @return table plan
--- @return string support The new support root.
function M.plan(home, move_config)
	local legacy = AppDirs.migration.macos
	local support = home .. "/" .. AppDirs.macos.support_relative
	local backup = support .. "/" .. AppDirs.migration.backup_folder
	local function merge(old_relative, new_relative, left)
		return { from_dir = home .. "/" .. old_relative, to_dir = home .. "/" .. new_relative,
			backup_dir = backup .. "/" .. old_relative, left = left }
	end
	local plan = {
		merge(legacy.legacy_support_relative, AppDirs.macos.support_relative, M.support_entries_left()),
	}
	if move_config then
		-- The newer default first: when both old folders exist, the older one
		-- is the one that goes to the backup.
		for _, old_relative in ipairs({ legacy.previous_config_relative, legacy.legacy_config_relative }) do
			plan[#plan + 1] = { from = home .. "/" .. old_relative, to = home .. "/" .. AppDirs.config.macos_relative,
				backup = backup .. "/" .. old_relative }
		end
	end
	plan[#plan + 1] = merge(legacy.legacy_logs_relative, AppDirs.macos.relative)
	plan[#plan + 1] = merge(legacy.legacy_cache_relative, AppDirs.macos.cache_relative)
	plan[#plan + 1] = merge(legacy.legacy_control_relative, AppDirs.macos.support_relative)
	return plan, support
end

--- The old application folder name, the last name of the old logs default.
local function legacy_logs_name()
	return NativePath.basename(AppDirs.migration.macos.legacy_logs_relative)
end

--- The custom logs folder paths.toml names in place of the old folder name:
--- a LogsDirPath whose last name is exactly the old default's, or that
--- folder's Ergopti subfolder as config_paths saves it (any parent but the old
--- default itself), absolute or home-relative. Any other custom folder is not
--- the migration's (decided by the coordinator on 2026-11-11 overnight, to
--- review by the maintainer).
--- @param home string Absolute home folder, without a trailing slash.
--- @param value string|nil The LogsDirPath value.
--- @return string|nil folder The old-named folder, absolute, without a trailing slash.
function M.custom_legacy_logs(home, value)
	if type(value) ~= "string" then return nil end
	local folder = value:gsub("/+$", "")
	if folder:sub(1, 2) == "~/" then folder = home .. folder:sub(2) end
	if NativePath.basename(folder) == AppDirs.macos.folder_name then folder = NativePath.dirname(folder) or "" end
	if folder:sub(1, 1) ~= "/" or NativePath.basename(folder) ~= legacy_logs_name() then return nil end
	if folder == home .. "/" .. AppDirs.migration.macos.legacy_logs_relative then return nil end
	return folder
end

--- The merge of a custom old-named logs folder: the logger wrote into its
--- application-named subfolder (a folder not named after the application gets
--- one), whose entries move to the renamed folder, which is named after it.
--- Entries of the custom folder itself are the user's and stay.
--- @param home string Absolute home folder, without a trailing slash.
--- @param custom string Folder from custom_legacy_logs.
--- @return table step Merge step of the shared core.
function M.custom_logs_step(home, custom)
	local name = AppDirs.macos.folder_name
	local renamed = NativePath.dirname(custom) .. "/" .. name
	return { from_dir = custom .. "/" .. name, to_dir = renamed,
		backup_dir = home .. "/" .. AppDirs.macos.support_relative .. "/" .. AppDirs.migration.backup_folder
			.. "/custom-logs" .. custom .. "/" .. name }
end

--- The paths.toml rewrites of one home folder: the logs key's old default, in its
--- absolute and its home-relative spelling, becomes the new default, and a
--- custom logs folder named like the old default becomes its parent's folder
--- named after the application. The configuration key is never rewritten: a
--- ConfigDirPath that names an old default folder is a custom path (the user
--- keeps it, and the old folder it names stays), and one that names the new
--- default needs no change.
--- @param home string Absolute home folder, without a trailing slash.
--- @param custom string|nil Folder from custom_legacy_logs, when paths.toml names one.
--- @return table rewrites
function M.rewrites(home, custom)
	local legacy = AppDirs.migration.macos
	return {
		{ key = AppDirs.override_key,
			old = { home .. "/" .. legacy.legacy_logs_relative, "~/" .. legacy.legacy_logs_relative },
			new = home .. "/" .. AppDirs.macos.relative,
			source = home .. "/" .. legacy.legacy_logs_relative },
		custom and { key = AppDirs.override_key, old = {},
			renamed = { from = legacy_logs_name(), to = AppDirs.macos.folder_name },
			source = M.custom_logs_step(home, custom).from_dir } or nil,
	}
end

--- Whether the old configuration folders move: only for a user who kept the
--- default configuration folder.
---
--- paths.toml is read as the boot reads it (first `ConfigDirPath = "..."` line,
--- comments ignored) and judged by config_paths.config_override_is_default, the
--- rule that clears a redundant override: an absent or empty key, or one that
--- resolves to ~/.config/ergopti (`~/.config/ergopti`, with or without a
--- trailing slash), keeps the default. Every other value is custom, including
--- a spelling of an OLD default (Application Support/Ergopti/config,
--- ~/.config/ergopti_plus): that user chose a folder, and it stays theirs. A
--- paths.toml that exists but cannot be read leaves the answer unknown, which
--- is refused like a custom path.
--- @param home string Absolute home folder, without a trailing slash.
--- @param ports table Native ports (exists, read).
--- @return boolean move True when the default is kept.
--- @return string|nil reason "custom" or "unreadable" when it is not.
function M.config_decision(home, ports)
	local paths_file = home .. "/" .. AppDirs.config.macos_paths_file
	if not ports.exists(paths_file) then
		-- Not moved yet from the old support folder: it is the same file.
		paths_file = home .. "/" .. AppDirs.migration.macos.legacy_support_relative .. "/"
			.. NativePath.basename(paths_file)
		if not ports.exists(paths_file) then return true end
	end
	local text = ports.read(paths_file)
	if type(text) ~= "string" then return false, "unreadable" end
	local value = Core.paths_value(text, AppDirs.config.override_key)
	if require("settings.engine.paths").config_override_is_default(value, home) then return true end
	return false, "custom"
end

--- Records where the configuration went, in the support root, once it moved.
--- The marker is staged then renamed over, and an existing one is kept, so a
--- repeated boot neither rewrites nor loses it.
--- @param home string Absolute home folder, without a trailing slash.
--- @param report table Report of the plan; receives marker or marker_refused.
--- @param ports table Native ports.
local function write_config_marker(home, report, ports)
	local previous = home .. "/" .. AppDirs.migration.macos.previous_config_relative
	local text
	for _, kind in ipairs({ "moved", "backed_up" }) do
		for _, entry in ipairs(report[kind]) do
			if entry.from == previous then
				if kind == "moved" then
					text = "The Ergopti configuration folder moved to " .. entry.to .. "\n"
				else
					text = "The Ergopti configuration folder was kept as the backup " .. entry.to .. " because "
						.. entry.taken .. " already holds a configuration, which is the one in use.\n"
				end
			end
		end
	end
	if not text then return end
	local marker = home .. "/" .. AppDirs.macos.support_relative .. "/" .. AppDirs.migration.macos.config_moved_marker
	if ports.exists(marker) then return end
	local stage = marker .. ".migration-stage"
	ports.remove(stage)
	if ports.write(stage, text) and ports.replace(stage, marker) then
		report.marker = marker
	else
		ports.remove(stage)
		report.marker_refused = marker
	end
end

--- Runs the migration of the current user and logs its report.
--- @param logger table Logger with info and warn.
--- @param options table|nil { home, ports } test seams; defaults are the real ones.
--- @return table|nil report Nil without an absolute home folder.
function M.run(logger, options)
	options = options or {}
	local home = options.home or os.getenv(AppDirs.macos.base_env)
	if type(home) ~= "string" or home:sub(1, 1) ~= "/" then return nil end
	home = home:gsub("/+$", "")
	local ports = options.ports or M.native_ports()
	local move_config, skipped = M.config_decision(home, ports)
	local report = Core.apply((M.plan(home, move_config)), ports)
	if move_config then write_config_marker(home, report, ports) end
	local paths_file = home .. "/" .. AppDirs.config.macos_paths_file
	local text = ports.exists(paths_file) and ports.read(paths_file) or nil
	local custom = type(text) == "string" and M.custom_legacy_logs(home, Core.paths_value(text, AppDirs.override_key))
		or nil
	if custom then
		local custom_report = Core.apply({ M.custom_logs_step(home, custom) }, ports)
		for kind, rows in pairs(custom_report) do
			for _, row in ipairs(rows) do report[kind][#report[kind] + 1] = row end
		end
	end
	Core.publish_paths_file(paths_file, M.rewrites(home, custom), AppDirs.migration.backup_suffix, report, ports)
	Core.log_report(logger, LOG, report)
	if report.marker then
		logger.info(LOG, "Wrote %s: the configuration folder moved to %s.", report.marker,
			home .. "/" .. AppDirs.config.macos_relative)
	elseif report.marker_refused then
		logger.warn(LOG, "Could not write %s; the configuration folder moved all the same.", report.marker_refused)
	end
	if not move_config then
		report.config_skipped = skipped
		-- Said once per boot, and only when an old folder is there to be left alone.
		for _, old_relative in ipairs({ AppDirs.migration.macos.previous_config_relative,
				AppDirs.migration.macos.legacy_config_relative }) do
			local old = home .. "/" .. old_relative
			if ports.exists(old) then
				if skipped == "custom" then
					logger.info(LOG, "Configuration folder migration skipped: a custom %s is configured in paths.toml, "
						.. "so %s stays where it is.", AppDirs.config.override_key, old)
				else
					logger.warn(LOG, "Configuration folder migration skipped: paths.toml cannot be read, "
						.. "so %s stays where it is.", old)
				end
				break
			end
		end
	end
	return report
end

return M
