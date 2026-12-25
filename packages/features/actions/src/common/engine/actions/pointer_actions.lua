--- _shared/shortcuts/engine/actions/pointer_actions.lua

--- ==============================================================================
--- MODULE: Pointer Actions
--- DESCRIPTION:
--- What each pointer action of the catalogue does where the pointer is: a click
--- of one button, once or twice, or a turn of the wheel. macOS and Linux send
--- them their own way; Windows sends the same through the emit_ahk sequences of
--- the catalogue.
--- ==============================================================================

local M = {}

--- A click names its button and how many times it is pressed; a turn of the
--- wheel names its direction.
M.ACTIONS = {
	left_click   = { button = "left", count = 1 },
	middle_click = { button = "middle", count = 1 },
	right_click  = { button = "right", count = 1 },
	double_click = { button = "left", count = 2 },
	scroll_up    = { wheel = "up" },
	scroll_down  = { wheel = "down" },
	scroll_left  = { wheel = "left" },
	scroll_right = { wheel = "right" },
}

return M
