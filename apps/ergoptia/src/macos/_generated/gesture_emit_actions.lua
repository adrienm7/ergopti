--- _generated/gesture_emit_actions.lua
--- AUTO-GENERATED from _shared/shortcuts/data/actions/actions.toml.
--- DO NOT EDIT BY HAND — run `npm run codegen:gesture-emit-actions:hs` to refresh.

--- ==============================================================================
--- MODULE: Gesture Emit Actions (macOS)
--- DESCRIPTION:
--- Every action macOS performs as a plain keystroke, as { key, mods } for
--- hs.eventtap.keyStroke. gestures/engine/actions.lua registers these instead
--- of spelling each one out as its own closure.
---
--- These are macOS values, NOT shared ones. Of the 24 actions both drivers
--- implement as a bare keystroke, 15 use a different key or modifier: macOS
--- moves by word with Option where Windows uses Control, closes a window with
--- cmd+w against alt+F4, and spells several keys differently outright
--- (return/Enter, delete/BackSpace). The Windows values live in the same
--- catalogue under emit_ahk_*.
--- ==============================================================================

return {
	{ id = "alt_tab_monitor", key = "f17", mods = { "ctrl" } },
	{ id = "alt_tab_windows", key = "f17", mods = { "shift" } },
	{ id = "arrow_down", key = "down", mods = {  } },
	{ id = "arrow_left", key = "left", mods = {  } },
	{ id = "arrow_right", key = "right", mods = {  } },
	{ id = "arrow_up", key = "up", mods = {  } },
	{ id = "backspace", key = "delete", mods = {  } },
	{ id = "close_window", key = "w", mods = { "cmd" } },
	{ id = "cmd_backspace", key = "delete", mods = { "cmd" } },
	{ id = "cmd_delete_fwd", key = "forwarddelete", mods = { "cmd" } },
	{ id = "delete", key = "forwarddelete", mods = {  } },
	{ id = "delete_line_end", key = "k", mods = { "ctrl" } },
	{ id = "doc_end", key = "down", mods = { "cmd" } },
	{ id = "doc_start", key = "up", mods = { "cmd" } },
	{ id = "end", key = "end", mods = {  } },
	{ id = "enter", key = "return", mods = {  } },
	{ id = "escape", key = "escape", mods = {  } },
	{ id = "fullscreen", key = "f", mods = { "cmd", "ctrl" } },
	{ id = "home", key = "home", mods = {  } },
	{ id = "nav_back", key = "left", mods = { "cmd" } },
	{ id = "nav_forward", key = "right", mods = { "cmd" } },
	{ id = "opt_backspace", key = "delete", mods = { "alt" } },
	{ id = "opt_delete_fwd", key = "forwarddelete", mods = { "alt" } },
	{ id = "page_down", key = "pagedown", mods = {  } },
	{ id = "page_up", key = "pageup", mods = {  } },
	{ id = "para_next", key = "down", mods = { "alt" } },
	{ id = "para_prev", key = "up", mods = { "alt" } },
	{ id = "save", key = "s", mods = { "cmd" } },
	{ id = "screen_capture", key = "5", mods = { "cmd", "shift" } },
	{ id = "sel_down", key = "down", mods = { "shift" } },
	{ id = "sel_left", key = "left", mods = { "shift" } },
	{ id = "sel_right", key = "right", mods = { "shift" } },
	{ id = "sel_up", key = "up", mods = { "shift" } },
	{ id = "sel_word_next", key = "right", mods = { "shift", "alt" } },
	{ id = "sel_word_prev", key = "left", mods = { "shift", "alt" } },
	{ id = "space", key = "space", mods = {  } },
	{ id = "spotlight", key = "space", mods = { "cmd" } },
	{ id = "tab", key = "tab", mods = {  } },
	{ id = "tab_close", key = "w", mods = { "cmd" } },
	{ id = "tab_new", key = "t", mods = { "cmd" } },
	{ id = "tab_next", key = "tab", mods = { "ctrl" } },
	{ id = "tab_prev", key = "tab", mods = { "ctrl", "shift" } },
	{ id = "word_next", key = "right", mods = { "alt" } },
	{ id = "word_prev", key = "left", mods = { "alt" } },
}
