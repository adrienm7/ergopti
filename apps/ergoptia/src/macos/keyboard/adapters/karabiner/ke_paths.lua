--- keyboard/adapters/karabiner/ke_paths.lua

--- ==============================================================================
--- MODULE: Karabiner Runtime Paths
--- DESCRIPTION:
--- Absolute paths of Ergopti's own Karabiner runtime (ADR 011), and the few of
--- the user's own Karabiner-Elements the driver still asks about or cleans,
--- declared exactly once.
---
--- FEATURES & RATIONALE:
--- 1. Single Source: the command line tool was once written out three times,
---    and Karabiner v15.7 renamed one binary in the same directory. A rename
---    that reaches two of four copies is a driver that reports its runtime as
---    installed while being unable to talk to it.
--- 2. No Fallbacks: these paths are the install locations and are not
---    configurable. A missing binary is reported by the caller that needs it,
---    loudly, rather than silently substituted here.
--- 3. The User's Karabiner Is Not Ours: only the helper its own « Quit » runs
---    and the configuration older builds merged rules into are named here.
--- ==============================================================================

local Identifiers = require("core.text.engine.identifiers")
local AppDirs = require("core.fs.engine.app_dirs")
local M = {}

-- The package root of the user's own Karabiner-Elements.
local KARABINER_ELEMENTS_DIR = "/Library/Application Support/org.pqrs/Karabiner-Elements/"

--- The helper through which Karabiner-Elements registers, unregisters and asks
--- about its own user agents (`running`, `unregister-core-agents`). It is the
--- exact tool Karabiner's own « Quit Karabiner-Elements » runs, so it is the only
--- way the default-on « close other Karabiner instances » option (ADR 011) asks
--- the official application to quit. It was read at v16.0.0 and at the revision
--- the owned runtime is built from.
M.NON_PRIVILEGED_AGENTS = KARABINER_ELEMENTS_DIR
	.. "Karabiner-Elements Non-Privileged Agents v2.app/Contents/MacOS/Karabiner-Elements Non-Privileged Agents v2"

--- The user's own Karabiner-Elements configuration, as a tilde path for the
--- FileSystem port to expand. Read only to remove the rules builds older than
--- the owned runtime merged into it (keyboard/engine, retire_shared_rules).
--- @return string path
function M.user_config_file()
	return "~/.config/karabiner/karabiner.json"
end

-- The owned runtime is compiled with two folder names (app_dirs owned_runtime):
-- its root-owned system tree is the application's own name, its per-user
-- configuration home stays in the Ergopti data root.
local OWNED_FOLDER = AppDirs.owned_runtime.macos_folder_name
local OWNED_RUNTIME_DIR = "/Library/Application Support/" .. AppDirs.owned_runtime.macos_system_folder_name .. "/Runtime"
local OWNED_CONFIG_HOME = "~/Library/Application Support/" .. OWNED_FOLDER
local OWNED_CONFIG_DIR = OWNED_CONFIG_HOME .. "/" .. AppDirs.owned_runtime.macos_user_config_folder
local SUPPORT_HOME = "~/" .. AppDirs.macos.support_relative

local FORMER_RUNTIME_DIRS = {}
for index, name in ipairs(AppDirs.owned_runtime.macos_former_system_folder_names) do
	FORMER_RUNTIME_DIRS[index] = "/Library/Application Support/" .. name
end

--- Everything the owned runtime puts on disk. The runtime directory and the
--- launchd labels are the ones the Swift installer writes
--- (OwnedRuntimeCoreServiceOwner.swift); the CLI and Console names are the
--- products of tools/build/owned_runtime_product_build.py. The configuration
--- lives under the user's Library so that the runtime's Console process, started
--- with XDG_CONFIG_HOME set to CONFIG_HOME, reads a complete file Ergopti owns
--- and never the user's ~/.config/karabiner.
M.OWNED = {
	RUNTIME_DIR = OWNED_RUNTIME_DIR,
	-- The folders of the runtimes before the application-named one, which the
	-- install's administrator shell retires (UninstallWorker.swift formerFolders).
	FORMER_DIRS = FORMER_RUNTIME_DIRS,
	CLI = OWNED_RUNTIME_DIR .. "/bin/ergoptia_remap_cli",
	CORE_SERVICE = OWNED_RUNTIME_DIR .. "/Ergoptia-Remap-Core.app/Contents/MacOS/Ergoptia-Remap-Core",
	CONSOLE = OWNED_RUNTIME_DIR .. "/Ergoptia-Remap-Console.app/Contents/MacOS/Ergoptia-Remap-Console",
	CORE_JOB_FILE = "/Library/LaunchDaemons/" .. Identifiers.service_labels.macos_core .. ".plist",
	CORE_LABEL = Identifiers.service_labels.macos_core,
	VIRTUAL_HID_LABEL = Identifiers.service_labels.macos_virtual_hid,
	CONFIG_HOME = OWNED_CONFIG_HOME,
	CONFIG_FILE = OWNED_CONFIG_DIR .. "/karabiner.json",
	-- The downloaded, verified runtime artifact, one folder per pinned version
	-- (keyboard/adapters/runtime/artifact_fetch.lua). Never /Applications.
	ARTIFACT_HOME = SUPPORT_HOME .. "/RemapRuntime",
	-- The last confirmed install attempt and what became of it, so a launch that
	-- still finds the runtime blocked explains it instead of looping
	-- (ai/ui/owned_runtime_install.lua).
	INSTALL_JOURNAL = SUPPORT_HOME .. "/RemapRuntime/install-attempt",
	-- Written when Ergopti closed the user's own Karabiner, cleared once it was
	-- given back (keyboard/adapters/runtime/activation.lua).
	CLOSED_OTHER_MARKER = OWNED_CONFIG_DIR .. "/closed-other-karabiner",
}

--- The System Settings pane where macOS asks to allow a driver extension
--- (Login Items & Extensions, Extensions section): the owned runtime's approval
--- watch opens it.
M.EXTENSIONS_SETTINGS_URL = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension?Extensions"

--- The command line tool of the owned runtime: the IPC channel
--- (`--set-variables`) every writer of Karabiner variables spells.
M.CLI = M.OWNED.CLI

return M
