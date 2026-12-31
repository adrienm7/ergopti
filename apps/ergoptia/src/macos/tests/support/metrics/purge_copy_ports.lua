--- tests/support/metrics/purge_copy_ports.lua

--- ==============================================================================
--- MODULE: Safety Copy Ports Of The Purge Child
--- DESCRIPTION:
--- Gives a run of purge_ledger_child.lua the real transfer host over a folder
--- the user chose: its state file is kept across runs, the vault answers as the
--- plan says and every notice is recorded. The copy is an archive in clear of the
--- same files: what a purge leaves in it can be read back (World.copied).
--- ==============================================================================

local M = {}

local lfs = require("lfs")
local Vault = require("tests.lua.metrics.open_vault")
local quote = require("core.text.engine.utils_core").shell_quote

-- Seconds the clock of the run is ahead
local ahead = 0

--- Runs a program to its end, then answers its owner.
local function spawn(executable, arguments, on_exit)
	return { start = function()
		local command = executable
		for _, value in ipairs(arguments) do command = command .. " " .. quote(value) end
		local pipe = assert(io.popen(command .. " 2>/dev/null", "r"))
		local output = pipe:read("a")
		on_exit(pipe:close() and 0 or 1, output, "")
		return true
	end }
end

-- Archives the device folders beside the copy, then puts it in place, as the real job does.
local ARCHIVE = 'tar -cf "$2.part" -C "$1/by_device" . && mv "$2.part" "$2"'

--- Installs the ports, before the log manager is loaded.
--- @param world table { plan, outcome, metrics_dir, temporary, stop_here }
function M.install(world)
	local plan, outcome = world.plan, world.outcome
	outcome.copies, outcome.notices = 0, {}
	local time = os.time
	os.time = function(...) return select("#", ...) > 0 and time(...) or time() + ahead end
	local support = os.getenv("HOME") .. "/" .. require("core.fs._generated.app_dirs").macos.support_relative
	assert(os.execute("mkdir -p " .. quote(support)))
	local Paths = require("settings.engine.paths")
	Paths.metrics_dir = function() return world.metrics_dir end
	Paths.get_config_dir = function() return world.temporary .. "/config-" .. plan.device .. "/" end
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(executable, arguments, on_exit)
		if executable ~= "/bin/sh" then return spawn("true", {}, on_exit) end
		outcome.copies = outcome.copies + 1
		if plan.stop_at_copy then world.stop_here() end
		return spawn(executable, arguments, on_exit)
	end }
	package.loaded["metrics.engine.privacy.vault"] = { keyring = function()
		return { state = function() return plan.vault_locked and "locked" or "unlocked" end,
			active = function() if not plan.vault_locked then return Vault.KEY, Vault.ID end end }
	end }
	package.loaded["settings.engine.backup.backup_job"] = { new = function(ports)
		return { save = function(request, on_done)
			ports.run(ARCHIVE, { world.metrics_dir, request.path }, function(ok)
				if ok then return on_done({}) end
				on_done(nil, "failed")
			end)
		end }
	end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["core.ui.engine.dialog_util"] = setmetatable({}, { __index = function()
		return function() error("a modal dialog opened by itself") end
	end })
	package.loaded["core.ui.engine.notifications"] = { notify = function(_, body)
		outcome.notices[#outcome.notices + 1] = body
		return true
	end }
	local FileSystem = package.loaded["core.fs.adapters.file_system"]
	local write = FileSystem.write
	FileSystem.write = function(path, text)
		if plan.refuse_copy_state and path:find(support, 1, true) == 1 then return false end
		return write(path, text)
	end
end

local function backup() return require("metrics.adapters.transfer_host").service().backup end

--- Chooses the folder and makes the first copy, as the menu's command does.
function M.first_copy(world)
	local Data = require("metrics.engine.privacy.vault_data")
	assert(require("metrics.engine.journal.sqlite_writer").set_meta(Data.migration.ledger_meta, Vault.ID))
	local handle = assert(io.open(world.metrics_dir .. "/" .. Data.file.name, "wb"))
	handle:write("wrapped key")
	handle:close()
	assert(backup().set_folder(world.temporary .. "/cloud"))
	local result
	backup().now(function(answer) result = answer end)
	assert(result and result.ok, "the first copy must be made: " .. tostring(result and result.reason))
	world.outcome.copies = 0
end

--- Lets the pause before the next try pass.
function M.later() ahead = require("metrics.engine.privacy.vault_data").backup.purge_retry_seconds end

--- Puts the folder back, then lets the pause pass.
function M.plug(world)
	assert(os.rename(world.temporary .. "/cloud.away", world.temporary .. "/cloud"))
	M.later()
end

--- Records what is still owed at the end of a run.
function M.observe(world)
	world.outcome.owed = backup().owes_refresh()
	world.outcome.folder_made = lfs.attributes(world.temporary .. "/cloud") ~= nil
end

return M
