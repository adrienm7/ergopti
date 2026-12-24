--- _generated/gesture_emit_actions.lua
--- AUTO-GENERATED from _shared/shortcuts/data/actions/actions.toml.
--- DO NOT EDIT BY HAND — run `npm run codegen:gesture-emit-actions:linux` to refresh.

--- ==============================================================================
--- MODULE: Gesture Emit Actions (Linux)
--- DESCRIPTION:
--- Every action Linux performs as a single xdotool key combo, as
--- action id -> combo. gestures/engine/manager.lua looks the action up here
--- instead of carrying one elseif branch per action.
---
--- The combos are X11 keysym syntax and are Linux's own: `Return`, not AHK's
--- `Enter` or Hammerspoon's `return`. Linux and Windows agree far more often
--- than either agrees with macOS — alt+F4 and ctrl+Right on both, against
--- cmd+w and alt+right — so the divergence is macOS-versus-the-rest.
--- ==============================================================================

return {
	["app_switcher"] = "alt+Tab",
	["app_window_previous"] = "alt+Escape",
	["arrow_down"] = "Down",
	["arrow_left"] = "Left",
	["arrow_right"] = "Right",
	["arrow_up"] = "Up",
	["backspace"] = "BackSpace",
	["caps_lock"] = "Caps_Lock",
	["close_window"] = "alt+F4",
	["copy"] = "ctrl+c",
	["ctrl_backspace"] = "ctrl+BackSpace",
	["ctrl_delete"] = "ctrl+Delete",
	["cut"] = "ctrl+x",
	["delete"] = "Delete",
	["doc_end"] = "ctrl+End",
	["doc_start"] = "ctrl+Home",
	["end"] = "End",
	["enter"] = "Return",
	["escape"] = "Escape",
	["find"] = "ctrl+f",
	["fullscreen"] = "F11",
	["home"] = "Home",
	["line_down"] = "Down",
	["line_end"] = "End",
	["line_start"] = "Home",
	["line_up"] = "Up",
	["maximize"] = "super+Up",
	["nav_back"] = "alt+Left",
	["nav_forward"] = "alt+Right",
	["notification_center"] = "super+v",
	["page_down"] = "Next",
	["page_up"] = "Prior",
	["para_next"] = "ctrl+Down",
	["para_prev"] = "ctrl+Up",
	["paste"] = "ctrl+v",
	["redo"] = "ctrl+shift+z",
	["screen_capture"] = "Print",
	["sel_down"] = "shift+Down",
	["sel_left"] = "shift+Left",
	["sel_right"] = "shift+Right",
	["sel_up"] = "shift+Up",
	["sel_word_next"] = "ctrl+shift+Right",
	["sel_word_prev"] = "ctrl+shift+Left",
	["select_all"] = "ctrl+a",
	["snap_left"] = "super+Left",
	["snap_right"] = "super+Right",
	["space"] = "space",
	["tab"] = "Tab",
	["tab_close"] = "ctrl+w",
	["tab_new"] = "ctrl+t",
	["tab_next"] = "ctrl+Tab",
	["tab_prev"] = "ctrl+shift+Tab",
	["toggle_capslock"] = "Caps_Lock",
	["undo"] = "ctrl+z",
	["win_next"] = "alt+Tab",
	["win_prev"] = "alt+shift+Tab",
	["window_screen_left"] = "super+shift+Left",
	["window_screen_right"] = "super+shift+Right",
	["word_next"] = "ctrl+Right",
	["word_prev"] = "ctrl+Left",
}
