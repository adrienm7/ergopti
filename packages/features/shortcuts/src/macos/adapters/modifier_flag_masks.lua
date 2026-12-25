--- shortcuts/adapters/modifier_flag_masks.lua

--- ==============================================================================
--- MODULE: Modifier Flag Masks Adapter (Hammerspoon)
--- DESCRIPTION:
--- Gives the device-dependent bits of a keyboard event's raw flags that tell
--- the right Option key from the left one, so the script-control chord reads
--- which Option key the system received without touching hs itself.
---
--- FEATURES & RATIONALE:
--- 1. Late binding: the global `hs` is read at call time, so a test double
---    installed after this module loaded is the one consulted.
--- 2. Absent means unknown: nil is returned when the masks are unavailable, and
---    the caller then refuses the chord rather than guessing the side.
--- ==============================================================================

local M = {}

--- Returns the right and left Option bits of the raw event flags.
--- @return table|nil masks { right_option = number, left_option = number }, or nil.
function M.option()
	local native = rawget(_G, "hs")
	local eventtap = type(native) == "table" and native.eventtap or nil
	local event = type(eventtap) == "table" and eventtap.event or nil
	local masks = type(event) == "table" and event.rawFlagMasks or nil
	if type(masks) ~= "table" then return nil end
	return { right_option = masks.deviceRightAlternate or 0, left_option = masks.deviceLeftAlternate or 0 }
end

return M
