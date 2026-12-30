--- tests/support/platform/module_files.lua

--- ==============================================================================
--- MODULE: Files of Driver Modules
--- DESCRIPTION:
--- Turns a module's name into the file a worker is started with, so a test
--- states which module runs and never where it lies.
--- ==============================================================================

local M = {}

--- The file of a module below the driver's folder.
--- @param name string Module name, as require() takes it.
--- @return string path Starting with a slash.
function M.below_driver(name) return "/" .. name:gsub("%.", "/") .. ".lua" end

return M
