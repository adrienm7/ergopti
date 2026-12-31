--- menu/ui/transactions/uninstall.lua

--- ==============================================================================
--- MODULE: Application Uninstall Action
--- DESCRIPTION:
--- Confirms removal of the exact bundled application and hands it to a native
--- worker. The worker requires both explicit authorization and a clean kernel
--- observation of the driver's exit before it may move the app to the Trash.
---
--- The confirmation names where the settings, logs, cache and credentials are
--- kept, then offers to keep them (the default) or to erase them too. Erasing
--- is done by the same worker after the bundle is gone, because the driver
--- writes its logs and metrics until its last moment.
--- ==============================================================================

local M = {}
local owner = nil

--- Removes the trailing slashes a resolved folder carries.
--- @param path string Absolute folder.
--- @return string
local function bare(path)
	local trimmed = tostring(path):gsub("/+$", "")
	return trimmed
end

--- Folders the erase-everything choice removes, and the texts that name them.
--- Each comes from its path owner; the worker revalidates every one of them.
--- @param paths table settings.engine.paths, or a test double.
--- @param home string|nil The HOME of this session.
--- @return table { config, logs, internal = { support, cache }, folders }
function M.data_locations(paths, home)
	if type(home) ~= "string" or home:sub(1, 1) ~= "/" then
		error("uninstall.data_locations: an absolute HOME is required", 2)
	end
	local AppDirs = require("core.fs._generated.app_dirs")
	local root = bare(home)
	local support = root .. "/" .. AppDirs.macos.support_relative
	local locations = {
		config = bare(paths.get_config_dir()),
		logs = bare(paths.get_logs_dir()),
		internal = { support, bare(paths.cache_dir()) },
		folders = {},
	}
	local candidates = { locations.config, locations.logs, support, locations.internal[2],
		root .. "/Library/Application Support/" .. AppDirs.owned_runtime.macos_folder_name }
	-- A folder inside another one goes with it, and each folder is named once.
	for index, folder in ipairs(candidates) do
		local covered = false
		for other_index, other in ipairs(candidates) do
			if other_index ~= index and (folder:sub(1, #other + 1) == other .. "/"
				or (other == folder and other_index < index)) then
				covered = true
			end
		end
		if not covered then locations.folders[#locations.folders + 1] = folder end
	end
	return locations
end

--- Asks whether to keep the personal data (the default) or erase it too.
--- @return string|nil "keep", "erase", or nil when the user cancels.
local function choose_data_policy(dialog, i18n, title)
	local keep, erase = i18n.get("dialog.uninstall.keep_data"), i18n.get("dialog.uninstall.erase_all")
	local picked = dialog.choose(title, i18n.get("dialog.uninstall.erase_question"), { keep, erase },
		i18n.get("button.cancel"), keep)
	if picked == 1 then return "keep" end
	if picked == 2 then return "erase" end
	return nil
end

--- Starts one confirmed uninstall transaction without blocking the run loop.
--- @param deps table|nil Injectable menu and native process capabilities.
--- @return boolean accepted
function M.run(deps)
	if owner then return false end
	deps = deps or {}
	local logger = deps.logger or require("core.logger.engine.logger")
	-- On a source run the About row is greyed and names why, so a click that
	-- still arrives does nothing: logged, with no failure dialog for a removal
	-- that was never possible.
	local updater = deps.updater or require("updater.engine")
	if updater.is_local_source() then
		logger.info("menu.ui.transactions.uninstall", "Uninstall ignored: this is a local version run from source, with nothing to remove.")
		return false
	end
	local lifecycle = deps.lifecycle or require("core.lifecycle.engine.shutdown.termination_coordinator")
	if lifecycle.is_pending() then return false end
	local i18n = deps.i18n or require("core.i18n.engine.i18n")
	local dialog = deps.dialog or require("core.ui.engine.dialog_util")
	local resolver = deps.resolver or require("keyboard.adapters.karabiner.lease_helper")
	local shell = deps.shell or require("core.process.adapters.shell_runner")
	local title = i18n.get("menu.global.uninstall")
	local failure = i18n.get("dialog.uninstall.failed")
	local transaction = { buffer = "", phase = "confirming" }
	owner = transaction
	local function fail(detail)
		if owner ~= transaction then return end
		owner = nil
		if transaction.task then transaction.task.terminate() end
		logger.error("menu.ui.transactions.uninstall", "Uninstall refused: %s.", tostring(detail))
		dialog.block_alert(title, failure, i18n.get("button.ok"), nil, "critical")
	end
	local executable, detail, environment = resolver.resolve()
	if not executable then fail(detail); return false end
	local resolved, locations = pcall(M.data_locations,
		deps.paths or require("settings.engine.paths"), (deps.getenv or os.getenv)("HOME"))
	if not resolved then fail(locations); return false end
	local remove = i18n.get("button.remove")
	local confirmation = i18n.format("dialog.uninstall.confirm_with_locations",
		locations.config, locations.logs, table.concat(locations.internal, "\n"),
		i18n.get("dialog.uninstall.credentials_keychain"))
	if dialog.block_alert(title, confirmation, remove, i18n.get("button.cancel"), "warning") ~= remove then
		owner = nil
		return false
	end
	local asked, policy = pcall(choose_data_policy, dialog, i18n, title)
	if not asked then fail(policy); return false end
	if policy == nil then
		owner = nil
		return false
	end
	if lifecycle.is_pending() then fail("another terminal transaction is pending"); return false end
	local arguments = { "--uninstall", title, failure }
	if policy == "erase" then
		arguments = { "--uninstall-erase-all", title, failure, i18n.get("dialog.uninstall.erase_incomplete") }
		for _, folder in ipairs(locations.folders) do arguments[#arguments + 1] = folder end
	end
	logger.info("menu.ui.transactions.uninstall", "Uninstall confirmed; personal data %s.",
		policy == "erase" and "will be erased" or "kept")
	transaction.phase = "preparing"
	transaction.task = shell.spawn(executable, arguments, function(code)
		if owner == transaction then fail("native worker exited with status " .. tostring(code)) end
	end, function(_, stdout)
		if owner ~= transaction then return false end
		transaction.buffer = transaction.buffer .. (stdout or "")
		if #transaction.buffer > 128 then fail("invalid native protocol"); return false end
		while transaction.buffer:find("\n", 1, true) do
			local line, remaining = transaction.buffer:match("^([^\n]*)\n(.*)$")
			transaction.buffer = remaining
			if line == "READY" and transaction.phase == "preparing" then
				transaction.phase = "authorizing"
				if not transaction.task.set_input("COMMIT\n") then
					fail("native authorization write failed"); return false
				end
			elseif line == "ACK" and transaction.phase == "authorizing" then
				transaction.phase = "exiting"
				logger.info("menu.ui.transactions.uninstall", "Confirmed uninstall handed to the native exit observer.")
				-- Authorization alone never removes the app: the native worker also
				-- requires exit status zero. The quit watchdog uses a non-zero status
				-- if fencing or any teardown stage fails, so that path retains the app.
				if lifecycle.request_user_exit("menu_uninstall") ~= true then
					fail("controlled exit was refused"); return false
				end
			else
				fail("unexpected native protocol state"); return false
			end
		end
		return true
	end, environment)
	if not transaction.task.start() then fail("native worker could not start"); return false end
	return true
end

return M
