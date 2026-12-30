--- keyboard/engine/absent.lua

--- ==============================================================================
--- MODULE: Absent Remap Engine
--- DESCRIPTION:
--- What the menu receives for the session when keyboard/engine could not load:
--- a remapping that is off, holds no setting and accepts no change.
---
--- FEATURES & RATIONALE:
--- 1. The menu's transaction owner admits every preference save, the pause and
---    the quit, and it needs a remap engine to exist at all. Handing it nothing
---    would leave a menu that saves nothing and cannot quit.
--- 2. No settings snapshot: a factory reset, which would have to restore the
---    remap settings it cannot read, refuses before it changes a file.
--- 3. It loads no other module, so whatever broke the engine cannot break it.
--- ==============================================================================

local M = {}

--- Marks the stand-in for the menus that list the engine's own keys.
M.absent = true

--- The remapping is off for the whole session.
--- @return boolean enabled Always false.
function M.get_enabled() return false end

--- There are no remap settings to capture.
--- @return nil snapshot
--- @return string reason
function M.snapshot_settings() return nil, "remap_engine_not_loaded" end

--- Refuses a reset of settings nobody can read.
--- @return boolean accepted Always false.
--- @return string reason
function M.reset_to_defaults() return false, "remap_engine_not_loaded" end

--- Refuses to write settings nobody could capture.
--- @return boolean accepted Always false.
--- @return string reason
function M.restore_settings() return false, "remap_engine_not_loaded" end

return M
