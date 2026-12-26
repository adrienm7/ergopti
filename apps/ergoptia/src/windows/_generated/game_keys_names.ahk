; _generated/game_keys_names.ahk
; AUTO-GENERATED from _shared/layouts/data/game_keys.json and the
; layout.game_keys enum of _shared/settings/data/config_schema/config.schema.json.
; DO NOT EDIT BY HAND — run `npm run codegen:game-keys` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Game Keys Names
; DESCRIPTION:
; The choices, Ergopti modes, strategies and reason keys of the game keys
; (layouts/engine/keylayout/game_keys.ahk), the names game_keys.lua reads on
; macOS and Linux. A misspelled name fails at the first access.
; ==============================================================================

class GameKeysName {
	class Choice {
		static PHYSICAL := "physical"
		static LETTERS := "letters"
	}
	class Mode {
		static EMULATION := "emulation"
		static INSTALLED := "installed"
		static SYSTEM := "system"
	}
	class Strategy {
		static NATIVE := "native"
		static HELD_BASE_KEY := "held_base_key"
		static SPLIT_EVENT := "split_event"
		static SWITCH_TO_INSTALLED := "switch_to_installed"
		static REWRITE_KEYCODE := "rewrite_keycode"
	}
	class Reason {
		static PHYSICAL_NEEDS_INSTALLED_LAYOUT := "platform_reason.game_keys_physical_needs_installed_layout"
		static LETTERS_NEEDS_BASE_LAYOUT := "platform_reason.game_keys_letters_needs_base_layout"
		static VK_GAMES_FOLLOW_LETTERS := "platform_reason.game_keys_vk_games_follow_letters"
		static HID_GAMES_ARE_PHYSICAL := "platform_reason.game_keys_hid_games_are_physical"
	}
	class ChatState {
		static NONE := "none"
		static GAME := "game"
		static CHAT := "chat"
	}
	static ChatSend := ["Enter", "NumpadEnter"]
	static ChatCancel := ["Escape"]
	; Code and label, in the prompt's order.
	static ChatKeys := [
		["Enter", "Enter"],
		["NumpadEnter", "NumpadEnter"],
		["Tab", "Tab"],
		["Space", "Space"],
		["KeyA", "A"],
		["KeyB", "B"],
		["KeyC", "C"],
		["KeyD", "D"],
		["KeyE", "E"],
		["KeyF", "F"],
		["KeyG", "G"],
		["KeyH", "H"],
		["KeyI", "I"],
		["KeyJ", "J"],
		["KeyK", "K"],
		["KeyL", "L"],
		["KeyM", "M"],
		["KeyN", "N"],
		["KeyO", "O"],
		["KeyP", "P"],
		["KeyQ", "Q"],
		["KeyR", "R"],
		["KeyS", "S"],
		["KeyT", "T"],
		["KeyU", "U"],
		["KeyV", "V"],
		["KeyW", "W"],
		["KeyX", "X"],
		["KeyY", "Y"],
		["KeyZ", "Z"],
		["Digit0", "0"],
		["Digit1", "1"],
		["Digit2", "2"],
		["Digit3", "3"],
		["Digit4", "4"],
		["Digit5", "5"],
		["Digit6", "6"],
		["Digit7", "7"],
		["Digit8", "8"],
		["Digit9", "9"],
		["Backquote", "``"],
		["Minus", "-"],
		["Equal", "="],
		["BracketLeft", "["],
		["BracketRight", "]"],
		["Backslash", "\"],
		["Semicolon", ";"],
		["Quote", "'"],
		["Comma", ","],
		["Period", "."],
		["Slash", "/"],
		["F1", "F1"],
		["F2", "F2"],
		["F3", "F3"],
		["F4", "F4"],
		["F5", "F5"],
		["F6", "F6"],
		["F7", "F7"],
		["F8", "F8"],
		["F9", "F9"],
		["F10", "F10"],
		["F11", "F11"],
		["F12", "F12"]
	]
	; The AutoHotkey scan code of every code above.
	static ChatScans := Map(
		"Enter", "SC01C",
		"NumpadEnter", "SC11C",
		"Tab", "SC00F",
		"Space", "SC039",
		"KeyA", "SC01E",
		"KeyB", "SC030",
		"KeyC", "SC02E",
		"KeyD", "SC020",
		"KeyE", "SC012",
		"KeyF", "SC021",
		"KeyG", "SC022",
		"KeyH", "SC023",
		"KeyI", "SC017",
		"KeyJ", "SC024",
		"KeyK", "SC025",
		"KeyL", "SC026",
		"KeyM", "SC032",
		"KeyN", "SC031",
		"KeyO", "SC018",
		"KeyP", "SC019",
		"KeyQ", "SC010",
		"KeyR", "SC013",
		"KeyS", "SC01F",
		"KeyT", "SC014",
		"KeyU", "SC016",
		"KeyV", "SC02F",
		"KeyW", "SC011",
		"KeyX", "SC02D",
		"KeyY", "SC015",
		"KeyZ", "SC02C",
		"Digit0", "SC00B",
		"Digit1", "SC002",
		"Digit2", "SC003",
		"Digit3", "SC004",
		"Digit4", "SC005",
		"Digit5", "SC006",
		"Digit6", "SC007",
		"Digit7", "SC008",
		"Digit8", "SC009",
		"Digit9", "SC00A",
		"Backquote", "SC029",
		"Minus", "SC00C",
		"Equal", "SC00D",
		"BracketLeft", "SC01A",
		"BracketRight", "SC01B",
		"Backslash", "SC02B",
		"Semicolon", "SC027",
		"Quote", "SC028",
		"Comma", "SC033",
		"Period", "SC034",
		"Slash", "SC035",
		"F1", "SC03B",
		"F2", "SC03C",
		"F3", "SC03D",
		"F4", "SC03E",
		"F5", "SC03F",
		"F6", "SC040",
		"F7", "SC041",
		"F8", "SC042",
		"F9", "SC043",
		"F10", "SC044",
		"F11", "SC057",
		"F12", "SC058",
		"Escape", "SC001"
	)
}
