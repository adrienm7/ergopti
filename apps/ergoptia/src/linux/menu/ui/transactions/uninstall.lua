--- menu/ui/transactions/uninstall.lua

--- ==============================================================================
--- MODULE: Linux Menu Uninstallation
--- DESCRIPTION:
--- Hands a confirmed removal to an independent worker, then asks the daemon to
--- finish its normal shutdown. The worker waits for that exact process before
--- invoking the package manager or removing installer-owned standalone files.
--- A local version run from source has nothing to remove: the About row is
--- grayed there, and a click that still arrives does nothing.
---
--- The confirmation names where the settings, metrics, logs, cache and
--- credentials are kept, then asks whether to keep them (the default) or to
--- erase them too. The worker erases them only after the removal succeeded,
--- once the daemon no longer writes there, and reports what it left behind.
--- ==============================================================================

local M = {}
local WindowTitles = require("core.ui._generated.window_titles")

local ShellRunner = require("core.process.adapters.shell_runner")
local Paths = require("core.fs.engine.paths")
local Installation = require("core.lifecycle.engine.installation")
local Logger = require("core.logger.engine.shim")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "menu.ui.transactions.uninstall"

--- Reads one complete file without treating a missing file as empty content.
--- @param path string
--- @return string|nil
local function read_file(path)
	local opened, file = pcall(io.open, path, "rb")
	if not opened or not file then return nil end
	local read_ok, value = pcall(file.read, file, "*a")
	local close_ok, closed = pcall(file.close, file)
	if not read_ok or type(value) ~= "string" or not close_ok or closed ~= true then return nil end
	return value
end

--- The folders the erase-everything choice removes, and the texts naming them.
--- Each comes from its path owner; uninstall.sh revalidates every one.
--- @param paths table settings.engine.paths, or a test double.
--- @return table { personal, logs, internal, folders }
function M.data_locations(paths)
	local locations = {
		personal = { paths.get_config_dir(), paths.data() },
		logs = paths.get_logs_dir(),
		internal = { paths.state(), paths.cache() },
		folders = {},
	}
	local candidates = { locations.personal[1], locations.personal[2], locations.logs,
		locations.internal[1], locations.internal[2] }
	for _, folder in ipairs(candidates) do
		if type(folder) ~= "string" or folder:sub(1, 1) ~= "/" then
			error("uninstall.data_locations: every data folder must be absolute", 2)
		end
	end
	-- A folder inside another one goes with it: the default logs folder is the
	-- "logs" child of the state folder, a name the worker would rightly refuse.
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

--- Fills the {n} placeholders of a translated text; values are data, never templates.
--- @param text string
--- @param values table
--- @return string
local function fill(text, values)
	return (tostring(text):gsub("{([1-9])}", function(index) return values[tonumber(index)] end))
end

--- The uninstall.sh arguments of the erase-everything choice.
--- @param locations table data_locations' answer.
--- @param incomplete string Localized text whose {1} receives what is left.
--- @return string Shell-quoted arguments, each with a leading space.
local function erase_arguments(locations, incomplete)
	local quote = ShellRunner.quote
	local AppDirs = require("core.fs._generated.app_dirs")
	local names = { AppDirs.linux.folder_name }
	for _, former in ipairs(AppDirs.migration.former_linux) do names[#names + 1] = former end
	local secrets = require("ai.engine.settings.api_token_store").APPLICATION_ATTRIBUTES
	local out = " --erase-names " .. quote(table.concat(names, ":"))
		.. " --erase-secrets " .. quote(secrets[1]) .. " " .. quote(secrets[2])
		.. " --erase-incomplete " .. quote(incomplete)
	for _, folder in ipairs(locations.folders) do out = out .. " --erase-data " .. quote(folder) end
	return out
end

--- Requests removal after the menu's own localized confirmation.
--- @param opts table { confirm, fail, quit, title, confirmation, failure,
---   missing_program }; missing_program is the localized message whose {1} the
---   script replaces by the program an exit 69 reports missing; tests
---   also pass root, version_source, run, read and getenv.
--- @return boolean launched
function M.run(opts)
	local root = opts.root or Paths.driver_root()
	local run = opts.run or ShellRunner.run
	local read = opts.read or read_file
	local getenv = opts.getenv or os.getenv
	local quote = ShellRunner.quote
	if Installation.is_source_run(root, opts.version_source) then
		-- No failure dialog: the row already says there is nothing to remove.
		Logger.info(LOG, "Uninstall ignored: this is a local version run from source, with nothing to remove.")
		return false
	end
	local layout = Installation.layout(root)
	local prefix = layout.prefix
	if not layout.system and not prefix then
		opts.fail(opts.failure)
		return false
	end
	local command = "/bin/bash " .. quote(root .. "/uninstall.sh")
	if prefix then command = command .. " --prefix " .. quote(prefix) end
	if not run(command .. " --check") then
		opts.fail(opts.failure)
		return false
	end
	local i18n = opts.i18n or require("core.i18n.engine.i18n")
	local resolved, locations = pcall(M.data_locations, opts.paths or require("settings.engine.paths"))
	if not resolved then
		Logger.error(LOG, "Uninstall refused: %s.", tostring(locations))
		opts.fail(opts.failure)
		return false
	end
	if not opts.confirm(opts.title, fill(opts.confirmation, {
		table.concat(locations.personal, "\n"), locations.logs, table.concat(locations.internal, "\n"),
		i18n.get("dialog.uninstall.credentials_secret_service"),
	})) then return false end
	-- The safe answer is the default: Enter, Escape or closing the window keeps the data.
	local ask = opts.ask or function(title, text, ok_label, cancel_label, default_cancel)
		local Dialogs = require("menu.ui.builder.dialogs")
		return Dialogs.ask_yes_no(title, Dialogs.plain_markup(text), ok_label, cancel_label, default_cancel)
	end
	local erase = ask(opts.title, i18n.get("dialog.uninstall.erase_question"),
		i18n.get("dialog.uninstall.erase_all"), i18n.get("dialog.uninstall.keep_data"), true)
	if erase == nil then
		opts.fail(opts.failure)
		return false
	end
	Logger.info(LOG, "Uninstall confirmed; personal data %s.", erase and "will be erased" or "kept")
	local stat = read("/proc/self/stat") or ""
	local pid, fields = stat:match("^(%d+) %(.+%) (.+)$")
	local values = {}
	for value in (fields or ""):gmatch("%S+") do values[#values + 1] = value end
	local started = values[20]
	if not pid or not started or not started:match("^%d+$") then
		opts.fail(opts.failure)
		return false
	end
	command = command .. " --yes --wait-owner " .. quote(pid .. ":" .. started)
		.. " --gui " .. quote(WindowTitles.compose(opts.title)) .. " " .. quote(opts.failure)
		.. " " .. quote(opts.missing_program)
	if erase then command = command .. erase_arguments(locations, i18n.get("dialog.uninstall.erase_incomplete")) end
	if run(SystemCommands.path("systemctl") .. " --user show-environment >/dev/null 2>&1") then
		local launcher = SystemCommands.path("systemd-run") .. " --user --collect --quiet --service-type=exec --unit="
			.. quote("ergopti-uninstall-" .. pid .. "-" .. started)
		for _, key in ipairs({ "DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS" }) do
			local value = getenv(key)
			if value and value ~= "" then launcher = launcher .. " --setenv=" .. quote(key .. "=" .. value) end
		end
		command = launcher .. " " .. command
	else
		if not SystemCommands.has("setsid") then
			opts.fail(opts.failure)
			return false
		end
		-- There is no service control group to escape on this desktop. setsid
		-- keeps removal alive when the tray's session leader exits.
		command = SystemCommands.path("setsid") .. " " .. command .. " </dev/null >/dev/null 2>&1 &"
	end
	if not run(command) then
		opts.fail(opts.failure)
		return false
	end
	opts.quit()
	return true
end

return M
