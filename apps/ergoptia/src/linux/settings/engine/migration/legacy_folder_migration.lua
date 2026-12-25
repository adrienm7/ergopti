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
local Rows = require("settings.engine.migration.legacy_folder_rows")
local NoReplaceMove = require("core.fs.engine.no_replace_move")
-- The installer bundles luv; without it a folder is reported as unlistable
-- (so nothing is merged, and no link can be mistaken for a second folder).
local uv_loaded, uv = pcall(require, "luv")
local quote = require("core.text.engine.utils_core").shell_quote
local SystemCommands = require("core.process.engine.system_commands")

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
			-- lstat answers for the entry itself, a dangling link included, as the
			-- two shell tests do. Every start asks for each former folder of each
			-- XDG base, before the keyboard is served.
			if uv_loaded and type(uv.fs_lstat) == "function" then return type(uv.fs_lstat(path)) == "table" end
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
		make_dir = function(path)
			if uv_loaded and type(uv.fs_stat) == "function" then
				local present = uv.fs_stat(path)
				if type(present) == "table" and present.type == "directory" then return true end
			end
			return succeeds(SystemCommands.path("mkdir") .. " -p -- " .. quote(path) .. " 2>/dev/null")
		end,
		remove_empty_dir = function(path) return succeeds(SystemCommands.path("rmdir") .. " -- " .. quote(path) .. " 2>/dev/null") end,
		-- The clone migration reads and rewrites the cloner's own launcher and
		-- desktop entry; a write goes through a sibling stage renamed over it.
		read = function(path)
			local file = io.open(path, "rb")
			if not file then return nil end
			local text = file:read("*a")
			file:close()
			return text
		end,
		write = function(path, text)
			local stage = path .. ".migration-stage"
			local file = io.open(stage, "wb")
			if not file then return false end
			local written = file:write(text) ~= nil
			if not (file:close() and written) then os.remove(stage); return false end
			if not os.rename(stage, path) then os.remove(stage); return false end
			return true
		end,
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
--- @param catalogue table|nil The App Cloner catalogue; the shared one by default.
--- @return string name
function M.cloner_profile_folder(catalogue)
	local folder = (catalogue or require("apps.cloner_core").load_families()).profile_folder
	assert(type(folder) == "string" and folder ~= "", "the App Cloner catalogue names no profile folder")
	return folder
end

--- The merge steps of every XDG base, one per former folder name, newest
--- first. An old entry whose destination is taken goes to
--- <base>/<app folder>/<backup folder>/<old folder>/, on the volume of that base.
--- @param config_paths table infra/config_paths (or a test double with the same bases).
--- @param catalogue table|nil The App Cloner catalogue; the shared one by default.
--- @return table plan
function M.plan(config_paths, catalogue)
	local name = AppDirs.linux.folder_name
	local plan = {}
	local data_home = config_paths.data_home()
	for _, base in ipairs({ config_paths.config_home(), config_paths.state_home(), data_home,
			config_paths.cache_home() }) do
		local root = base .. "/" .. name
		-- The App Cloner's clones move with their desktop entries and launchers
		-- (M.move_clones), never as a plain folder that would break them.
		local left = base == data_home and { M.cloner_profile_folder(catalogue) } or nil
		for _, legacy in ipairs(AppDirs.migration.former_linux) do
			plan[#plan + 1] = { from_dir = base .. "/" .. legacy, to_dir = root,
				backup_dir = root .. "/" .. AppDirs.migration.backup_folder .. "/" .. legacy, left = left }
		end
	end
	return plan
end

--- Rewrites every spelling of the old clone folder in one text.
--- @param text string
--- @param old string Old clone folder.
--- @param new string New clone folder.
--- @return string|nil rewritten Nil when the text does not name the new folder
---   afterwards or still names the old one (an escaped spelling it cannot follow).
local function retarget(text, old, new)
	local out = text:gsub(old:gsub("%p", "%%%0"), (new:gsub("%%", "%%%%")))
	if not out:find(new, 1, true) then return nil end
	-- The old name still ends a path component, unquoted or before a quote.
	for _, after in ipairs({ "/", "'", '"' }) do
		if out:find(old .. after, 1, true) then return nil end
	end
	return out
end

--- Moves one clone of an old data folder into the current one and points its
--- launcher and desktop entry at the moved folder. A clone whose files cannot
--- follow stays where it is, with a warning: its shortcut keeps working.
--- @param ctx table { from, to, backup, desktop, ports, report }
local function move_clone(ctx)
	local ports, report = ctx.ports, ctx.report
	if ports.exists(ctx.to) then
		-- A newer former folder already gave this clone its place: the older copy
		-- goes to the backup folder, its shortcut belongs to the newer one.
		if ports.exists(ctx.backup) then
			report.kept[#report.kept + 1] = { from = ctx.from, to = ctx.backup, reason = "backup_exists" }
			return
		end
		if not ports.make_dir(NativePath.dirname(ctx.backup)) then
			report.kept[#report.kept + 1] = { from = ctx.from, to = ctx.backup, reason = "parent_unavailable" }
			return
		end
		local saved, why = ports.rename(ctx.from, ctx.backup)
		if saved then
			report.backed_up[#report.backed_up + 1] = { from = ctx.from, to = ctx.backup, taken = ctx.to }
		else
			report.kept[#report.kept + 1] = { from = ctx.from, to = ctx.backup, reason = "rename_failed", detail = why }
		end
		return
	end
	local launcher = ctx.from .. "/launch.sh"
	local function keep(shortcut)
		report.clones_kept[#report.clones_kept + 1] = { from = ctx.from, shortcut = shortcut }
	end
	local launcher_text, desktop_text
	-- A file that is there but cannot be read may name the old folder: only an
	-- absent one has nothing to follow the clone.
	if ports.exists(launcher) then
		launcher_text = ports.read(launcher)
		if not launcher_text then return keep(launcher) end
	end
	if ports.exists(ctx.desktop) then
		desktop_text = ports.read(ctx.desktop)
		if not desktop_text then return keep(ctx.desktop) end
	end
	local new_launcher = launcher_text and retarget(launcher_text, ctx.from, ctx.to)
	local new_desktop = desktop_text and retarget(desktop_text, ctx.from, ctx.to)
	if (launcher_text and not new_launcher) or (desktop_text and not new_desktop) then
		keep(desktop_text and not new_desktop and ctx.desktop or launcher)
		return
	end
	if new_launcher and not ports.write(launcher, new_launcher) then return keep(launcher) end
	if not ports.make_dir(NativePath.dirname(ctx.to)) then
		if new_launcher then ports.write(launcher, launcher_text) end
		report.kept[#report.kept + 1] = { from = ctx.from, to = ctx.to, reason = "parent_unavailable" }
		return
	end
	local moved, why = ports.rename(ctx.from, ctx.to)
	if not moved then
		if new_launcher then ports.write(launcher, launcher_text) end
		report.kept[#report.kept + 1] = { from = ctx.from, to = ctx.to, reason = "rename_failed", detail = why }
		return
	end
	if new_desktop and not ports.write(ctx.desktop, new_desktop) then
		-- The shortcut still names the old folder: the clone goes back there.
		local back, back_error = ports.rename(ctx.to, ctx.from)
		if not back then
			-- The launcher keeps naming the new folder, which is where the clone is.
			report.kept[#report.kept + 1] = { from = ctx.to, to = ctx.from, reason = "restore_failed", detail = back_error }
			return
		end
		if new_launcher then ports.write(launcher, launcher_text) end
		return keep(ctx.desktop)
	end
	report.moved[#report.moved + 1] = { from = ctx.from, to = ctx.to }
end

--- Moves every App Cloner clone of every former data folder (newest first)
--- into the current data folder, retargeting its launcher and desktop entry,
--- then removes the emptied old folders (maintainer decision, 2026-12-17).
--- @param data_home string $XDG_DATA_HOME.
--- @param report table Core report; receives moved, backed_up, kept, removed and clones_kept rows.
--- @param ports table Native effects (exists, list, rename, make_dir, remove_empty_dir, read, write).
--- @param catalogue table|nil App Cloner catalogue (profile_folder, window_class_prefix); a test seam.
function M.move_clones(data_home, report, ports, catalogue)
	catalogue = catalogue or require("apps.cloner_core").load_families()
	report.clones_kept = report.clones_kept or {}
	local current = data_home .. "/" .. AppDirs.linux.folder_name
	for _, legacy in ipairs(AppDirs.migration.former_linux) do
		local old_root = data_home .. "/" .. legacy
		local old_clones = old_root .. "/" .. catalogue.profile_folder
		if ports.exists(old_clones) then
			local ids, list_error = ports.list(old_clones)
			if type(ids) ~= "table" then
				report.kept[#report.kept + 1] = { from = old_clones, to = current, reason = "list_failed",
					detail = list_error }
			else
				table.sort(ids)
				for _, id in ipairs(ids) do
					move_clone({ from = old_clones .. "/" .. id, to = current .. "/" .. catalogue.profile_folder .. "/" .. id,
						backup = current .. "/" .. AppDirs.migration.backup_folder .. "/" .. legacy .. "/"
							.. catalogue.profile_folder .. "/" .. id,
						desktop = data_home .. "/applications/" .. catalogue.window_class_prefix .. id .. ".desktop",
						ports = ports, report = report })
				end
			end
			for _, dir in ipairs({ old_clones, old_root }) do
				local left = ports.exists(dir) and ports.list(dir)
				if type(left) == "table" and #left == 0 and ports.remove_empty_dir(dir) then
					report.removed[#report.removed + 1] = dir
				end
			end
		end
	end
end

--- Settles the settings of the folders that moved: what a refused one names
--- goes back, and a setting already stored for the same folder names its old
--- path again.
--- @param report table Core report; receives relocated, restored and kept rows.
--- @param stored table Array of { row = { key, from, to }, holder } the store accepted.
--- @param refused table Array of the ones it refused.
--- @param returning table Set of the report rows that go back.
--- @param store table adapters.storage (set).
--- @param ports table Native effects.
local function settle_refusals(report, stored, refused, returning, store, ports)
	local function refuse(locator)
		report.kept[#report.kept + 1] = { from = locator.holder.from or locator.holder.from_dir,
			to = locator.holder.to or locator.holder.to_dir, reason = "refused", detail = locator.row.key }
	end
	-- Settings first: the storage they are written to may be among what goes back.
	for _, locator in ipairs(stored) do
		local held = Rows.held(report, locator.holder)
		local leaves = #held > 0
		for _, row in ipairs(held) do leaves = leaves and returning[row.entry] == true end
		if leaves then
			locator.reverted = store.set(locator.row.key, locator.row.from) == true
			if not locator.reverted then refuse(locator) end
		end
	end
	for _, locator in ipairs(refused) do
		Rows.move_back(report, locator.holder, ports)
		if locator.holder.from_dir then refuse(locator) end
	end
	for _, locator in ipairs(stored) do
		-- What could not come back is still where it went: so is its setting.
		if locator.reverted and #Rows.held(report, locator.holder) > 0 then
			locator.reverted = store.set(locator.row.key, locator.row.to) ~= true
		end
		if not locator.reverted then report.relocated[#report.relocated + 1] = locator.row end
	end
end

--- Points the bootstrap folder settings at where their folder moved.
---
--- A configuration or logs folder the user chose inside an old folder, or that
--- old folder itself, moved while storage.json still named the old path. When
--- the setting cannot be stored, what moved goes back to the path it names, and
--- a setting already stored for the same folder names its old path again. A
--- whole former folder also takes the bootstrap storage back with it, so the
--- daemon must not start on it: the refusal is a failure and the next start
--- retries.
--- @param report table Core report; receives relocated, restored and kept rows.
--- @param plan table The plan the report comes from.
--- @param storage table|nil adapters.storage (get, set); loaded only after a move.
--- @param ports table Native effects.
local function follow_locators(report, plan, storage, ports)
	report.relocated, report.restored = {}, report.restored or {}
	if #report.moved + #report.backed_up + #report.removed == 0 then return end
	-- Loaded after the moves: its path is the default folder that now holds
	-- the moved storage.json.
	local store = storage or require("core.fs.adapters.storage")
	local stored, refused, returning = {}, {}, {}
	for _, key in ipairs(require("settings.engine.paths").LOCATOR_STORAGE_KEYS) do
		local value = store.get(key, nil)
		local target, holder = nil, nil
		if type(value) == "string" and value:sub(1, 1) == "/" then target, holder = Core.relocated(report, value, plan) end
		if target then
			local locator = { row = { key = key, from = value, to = target }, holder = holder }
			if store.set(key, target) then
				stored[#stored + 1] = locator
			else
				refused[#refused + 1] = locator
				for _, held in ipairs(Rows.held(report, holder)) do returning[held.entry] = true end
			end
		end
	end
	settle_refusals(report, stored, refused, returning, store, ports)
end

--- Runs the migration and prepares the cache folder.
--- @param options table|nil { config_paths, ports, storage } test seams; defaults are the real ones.
--- @return table report The shared core report, logged later by log().
function M.run(options)
	options = options or {}
	local config_paths = options.config_paths or require("settings.engine.paths")
	local ports = options.ports or M.native_ports()
	local plan = M.plan(config_paths, options.cloner_catalogue)
	local report = Core.apply(plan, ports)
	M.move_clones(config_paths.data_home(), report, ports, options.cloner_catalogue)
	follow_locators(report, plan, options.storage, ports)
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

--- Tells the user, in their language, which clone stayed in its old folder.
--- @param report table Report returned by run().
--- @param send function|nil Test seam: send(text); defaults to the notifier.
function M.notify_clones_kept(report, send)
	local i18n = require("core.i18n.engine.i18n")
	pcall(i18n.init)
	local ok, template = pcall(i18n.get, "apps.cloner.migration_shortcut_kept")
	if not ok or type(template) ~= "string" then template = "apps.cloner.migration_shortcut_kept" end
	for _, row in ipairs(report.clones_kept or {}) do
		local values = { row.from, row.shortcut }
		local text = template:gsub("{([12])}", function(index) return values[tonumber(index)] end)
		if send then send(text) else pcall(require("platform.system.notifier").send, text) end
	end
end

--- Logs a report through the started logger.
--- @param logger table Logger with info and warn.
--- @param report table Report returned by run().
function M.log(logger, report)
	Core.log_report(logger, LOG, report)
	for _, entry in ipairs(report.relocated or {}) do
		logger.info(LOG, "The bootstrap setting %s now names %s, where %s moved.", entry.key, entry.to, entry.from)
	end
	for _, row in ipairs(report.clones_kept or {}) do
		logger.warn(LOG, "Left the App Cloner clone %s in place: %s could not be pointed at its new folder.",
			row.from, row.shortcut)
	end
	if #(report.clones_kept or {}) > 0 then M.notify_clones_kept(report) end
	if report.cache_ready == false then
		logger.warn(LOG, "The cache folder could not be created; update checks will not be conditional.")
	end
end

return M
