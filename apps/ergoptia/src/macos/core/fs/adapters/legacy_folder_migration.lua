--- core/fs/adapters/legacy_folder_migration.lua

--- ==============================================================================
--- MODULE: macOS Legacy Folder Migration
--- DESCRIPTION:
--- Moves, once at boot, every folder the application kept under a former name
--- (app_dirs migration.former_macos: every name of products.json app.former,
--- newest first) into the folders of its current name: the support root, the
--- logs and cache folders, and the old default configuration folders. An
--- entry whose destination is taken goes to the backup folder of the support
--- root. A paths.toml that named an old default logs folder is rewritten to the
--- new one, after a backup of its previous text.
---
--- FEATURES & RATIONALE:
--- 1. Before paths.toml: init.lua runs this before infra/config_paths reads
---    paths.toml, so the first read finds the moved file and the new
---    configuration folder.
--- 2. Shared Rules: what moves and what is refused is _shared/
---    legacy_folder_migration_core.lua; this adapter resolves the folders from
---    app_dirs and owns the native effects (hs.fs and os.rename), none of
---    which replaces an existing destination.
--- 3. Data-Driven Names (maintainer decisions, 2026-12-16): no old name is
---    spelled here, so a product rename (one manifest change) moves the folders
---    of the name it replaces with no other edit. Newest first: a name two old
---    folders hold keeps the newer data and the older one goes to the backup.
--- 4. Fail Fast: a refused move stops the boot with a message in the user's
---    language (stop_on_failure), never a start on empty folders; a taken
---    backup slot stays a warning.
--- 5. Configuration Moves Only for the Default (maintainer decision,
---    2026-12-01): the old configuration folders move to the XDG-named
---    configuration folder only when paths.toml keeps the default, decided by
---    the owner of that rule (config_paths.config_override_is_default). A user
---    with any custom ConfigDirPath, or one whose paths.toml cannot be read,
---    sees nothing moved: the old configuration folders stay. The move leaves
---    the config moved marker in the support root naming where the
---    configuration went.
--- 6. Custom Logs Stay: a LogsDirPath that is not an old default is the user's,
---    even when its last name is an old folder name (decided by the agent,
---    2026-12-16); the logs resolver uses it as it is.
--- 7. Chosen Folders Follow: a key that names a former support, logs or cache
---    folder, or a folder inside one, is rewritten to where the merge sent it.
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

--- A home-relative folder of the current layout with its application folder
--- replaced by an old name.
--- @param relative string Relative path ending with the application folder.
--- @param name string Old folder name.
--- @return string relative
local function renamed(relative, name)
	local current = AppDirs.macos.folder_name
	assert(relative:sub(-#current - 1) == "/" .. current, relative .. " must end with the application folder")
	return relative:sub(1, #relative - #current) .. name
end

--- The old default configuration folders, home-relative, newest first: for
--- each former name, ~/.config/<name>, then (before 2026-12-01)
--- ~/Library/Application Support/<name>/config.
--- @return table relatives
function M.config_sources()
	local out = {}
	local xdg_parent = NativePath.dirname(AppDirs.config.macos_relative)
	for _, name in ipairs(AppDirs.migration.former_macos) do
		out[#out + 1] = xdg_parent .. "/" .. name
		out[#out + 1] = renamed(AppDirs.macos.support_relative, name) .. "/" .. AppDirs.migration.macos_previous_config_entry
	end
	return out
end

--- The moves of one home folder. An old entry whose destination is taken goes
--- to <support>/<backup folder>/<its path below the home folder>. Every former
--- folder name (app_dirs migration.former_macos, from products.json, newest
--- first) is moved in every place the application keeps a folder, so a name
--- two old folders hold keeps the newer data (maintainer decisions, 2026-12-16).
--- @param home string Absolute home folder, without a trailing slash.
--- @param move_config boolean|nil True when the user kept the default configuration
---   folder, so its old folders move too (see M.config_decision).
--- @return table plan
--- @return string support The new support root.
function M.plan(home, move_config)
	local support = home .. "/" .. AppDirs.macos.support_relative
	local backup = support .. "/" .. AppDirs.migration.backup_folder
	local function merge(old_relative, new_relative, left)
		return { from_dir = home .. "/" .. old_relative, to_dir = home .. "/" .. new_relative,
			backup_dir = backup .. "/" .. old_relative, left = left }
	end
	local plan = {}
	if move_config then
		for _, old_relative in ipairs(M.config_sources()) do
			plan[#plan + 1] = { from = home .. "/" .. old_relative, to = home .. "/" .. AppDirs.config.macos_relative,
				backup = backup .. "/" .. old_relative }
		end
	end
	for _, target in ipairs({ AppDirs.macos.support_relative, AppDirs.macos.relative, AppDirs.macos.cache_relative }) do
		for _, name in ipairs(AppDirs.migration.former_macos) do
			-- An old support folder keeps its config entry: it moved above for a
			-- user who kept the default, and it is that user's custom folder otherwise.
			local left = target == AppDirs.macos.support_relative and { AppDirs.migration.macos_previous_config_entry } or nil
			plan[#plan + 1] = merge(renamed(target, name), target, left)
		end
	end
	return plan, support
end

--- The paths.toml rewrites of one home folder: a LogsDirPath naming an old
--- default logs folder, in its absolute or its home-relative spelling, becomes
--- the new default. A custom logs folder is the user's and is never rewritten,
--- even when its last name is an old folder name (the logs resolver uses it as
--- it is). The configuration key is never rewritten: a ConfigDirPath that names
--- an old default folder is a custom path (the user keeps it, and the old
--- folder it names stays), and one that names the new default needs no change.
--- @param home string Absolute home folder, without a trailing slash.
--- @return table rewrites
function M.rewrites(home)
	local rules = {}
	for _, name in ipairs(AppDirs.migration.former_macos) do
		local relative = renamed(AppDirs.macos.relative, name)
		local folder = home .. "/" .. relative
		-- One rule per former folder: its source says whether that one was emptied.
		rules[#rules + 1] = { key = AppDirs.override_key, old = { folder, "~/" .. relative },
			new = home .. "/" .. AppDirs.macos.relative, source = folder }
	end
	return rules
end

--- The paths.toml rewrites of the folders that moved under a key naming them: a
--- folder the user chose inside a former folder, or that former folder itself.
--- The key follows the receipts of the report, so a folder that stayed keeps
--- its key. An entry comes back when paths.toml cannot be rewritten; a whole
--- former folder does not, because it holds paths.toml itself.
--- @param home string Absolute home folder, without a trailing slash.
--- @param report table Report of the plan.
--- @param plan table The plan the report comes from.
--- @param ports table Native ports (exists, read).
--- @return table rewrites Empty when paths.toml is absent or unreadable; its
---   publication reports the unreadable one.
local function followed_rewrites(home, report, plan, ports)
	local paths_file = home .. "/" .. AppDirs.config.macos_paths_file
	local text = ports.exists(paths_file) and ports.read(paths_file)
	if type(text) ~= "string" then return {} end
	local rewrites = {}
	for _, key in ipairs({ AppDirs.config.override_key, AppDirs.override_key }) do
		local value = Core.paths_value(text, key) or ""
		local path = value:sub(1, 2) == "~/" and home .. value:sub(2) or value
		local target, holder = Core.relocated(report, path, plan)
		if target then
			rewrites[#rewrites + 1] = { key = key, old = { value }, new = target, source = holder.from, restorable = true }
		end
	end
	return rewrites
end

--- The paths.toml rewrites of the folders that moved under a key naming them: a
--- folder the user chose inside a former folder, or that former folder itself.
--- The key follows the receipts of the report, so a folder that stayed keeps
--- its key. An entry comes back when paths.toml cannot be rewritten; a whole
--- former folder does not, because it holds paths.toml itself.
--- @param home string Absolute home folder, without a trailing slash.
--- @param report table Report of the plan.
--- @param plan table The plan the report comes from.
--- @param ports table Native ports (exists, read).
--- @return table rewrites Empty when paths.toml is absent or unreadable; its
---   publication reports the unreadable one.
local function followed_rewrites(home, report, plan, ports)
	local paths_file = home .. "/" .. AppDirs.config.macos_paths_file
	local text = ports.exists(paths_file) and ports.read(paths_file)
	if type(text) ~= "string" then return {} end
	local rewrites = {}
	for _, key in ipairs({ AppDirs.config.override_key, AppDirs.override_key }) do
		local value = Core.paths_value(text, key) or ""
		local path = value:sub(1, 2) == "~/" and home .. value:sub(2) or value
		local target, holder = Core.relocated(report, path, plan)
		if target then
			rewrites[#rewrites + 1] = { key = key, old = { value }, new = target, source = holder.from, restorable = true }
		end
	end
	return rewrites
end

--- Whether the old configuration folders move: only for a user who kept the
--- default configuration folder.
---
--- paths.toml is read as the boot reads it (first `ConfigDirPath = "..."` line,
--- comments ignored) and judged by config_paths.config_override_is_default, the
--- rule that clears a redundant override: an absent or empty key, or one that
--- resolves to the default configuration folder (with or without a
--- trailing slash), keeps the default. Every other value is custom, including
--- a spelling of an OLD default (an old support folder's config,
--- an old ~/.config folder): that user chose a folder, and it stays theirs. A
--- paths.toml that exists but cannot be read leaves the answer unknown, which
--- is refused like a custom path.
--- @param home string Absolute home folder, without a trailing slash.
--- @param ports table Native ports (exists, read).
--- @return boolean move True when the default is kept.
--- @return string|nil reason "custom" or "unreadable" when it is not.
function M.config_decision(home, ports)
	local paths_file = home .. "/" .. AppDirs.config.macos_paths_file
	if not ports.exists(paths_file) then
		-- Not moved yet from an old support folder: it is the same file, the
		-- newer folder first.
		local name = NativePath.basename(paths_file)
		paths_file = nil
		for _, old in ipairs(AppDirs.migration.former_macos) do
			local candidate = home .. "/" .. renamed(AppDirs.macos.support_relative, old) .. "/" .. name
			if ports.exists(candidate) then
				paths_file = candidate
				break
			end
		end
		if not paths_file then return true end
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
	local sources = {}
	for _, relative in ipairs(M.config_sources()) do sources[home .. "/" .. relative] = true end
	local text
	for _, kind in ipairs({ "moved", "backed_up" }) do
		for _, entry in ipairs(report[kind]) do
			if sources[entry.from] and not text then
				if kind == "moved" then
					text = "The configuration folder moved to " .. entry.to .. "\n"
				else
					text = "The configuration folder was kept as the backup " .. entry.to .. " because "
						.. entry.taken .. " already holds a configuration, which is the one in use.\n"
				end
			end
		end
	end
	if not text then return end
	local marker = home .. "/" .. AppDirs.macos.support_relative .. "/" .. AppDirs.migration.macos_config_moved_marker
	if ports.exists(marker) then return end
	-- The configuration may have moved before anything created the support root.
	ports.make_dir(NativePath.dirname(marker))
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
	local plan = M.plan(home, move_config)
	local report = Core.apply(plan, ports)
	if move_config then write_config_marker(home, report, ports) end
	local paths_file = home .. "/" .. AppDirs.config.macos_paths_file
	-- What the receipts say comes before the default folders' rule.
	local rewrites = followed_rewrites(home, report, plan, ports)
	for _, rule in ipairs(M.rewrites(home)) do rewrites[#rewrites + 1] = rule end
	Core.publish_paths_file(paths_file, rewrites, AppDirs.migration.backup_suffix, report, ports)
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
		for _, old_relative in ipairs(M.config_sources()) do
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
	report.failures = Core.failures(report)
	return report
end

--- Stops the boot when a move failed (maintainer decision, 2026-12-16): the
--- driver would start on the new, empty folders while the user's data sits in
--- the old ones. A blocking message in the user's language names the first
--- refused move; every refusal is already logged. The next start retries.
--- @param report table|nil Report from run.
--- @param show function|nil Test seam: show(title, body); defaults to hs.dialog.blockAlert.
--- @return boolean stopped True when the boot must not continue.
function M.stop_on_failure(report, show)
	if type(report) ~= "table" or #(report.failures or {}) == 0 then return false end
	local first = report.failures[1]
	local i18n = require("core.i18n.engine.i18n")
	i18n.set_locale_injector(function(code) require("core.i18n.engine.locale").set_locale(code) end)
	i18n.init()
	local title = i18n.get("launcher.fatal.title")
	local body = i18n.format("startup.folder_migration_failed", first.from, first.to,
		tostring(first.detail or first.reason))
	if show then
		show(title, body)
	else
		hs.dialog.blockAlert(title, body, i18n.get("common.ok"))
	end
	return true
end

return M
