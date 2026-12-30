--- _shared/menu/engine/rows/row_refs.lua

--- ==============================================================================
--- MODULE: Menu Row References
--- DESCRIPTION:
--- The one table that maps a built menu row to the menu item reference naming
--- it (menu/engine/item_ref.lua), written by the shared renderer and read
--- by the menu command runners.
---
--- FEATURES & RATIONALE:
--- 1. A side table, not a row field: the row shape is closed for every tray
---    adapter and row validator, and a weak key lets a retired tree go with
---    its tags.
--- 2. Its own module, so every renderer instance (each driver's binding, and
---    a test's fresh load) tags and reads the same table: a row one instance
---    built reads the same from another.
--- ==============================================================================

return setmetatable({}, { __mode = "k" })
