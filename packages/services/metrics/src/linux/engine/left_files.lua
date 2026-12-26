--- metrics/engine/left_files.lua

--- ==============================================================================
--- MODULE: Files A Killed Daemon Left Behind (Linux)
--- DESCRIPTION:
--- The metrics write a few files that live only as long as one job: the staging
--- of the saved Studio read and of the app categories, the regeneration of this
--- computer's ledger, and the work folder of a statistics copy. A daemon that
--- is killed leaves them, and they hold what the user typed or did. They are
--- removed at the next start, when the history is purged and when the metrics
--- are turned off.
---
--- FEATURES & RATIONALE:
--- 1. Exact names only: each file is named from the path it stages for, so
---    nothing of the user's is matched.
--- 2. A copy's work folder carries the process that owns it
---    (core/lifecycle/engine/stage_owner.lua), so a copy under way is kept.
---    A folder without an owner is one an earlier version left.
--- 3. The ledger's regeneration is only removed at a start, before the ledger
---    begins: later on the file may be the one this daemon is writing.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Paths = require("settings.engine.paths")

local LOG = "metrics.engine.left_files"

local WORK_PREFIX = "transfer-"

--- The name of a new work folder of this process.
--- @param suffix string Random hexadecimal text.
--- @return string name
function M.work_folder_name(suffix)
	local pid, start = require("core.lifecycle.engine.stage_owner").identity()
	return string.format("%s%s-%s-%s", WORK_PREFIX, pid, start, suffix)
end

--- Whether a cache entry is a work folder no running process owns.
--- @param name string
--- @return boolean
local function left_work_folder(name)
	local pid, start = name:match("^transfer%-(%d+)%-(%d+)%-%x+$")
	if pid then return require("core.lifecycle.engine.stage_owner").owner_gone(pid, start) end
	return name:match("^transfer%-%x+$") ~= nil
end

--- Removes the work folders of copies no running process owns.
--- @return boolean removed True when none remains.
local function sweep_work_folders()
	local cache = Paths.cache()
	-- entries() raises in a runtime without its directory functions
	local listed, entries, message, code = pcall(require("core.fs.engine.native_directory").entries, cache)
	if not listed then entries, message, code = nil, entries, nil end
	if not entries then
		if code == "ENOENT" then return true end
		Logger.error(LOG, "The cache folder could not be listed for left statistics copies: %s.", tostring(message))
		return false
	end
	local removed = true
	for _, entry in ipairs(entries) do
		if left_work_folder(entry.name) then
			local Shell = require("core.process.adapters.shell_runner")
			local rm = require("core.process.engine.system_commands").path("rm")
			if Shell.exec_checked(rm .. " -rf " .. Shell.quote(cache .. "/" .. entry.name)) == true then
				Logger.info(LOG, "Removed the work folder a stopped statistics copy left.")
			else
				Logger.error(LOG, "A left statistics copy could not be removed: %s.", entry.name)
				removed = false
			end
		end
	end
	return removed
end

--- Removes the named files and the left work folders.
--- @param options table As M.sweep takes them.
--- @return boolean removed
local function sweep(options)
	local delete = require("core.fs.adapters.file_system").delete
	local files = { require("metrics.engine.apps.category_file").path() .. ".tmp" }
	if options.store then
		files[#files + 1] = require("metrics.engine.view.studio_ngrams").snapshot_path(options.store) .. ".tmp"
	end
	if options.ledger then files[#files + 1] = options.ledger .. "/data.sql.rebuild" end
	local removed = true
	for _, path in ipairs(files) do
		if delete(path) ~= true then removed = false end
	end
	return sweep_work_folders() and removed
end

--- Removes what stopped jobs left. It never raises: it runs inside the start and
--- the metrics switch, which must hold whatever a folder refuses.
--- @param options table {
---   store = string|nil: metrics.sqlite, beside which the Studio read is staged,
---   ledger = string|nil: this computer's by_device folder, at a start only }
--- @return boolean removed True when none of them remains.
function M.sweep(options)
	local called, removed = pcall(sweep, options)
	if called then return removed end
	Logger.error(LOG, "Left metrics files could not be checked: %s.",
		require("diagnostics.engine.reports.error_description").describe(removed))
	return false
end

return M
