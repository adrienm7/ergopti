--- updater/engine/public_names.lua

--- ==============================================================================
--- MODULE: Public Names Of The Linux Application
--- DESCRIPTION:
--- The command people type and the systemd user unit, which bear the
--- application's name, and the name both had up to 1.2.x. That command stays as
--- an alias, and a daemon started before the renaming still runs in that unit
--- (install/startup/public_names.sh). A module of its own: the installer and the
--- restarter both need the names, and neither needs the other.
--- ==============================================================================

local Identifiers = require("core.text._generated.identifiers")

local M = {}

M.COMMAND = require("core.fs.engine.native_path").basename(Identifiers.linux_launchers.package)
M.FORMER_COMMAND = Identifiers.linux_desktop.former_command
M.UNIT = M.COMMAND .. ".service"
M.FORMER_UNIT = M.FORMER_COMMAND .. ".service"

return M
