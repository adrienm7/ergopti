--- tests/e2e/boot/installed_runtime.lua

--- ==============================================================================
--- MODULE: Installed Karabiner Runtime of the E2E Mac
--- DESCRIPTION:
--- Models a Mac on which Ergopti's own Karabiner runtime is installed and
--- approved (ADR 011), so a boot scenario exercises the production owner, its
--- activation rule, the deployed rules and the lease. Without it the runtime is
--- absent, as on a first start.
---
--- FEATURES & RATIONALE:
--- 1. Machine Facts, Not A Fake Owner: the installed files, the verified
---    artifact and the answers of the system's commands are the ones the
---    production admission reads. Nothing between them is replaced.
--- 2. One Native Edge: the physical capture needs the launcher's compiled
---    module, so its port is the only double; it admits its stream at once.
--- ==============================================================================

local M = {}

local KePaths = require("keyboard.adapters.karabiner.ke_paths")

local CAPTURE_PORT = "diagnostics.adapters.runtime_capture_port"
local UNKNOWN_SERVICE_STATUS = 113
local EXECUTABLE = "#!/bin/sh\n"

--- Writes the files the administrator install leaves on the machine.
--- @param machine_root string Root the system folders resolve in.
--- @param write function fn(path, content) creating the file and its folder.
function M.install(machine_root, write)
	local owned = KePaths.OWNED
	for _, path in ipairs({ owned.CLI, owned.CORE_SERVICE, owned.CONSOLE }) do write(machine_root .. path, EXECUTABLE) end
	write(machine_root .. owned.CORE_JOB_FILE, "<plist/>\n")
end

--- The rules Ergopti's own runtime reads, on this Mac.
--- @param home string The private HOME.
--- @return string path
function M.config_file(home)
	return (KePaths.OWNED.CONFIG_FILE:gsub("^~", home, 1))
end

--- Answers the read-only commands of the runtime's admission.
--- @param path string Executable.
--- @param args table Arguments.
--- @param exists function fn(path) -> boolean, on the machine.
--- @return table|nil answer { code, stdout } or nil for another command.
function M.answer(path, args, exists)
	if path == "/bin/launchctl" and args[1] == "print" then
		return { code = exists(KePaths.OWNED.CORE_JOB_FILE) and 0 or UNKNOWN_SERVICE_STATUS }
	end
	if path == "/usr/bin/systemextensionsctl" and args[1] == "list" then
		local version = assert(require("diagnostics.adapters.runtime_owner_ports").virtual_hid_extension_version(),
			"the runtime manifest pins no driver")
		return { code = 0, stdout = "1 extension(s)\n--- com.apple.system_extension.driver_extension\n"
			.. "enabled\tactive\tteamID\tbundleID (version)\tname\t[state]\n"
			.. "*\t*\tG43BCU2T37\torg.pqrs.Karabiner-DriverKit-VirtualHIDDevice (" .. version .. "/" .. version .. ")\t"
			.. "org.pqrs.Karabiner-DriverKit-VirtualHIDDevice\t[activated enabled]\n" }
	end
	-- The user's own Karabiner is installed but not running.
	if path == "/usr/bin/pgrep" and #args == 2 and args[1] == "-f"
		and args[2] == require("keyboard.adapters.karabiner.coexistence").PROCESS_PATTERN then
		return { code = 1, stdout = "" }
	end
	if path == "/usr/bin/cmp" then return { code = 0 } end
	return nil
end

--- Puts the verified artifact an install leaves in Ergopti's own folder.
--- @param home string The private HOME.
--- @param write function fn(path, content).
local function keep_artifact(home, write)
	local ArtifactFetch = require("keyboard.adapters.runtime.artifact_fetch")
	local pin = require("vendor.remap-runtime.manifest").runtime
	local folder = ArtifactFetch.home_for(pin.version):gsub("^~", home, 1)
	for _, product in ipairs(ArtifactFetch.PRODUCTS) do write(folder .. "/payload/" .. product, EXECUTABLE) end
	write(folder .. "/receipt", pin.sha256 .. "\n")
end

--- Stands for the launcher's physical capture on a Mac with the runtime. The
--- owner builds its ports before it looks for the artifact, so the artifact is
--- written there, once the driver has loaded its own modules in its own order.
--- @param options table { home, exists, write }.
function M.bind_capture(options)
	if not options.exists(KePaths.OWNED.CORE_JOB_FILE) then return end
	package.preload[CAPTURE_PORT] = function()
		local file = assert(package.searchpath(CAPTURE_PORT, package.path))
		local port = dofile(file)
		port.new = function()
			keep_artifact(options.home, options.write)
			local state = "stopped"
			return {
				on_lost = function() end,
				start = function() state = "admitted"; return true end,
				status = function() return { state = state } end,
				stop = function(on_settled)
					state = "stopped"
					if on_settled then on_settled(true) end
					return true
				end,
				closed = function() return state == "stopped" end,
			}
		end
		return port
	end
end

return M
