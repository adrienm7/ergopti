--- settings/engine/migration/legacy_folder_migration.lua

--- ==============================================================================
--- MODULE: Linux Legacy Folder Migration
--- DESCRIPTION:
--- Moves, once at boot, every folder the application kept under a former name
--- (app_dirs migration.former_linux: every folder of products.json app.former,
--- newest first) under each XDG base ($XDG_CONFIG_HOME, $XDG_STATE_HOME,
--- $XDG_DATA_HOME and $XDG_CACHE_HOME) into the application-named folder of
--- the same base, then creates the cache folder the updater writes its ETags to.
---
--- FEATURES & RATIONALE:
--- 1. Before Everything: the daemon runs this before the logger sink opens the
---    logs folder and before the bootstrap storage is read, because both live in
---    folders it moves. Its report is logged once the logger is ready.
--- 2. Shared Rules: what moves and what is refused is _shared/
---    legacy_folder_migration_core.lua; this module only resolves the folders and
---    owns the native effects (POSIX test, libuv scandir, mkdir, rmdir) and the
---    no-replace rename of infra/no_replace_move.
--- 3. Data-Driven Names (maintainer decisions, 2026-12-16): no old name is
---    spelled here, so a product rename moves the folders of the replaced name
---    with no other edit. Newest first: a name two old folders hold keeps the
---    newer data and the older entry goes whole to the backup folder.
--- 4. Fail Fast: a refused move stops the daemon with a message in the user's
---    language (failures, read by ergopti_hotstrings.lua); a taken backup slot
---    stays a warning.
--- 5. Custom Logs Stay: a logs setting that is not inside an old folder is the
---    user's, even when its last name is an old folder name (decided by the
---    agent, 2026-12-16); the logs resolver uses it as it is.
--- 6. Published Old Folders: the stable v1.0.9 still writes the oldest folders,
---    so a user who runs it after a newer build holds both. The migration runs
---    at every boot and finds nothing when nothing old is left.
--- ==============================================================================

local M = {}

local AppDirs = require("core.fs.engine.app_dirs")
local Core = require("settings.engine.migration.legacy_folder_migration_core")
local NativePath = require("core.fs.engine.native_path")
local NoReplaceMove = require("core.fs.engine.no_replace_move")
-- The installer bundles luv; without it a folder is reported as unlistable
-- (so nothing is merged, and no link can be mistaken for a second folder).
local uv_loaded, uv = pcall(require, "luv")
local quote = require("core.text.engine.utils_core").shell_quote

local LOG = "settings.engine.migration.legacy_folder_migration"




-- ================================
-- ================================
-- ======= 1/ Native ports ========
-- ================================
-- ================================

--- Runs a shell command and reports whether it exited with status 0.
--- @param command string
--- @return boolean
local function succeeds(command)
	local result = os.execute(command)
	return result == true or result == 0
end

--- The real file-system ports of the shared core.
--- @return table ports
function M.native_ports()
	return {
		exists = function(path)
			return succeeds("test -e " .. quote(path) .. " || test -L " .. quote(path))
		end,
		-- libuv's scandir returns each name's exact bytes, a newline included,
		-- and an error for a folder it cannot read: a line-split `ls` invented
		-- names for a newline and reported a refused folder as empty.
		list = function(dir)
			if not uv_loaded then return nil, "libuv (luv) is unavailable" end
			local request, open_error = uv.fs_scandir(dir)
			if not request then return nil, tostring(open_error) end
			local names = {}
			while true do
				local name, next_error = uv.fs_scandir_next(request)
				if not name then
					if next_error ~= nil then return nil, tostring(next_error) end
					return names
				end
				names[#names + 1] = name
			end
		end,
		-- os.rename replaces an existing destination, so a file published after
		-- the core's check would be lost; renameat2 RENAME_NOREPLACE never does.
		rename = function(from, to) return NoReplaceMove.move(from, to) end,
		make_dir = function(path) return succeeds("mkdir -p -- " .. quote(path) .. " 2>/dev/null") end,
		remove_empty_dir = function(path) return succeeds("rmdir -- " .. quote(path) .. " 2>/dev/null") end,
		-- stat follows links: a legacy folder linked to the new one has the new
		-- one's device and inode.
		same_object = function(a, b)
			if not uv_loaded then return false end
			local left, right = uv.fs_stat(a), uv.fs_stat(b)
			return type(left) == "table" and type(right) == "table" and left.dev == right.dev and left.ino == right.ino
		end,
	}
end




-- ================================
-- ================================
-- ======= 2/ Plan ================
-- ================================
-- ================================

--- The App Cloner's profile folder, from its catalogue (families.json).
--- @return string name
function M.cloner_profile_folder()
	local folder = require("apps.cloner_core").load_families().profile_folder
	assert(type(folder) == "string" and folder ~= "", "the App Cloner catalogue names no profile folder")
	return folder
end

--- The merge steps of every XDG base, one per former folder name, newest
--- first. An old entry whose destination is taken goes to
--- <base>/<app folder>/<backup folder>/<old folder>/, on the volume of that base.
--- @param config_paths table infra/config_paths (or a test double with the same bases).
--- @return table plan
function M.plan(config_paths)
	local name = AppDirs.linux.folder_name
	local plan = {}
	local data_home = config_paths.data_home()
	for _, base in ipairs({ config_paths.config_home(), config_paths.state_home(), data_home,
			config_paths.cache_home() }) do
		local root = base .. "/" .. name
		-- Each App Cloner clone's desktop entry names its profile folder: moving
		-- it would break every existing clone, so it stays in the old data folder
		-- (as on Windows); new clones go to the application folder.
		local left = base == data_home and { M.cloner_profile_folder() } or nil
		for _, legacy in ipairs(AppDirs.migration.former_linux) do
			plan[#plan + 1] = { from_dir = base .. "/" .. legacy, to_dir = root,
				backup_dir = root .. "/" .. AppDirs.migration.backup_folder .. "/" .. legacy, left = left }
		end
	end
	return plan
end

--- Points the bootstrap folder settings at where their folder moved.
---
--- A configuration or logs folder the user chose inside an old folder moved
--- with it, while storage.json still named the old path. When the setting
--- cannot be stored, the folder moves back to the path it names.
--- @param report table Core report; receives relocated and restored rows.
--- @param storage table|nil adapters.storage (get, set); loaded only after a move.
--- @param ports table Native effects.
local function follow_locators(report, storage, ports)
	report.relocated, report.restored = {}, report.restored or {}
	if #report.moved + #report.backed_up == 0 then return end
	-- Loaded after the moves: its path is the default folder that now holds
	-- the moved storage.json.
	local store = storage or require("core.fs.adapters.storage")
	for _, key in ipairs(require("settings.engine.paths").LOCATOR_STORAGE_KEYS) do
		local value = store.get(key, nil)
		local target, entry = nil, nil
		if type(value) == "string" and value:sub(1, 1) == "/" then target, entry = Core.relocated(report, value) end
		if target then
			if store.set(key, target) then
				report.relocated[#report.relocated + 1] = { key = key, from = value, to = target }
			else
				local back, why = ports.rename(entry.to, entry.from)
				if back then
					report.restored[#report.restored + 1] = { from = entry.to, to = entry.from }
				else
					report.kept[#report.kept + 1] = { from = entry.to, to = entry.from, reason = "restore_failed",
						detail = why }
				end
			end
		end
	end
end

--- Runs the migration and prepares the cache folder.
--- @param options table|nil { config_paths, ports, storage } test seams; defaults are the real ones.
--- @return table report The shared core report, logged later by log().
function M.run(options)
	options = options or {}
	local config_paths = options.config_paths or require("settings.engine.paths")
	local ports = options.ports or M.native_ports()
	local report = Core.apply(M.plan(config_paths), ports)
	follow_locators(report, options.storage, ports)
	report.failures = Core.failures(report)
	-- The updater sends a conditional request only when its cache folder exists
	-- and never creates it from the event loop, so boot creates it here.
	report.cache_ready = ports.make_dir(config_paths.cache())
	return report
end

--- Stops the daemon when a move failed (maintainer decision, 2026-12-16): it
--- would start on the new, empty folders while the user's data sits in the
--- old ones. A blocking error dialog in the user's language (the owned GTK
--- dialog host) names the first refused move; without a display the same text
--- goes to stderr. Every refusal is already logged; the next start retries.
--- @param report table Report returned by run().
--- @param show function|nil Test seam: show(title, body); defaults to the dialog host.
--- @param logger table|nil Started logger that records why the daemon stops.
--- @return boolean stopped True when the daemon must not start.
function M.stop_on_failure(report, show, logger)
	if type(report) ~= "table" or #(report.failures or {}) == 0 then return false end
	if logger then
		logger.error(LOG, "Daemon not started: a legacy folder could not be moved; the next start retries.")
	end
	local first = report.failures[1]
	local i18n = require("core.i18n.engine.i18n")
	pcall(i18n.init)
	local function say(key) local ok, value = pcall(i18n.get, key) return ok and value or key end
	local title = say("launcher.fatal.title")
	local values = { first.from, first.to, tostring(first.detail or first.reason) }
	local body = (say("startup.folder_migration_failed"):gsub("{([1-3])}", function(index)
		return values[tonumber(index)]
	end))
	if show then
		show(title, body)
	else
		local NativeDialog = require("core.ui.ui.native_dialog")
		local shown = NativeDialog.exit_code(os.execute(NativeDialog.command() .. " --error --title=" .. quote(title)
			.. " --text=" .. quote(NativeDialog.plain_markup(body)) .. " >/dev/null 2>&1"))
		if shown ~= 0 then io.stderr:write(title .. ": " .. body .. "\n") end
	end
	return true
end

--- Logs a report through the started logger.
--- @param logger table Logger with info and warn.
--- @param report table Report returned by run().
function M.log(logger, report)
	Core.log_report(logger, LOG, report)
	for _, entry in ipairs(report.relocated or {}) do
		logger.info(LOG, "The bootstrap setting %s now names %s, where %s moved.", entry.key, entry.to, entry.from)
	end
	if report.cache_ready == false then
		logger.warn(LOG, "The cache folder could not be created; update checks will not be conditional.")
	end
end

return M
