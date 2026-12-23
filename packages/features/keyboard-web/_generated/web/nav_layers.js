// packages/features/keyboard-web/_generated/web/nav_layers.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: apps/ergoptia/src/_shared/layouts/data/layers.recommended.toml
// Source: apps/ergoptia/src/_shared/layouts/data/layer_actions.toml
// Source: apps/ergoptia/src/_shared/layouts/data/keycodes/physical_keys.json
// Run: node tools/build/gen-keyboard-web-layers.cjs
// ==========================================

// The recommended layers per OS as tools/lib/keymap-layers.cjs resolves them:
// layers.<os>.<layer>.<KeyboardEvent.code> = { canonical, kind, ... }.
export const NAV_LAYERS = {
	"platforms": [
		"windows",
		"macos",
		"linux"
	],
	"groups": [
		"key",
		"cursor",
		"selection",
		"editing",
		"window",
		"media",
		"system"
	],
	"actions": {
		"arrow_up": {
			"group": "cursor",
			"label_key": "sg_actions.arrow_up",
			"repeatable": true
		},
		"arrow_down": {
			"group": "cursor",
			"label_key": "sg_actions.arrow_down",
			"repeatable": true
		},
		"arrow_left": {
			"group": "cursor",
			"label_key": "sg_actions.arrow_left",
			"repeatable": true
		},
		"arrow_right": {
			"group": "cursor",
			"label_key": "sg_actions.arrow_right",
			"repeatable": true
		},
		"sel_up": {
			"group": "selection",
			"label_key": "sg_actions.sel_up",
			"repeatable": true
		},
		"sel_down": {
			"group": "selection",
			"label_key": "sg_actions.sel_down",
			"repeatable": true
		},
		"sel_left": {
			"group": "selection",
			"label_key": "sg_actions.sel_left",
			"repeatable": true
		},
		"sel_right": {
			"group": "selection",
			"label_key": "sg_actions.sel_right",
			"repeatable": true
		},
		"word_prev": {
			"group": "cursor",
			"label_key": "sg_actions.word_prev",
			"repeatable": true
		},
		"word_next": {
			"group": "cursor",
			"label_key": "sg_actions.word_next",
			"repeatable": true
		},
		"sel_word_prev": {
			"group": "selection",
			"label_key": "sg_actions.sel_word_prev",
			"repeatable": true
		},
		"sel_word_next": {
			"group": "selection",
			"label_key": "sg_actions.sel_word_next",
			"repeatable": true
		},
		"line_start": {
			"group": "cursor",
			"label_key": "sg_actions.line_start",
			"repeatable": false
		},
		"line_end": {
			"group": "cursor",
			"label_key": "sg_actions.line_end",
			"repeatable": false
		},
		"sel_line_start": {
			"group": "selection",
			"label_key": "layer_actions.sel_line_start",
			"repeatable": false
		},
		"sel_line_end": {
			"group": "selection",
			"label_key": "layer_actions.sel_line_end",
			"repeatable": false
		},
		"para_prev": {
			"group": "cursor",
			"label_key": "sg_actions.para_prev",
			"repeatable": true
		},
		"para_next": {
			"group": "cursor",
			"label_key": "sg_actions.para_next",
			"repeatable": true
		},
		"sel_para_prev": {
			"group": "selection",
			"label_key": "layer_actions.sel_para_prev",
			"repeatable": true
		},
		"sel_para_next": {
			"group": "selection",
			"label_key": "layer_actions.sel_para_next",
			"repeatable": true
		},
		"doc_start": {
			"group": "cursor",
			"label_key": "sg_actions.doc_start",
			"repeatable": false
		},
		"doc_end": {
			"group": "cursor",
			"label_key": "sg_actions.doc_end",
			"repeatable": false
		},
		"sel_doc_start": {
			"group": "selection",
			"label_key": "layer_actions.sel_doc_start",
			"repeatable": false
		},
		"sel_doc_end": {
			"group": "selection",
			"label_key": "layer_actions.sel_doc_end",
			"repeatable": false
		},
		"move_line_up": {
			"group": "editing",
			"label_key": "layer_actions.move_line_up",
			"repeatable": true
		},
		"move_line_down": {
			"group": "editing",
			"label_key": "layer_actions.move_line_down",
			"repeatable": true
		},
		"duplicate_line_up": {
			"group": "editing",
			"label_key": "layer_actions.duplicate_line_up",
			"repeatable": true
		},
		"duplicate_line_down": {
			"group": "editing",
			"label_key": "layer_actions.duplicate_line_down",
			"repeatable": true
		},
		"new_line_below": {
			"group": "editing",
			"label_key": "layer_actions.new_line_below",
			"repeatable": true
		},
		"backspace": {
			"group": "editing",
			"label_key": "sg_actions.backspace",
			"repeatable": true
		},
		"delete": {
			"group": "editing",
			"label_key": "sg_actions.delete",
			"repeatable": true
		},
		"enter": {
			"group": "editing",
			"label_key": "sg_actions.enter",
			"repeatable": true
		},
		"tab": {
			"group": "editing",
			"label_key": "sg_actions.tab",
			"repeatable": true
		},
		"escape": {
			"group": "editing",
			"label_key": "sg_actions.escape",
			"repeatable": true
		},
		"escape_or_option_shift": {
			"group": "editing",
			"label_key": "layer_actions.escape_or_option_shift",
			"repeatable": true
		},
		"none": {
			"group": "key",
			"label_key": "sg_actions.none",
			"repeatable": false
		},
		"maximize": {
			"group": "window",
			"label_key": "sg_actions.maximize",
			"repeatable": false
		},
		"snap_left": {
			"group": "window",
			"label_key": "sg_actions.snap_left",
			"repeatable": false
		},
		"snap_right": {
			"group": "window",
			"label_key": "sg_actions.snap_right",
			"repeatable": false
		},
		"window_to_monitor_left": {
			"group": "window",
			"label_key": "layer_actions.window_to_monitor_left",
			"repeatable": false
		},
		"window_to_monitor_right": {
			"group": "window",
			"label_key": "layer_actions.window_to_monitor_right",
			"repeatable": false
		},
		"brightness_up": {
			"group": "media",
			"label_key": "sg_actions.brightness_up",
			"repeatable": false
		},
		"brightness_down": {
			"group": "media",
			"label_key": "sg_actions.brightness_down",
			"repeatable": false
		},
		"vol_up": {
			"group": "media",
			"label_key": "sg_actions.vol_up",
			"repeatable": true
		},
		"vol_down": {
			"group": "media",
			"label_key": "sg_actions.vol_down",
			"repeatable": true
		},
		"mute": {
			"group": "media",
			"label_key": "sg_actions.mute",
			"repeatable": false
		},
		"spotlight": {
			"group": "system",
			"label_key": "sg_actions.spotlight",
			"repeatable": false
		}
	},
	"layers": {
		"windows": {
			"nav": {
				"AltRight": {"canonical":"keystroke:Escape@repeat","kind":"keystroke","chords":[{"mods":[],"key":"Escape"}],"repeatable":true,"action":"escape"},
				"BracketLeft": {"canonical":"keystroke:shift+End","kind":"keystroke","chords":[{"mods":["shift"],"key":"End"}],"repeatable":false,"action":"sel_line_end"},
				"CapsLock": {"canonical":"keystroke:Backspace@repeat","kind":"keystroke","chords":[{"mods":[],"key":"Backspace"}],"repeatable":true,"action":"backspace"},
				"Comma": {"canonical":"keystroke:meta+ArrowLeft","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowLeft"}],"repeatable":false,"action":"snap_left"},
				"Digit0": {"canonical":"repeat_count:10","kind":"repeat_count","count":10},
				"Digit1": {"canonical":"repeat_count:1","kind":"repeat_count","count":1},
				"Digit2": {"canonical":"repeat_count:2","kind":"repeat_count","count":2},
				"Digit3": {"canonical":"repeat_count:3","kind":"repeat_count","count":3},
				"Digit4": {"canonical":"repeat_count:4","kind":"repeat_count","count":4},
				"Digit5": {"canonical":"repeat_count:5","kind":"repeat_count","count":5},
				"Digit6": {"canonical":"repeat_count:6","kind":"repeat_count","count":6},
				"Digit7": {"canonical":"repeat_count:7","kind":"repeat_count","count":7},
				"Digit8": {"canonical":"repeat_count:8","kind":"repeat_count","count":8},
				"Digit9": {"canonical":"repeat_count:9","kind":"repeat_count","count":9},
				"IntlBackslash": {"canonical":"keystroke:alt+shift+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["alt","shift"],"key":"ArrowUp"}],"repeatable":true,"action":"duplicate_line_up"},
				"KeyA": {"canonical":"keystroke:ctrl+shift+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"ArrowUp"}],"repeatable":true,"action":"sel_para_prev"},
				"KeyC": {"canonical":"keystroke:alt+shift+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["alt","shift"],"key":"ArrowDown"}],"repeatable":true,"action":"duplicate_line_down"},
				"KeyD": {"canonical":"keystroke:ArrowDown@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowDown"}],"repeatable":true,"action":"arrow_down"},
				"KeyE": {"canonical":"keystroke:ctrl+End","kind":"keystroke","chords":[{"mods":["ctrl"],"key":"End"}],"repeatable":false,"action":"doc_end"},
				"KeyF": {"canonical":"keystroke:ctrl+shift+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"ArrowDown"}],"repeatable":true,"action":"sel_para_next"},
				"KeyG": {"canonical":"keystroke:F12","kind":"keystroke","chords":[{"mods":[],"key":"F12"}],"repeatable":false,"action":null},
				"KeyH": {"canonical":"keystroke:shift+meta+ArrowLeft","kind":"keystroke","chords":[{"mods":["shift","meta"],"key":"ArrowLeft"}],"repeatable":false,"action":"window_to_monitor_left"},
				"KeyI": {"canonical":"keystroke:shift+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["shift"],"key":"ArrowLeft"}],"repeatable":true,"action":"sel_left"},
				"KeyJ": {"canonical":"keystroke:ctrl+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["ctrl"],"key":"ArrowLeft"}],"repeatable":true,"action":"word_prev"},
				"KeyK": {"canonical":"keystroke:ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowLeft"}],"repeatable":true,"action":"arrow_left"},
				"KeyL": {"canonical":"keystroke:ArrowRight@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowRight"}],"repeatable":true,"action":"arrow_right"},
				"KeyM": {"canonical":"keystroke:Home","kind":"keystroke","chords":[{"mods":[],"key":"Home"}],"repeatable":false,"action":"line_start"},
				"KeyN": {"canonical":"call:maximize_window","kind":"call","handler":"maximize_window","repeatable":false,"action":"maximize"},
				"KeyO": {"canonical":"keystroke:shift+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["shift"],"key":"ArrowRight"}],"repeatable":true,"action":"sel_right"},
				"KeyP": {"canonical":"keystroke:ctrl+shift+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"ArrowRight"}],"repeatable":true,"action":"sel_word_next"},
				"KeyQ": {"canonical":"keystroke:ctrl+shift+Home","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"Home"}],"repeatable":false,"action":"sel_doc_start"},
				"KeyR": {"canonical":"keystroke:ctrl+shift+End","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"End"}],"repeatable":false,"action":"sel_doc_end"},
				"KeyS": {"canonical":"keystroke:ArrowUp@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowUp"}],"repeatable":true,"action":"arrow_up"},
				"KeyT": {"canonical":"keystroke:F2","kind":"keystroke","chords":[{"mods":[],"key":"F2"}],"repeatable":false,"action":null},
				"KeyU": {"canonical":"keystroke:ctrl+shift+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"ArrowLeft"}],"repeatable":true,"action":"sel_word_prev"},
				"KeyV": {"canonical":"keystroke:End,Enter@repeat","kind":"keystroke","chords":[{"mods":[],"key":"End"},{"mods":[],"key":"Enter"}],"repeatable":true,"action":"new_line_below"},
				"KeyW": {"canonical":"keystroke:ctrl+Home","kind":"keystroke","chords":[{"mods":["ctrl"],"key":"Home"}],"repeatable":false,"action":"doc_start"},
				"KeyX": {"canonical":"keystroke:alt+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["alt"],"key":"ArrowDown"}],"repeatable":true,"action":"move_line_down"},
				"KeyY": {"canonical":"keystroke:shift+Home","kind":"keystroke","chords":[{"mods":["shift"],"key":"Home"}],"repeatable":false,"action":"sel_line_start"},
				"KeyZ": {"canonical":"keystroke:alt+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["alt"],"key":"ArrowUp"}],"repeatable":true,"action":"move_line_up"},
				"Period": {"canonical":"keystroke:meta+ArrowRight","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowRight"}],"repeatable":false,"action":"snap_right"},
				"Quote": {"canonical":"keystroke:shift+meta+ArrowRight","kind":"keystroke","chords":[{"mods":["shift","meta"],"key":"ArrowRight"}],"repeatable":false,"action":"window_to_monitor_right"},
				"Semicolon": {"canonical":"keystroke:ctrl+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["ctrl"],"key":"ArrowRight"}],"repeatable":true,"action":"word_next"},
				"Slash": {"canonical":"keystroke:End","kind":"keystroke","chords":[{"mods":[],"key":"End"}],"repeatable":false,"action":"line_end"},
				"WheelDown": {"canonical":"keystroke:AudioVolumeDown@repeat","kind":"keystroke","chords":[{"mods":[],"key":"AudioVolumeDown"}],"repeatable":true,"action":"vol_down"},
				"WheelUp": {"canonical":"keystroke:AudioVolumeUp@repeat","kind":"keystroke","chords":[{"mods":[],"key":"AudioVolumeUp"}],"repeatable":true,"action":"vol_up"}
			}
		},
		"macos": {
			"nav": {
				"AltRight": {"canonical":"keystroke:Escape@repeat","kind":"keystroke","chords":[{"mods":[],"key":"Escape"}],"repeatable":true,"action":"escape"},
				"BracketLeft": {"canonical":"keystroke:shift+meta+ArrowRight","kind":"keystroke","chords":[{"mods":["shift","meta"],"key":"ArrowRight"}],"repeatable":false,"action":"sel_line_end"},
				"CapsLock": {"canonical":"keystroke:Backspace@repeat","kind":"keystroke","chords":[{"mods":[],"key":"Backspace"}],"repeatable":true,"action":"backspace"},
				"Comma": {"canonical":"keystroke:ctrl+fn+ArrowLeft","kind":"keystroke","chords":[{"mods":["ctrl","fn"],"key":"ArrowLeft"}],"repeatable":false,"action":"snap_left"},
				"Digit0": {"canonical":"keystroke:F10","kind":"keystroke","chords":[{"mods":[],"key":"F10"}],"repeatable":false,"action":null},
				"Digit1": {"canonical":"keystroke:F1","kind":"keystroke","chords":[{"mods":[],"key":"F1"}],"repeatable":false,"action":null},
				"Digit2": {"canonical":"keystroke:F2","kind":"keystroke","chords":[{"mods":[],"key":"F2"}],"repeatable":false,"action":null},
				"Digit3": {"canonical":"keystroke:F3","kind":"keystroke","chords":[{"mods":[],"key":"F3"}],"repeatable":false,"action":null},
				"Digit4": {"canonical":"keystroke:F4","kind":"keystroke","chords":[{"mods":[],"key":"F4"}],"repeatable":false,"action":null},
				"Digit5": {"canonical":"keystroke:F5","kind":"keystroke","chords":[{"mods":[],"key":"F5"}],"repeatable":false,"action":null},
				"Digit6": {"canonical":"keystroke:F6","kind":"keystroke","chords":[{"mods":[],"key":"F6"}],"repeatable":false,"action":null},
				"Digit7": {"canonical":"keystroke:F7","kind":"keystroke","chords":[{"mods":[],"key":"F7"}],"repeatable":false,"action":null},
				"Digit8": {"canonical":"keystroke:F8","kind":"keystroke","chords":[{"mods":[],"key":"F8"}],"repeatable":false,"action":null},
				"Digit9": {"canonical":"keystroke:F9","kind":"keystroke","chords":[{"mods":[],"key":"F9"}],"repeatable":false,"action":null},
				"Equal": {"canonical":"keystroke:F12","kind":"keystroke","chords":[{"mods":[],"key":"F12"}],"repeatable":false,"action":null},
				"IntlBackslash": {"canonical":"keystroke:alt+shift+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["alt","shift"],"key":"ArrowUp"}],"repeatable":true,"action":"duplicate_line_up"},
				"KeyA": {"canonical":"keystroke:alt+shift+meta+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["alt","shift","meta"],"key":"ArrowUp"}],"repeatable":true,"action":"sel_para_prev"},
				"KeyC": {"canonical":"keystroke:alt+shift+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["alt","shift"],"key":"ArrowDown"}],"repeatable":true,"action":"duplicate_line_down"},
				"KeyD": {"canonical":"keystroke:ArrowDown@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowDown"}],"repeatable":true,"action":"arrow_down"},
				"KeyE": {"canonical":"keystroke:meta+ArrowDown","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowDown"}],"repeatable":false,"action":"doc_end"},
				"KeyF": {"canonical":"keystroke:alt+shift+meta+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["alt","shift","meta"],"key":"ArrowDown"}],"repeatable":true,"action":"sel_para_next"},
				"KeyG": {"canonical":"keystroke:F12","kind":"keystroke","chords":[{"mods":[],"key":"F12"}],"repeatable":false,"action":null},
				"KeyH": {"canonical":"keystroke:ctrl+alt+meta+ArrowLeft","kind":"keystroke","chords":[{"mods":["ctrl","alt","meta"],"key":"ArrowLeft"}],"repeatable":false,"action":"window_to_monitor_left"},
				"KeyI": {"canonical":"keystroke:shift+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["shift"],"key":"ArrowLeft"}],"repeatable":true,"action":"sel_left"},
				"KeyJ": {"canonical":"keystroke:alt+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["alt"],"key":"ArrowLeft"}],"repeatable":true,"action":"word_prev"},
				"KeyK": {"canonical":"keystroke:ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowLeft"}],"repeatable":true,"action":"arrow_left"},
				"KeyL": {"canonical":"keystroke:ArrowRight@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowRight"}],"repeatable":true,"action":"arrow_right"},
				"KeyM": {"canonical":"keystroke:meta+ArrowLeft","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowLeft"}],"repeatable":false,"action":"line_start"},
				"KeyN": {"canonical":"keystroke:ctrl+meta+fn+KeyY","kind":"keystroke","chords":[{"mods":["ctrl","meta","fn"],"key":"KeyY"}],"repeatable":false,"action":"maximize"},
				"KeyO": {"canonical":"keystroke:shift+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["shift"],"key":"ArrowRight"}],"repeatable":true,"action":"sel_right"},
				"KeyP": {"canonical":"keystroke:alt+shift+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["alt","shift"],"key":"ArrowRight"}],"repeatable":true,"action":"sel_word_next"},
				"KeyQ": {"canonical":"keystroke:shift+meta+ArrowUp","kind":"keystroke","chords":[{"mods":["shift","meta"],"key":"ArrowUp"}],"repeatable":false,"action":"sel_doc_start"},
				"KeyR": {"canonical":"keystroke:shift+meta+ArrowDown","kind":"keystroke","chords":[{"mods":["shift","meta"],"key":"ArrowDown"}],"repeatable":false,"action":"sel_doc_end"},
				"KeyS": {"canonical":"keystroke:ArrowUp@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowUp"}],"repeatable":true,"action":"arrow_up"},
				"KeyT": {"canonical":"keystroke:F2","kind":"keystroke","chords":[{"mods":[],"key":"F2"}],"repeatable":false,"action":null},
				"KeyU": {"canonical":"keystroke:alt+shift+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["alt","shift"],"key":"ArrowLeft"}],"repeatable":true,"action":"sel_word_prev"},
				"KeyV": {"canonical":"keystroke:meta+ArrowRight,Enter@repeat","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowRight"},{"mods":[],"key":"Enter"}],"repeatable":true,"action":"new_line_below"},
				"KeyW": {"canonical":"keystroke:meta+ArrowUp","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowUp"}],"repeatable":false,"action":"doc_start"},
				"KeyX": {"canonical":"keystroke:alt+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["alt"],"key":"ArrowDown"}],"repeatable":true,"action":"move_line_down"},
				"KeyY": {"canonical":"keystroke:shift+meta+ArrowLeft","kind":"keystroke","chords":[{"mods":["shift","meta"],"key":"ArrowLeft"}],"repeatable":false,"action":"sel_line_start"},
				"KeyZ": {"canonical":"keystroke:alt+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["alt"],"key":"ArrowUp"}],"repeatable":true,"action":"move_line_up"},
				"MetaRight": {"canonical":"call:tap_escape_hold_option_shift@repeat","kind":"call","handler":"tap_escape_hold_option_shift","repeatable":true,"action":"escape_or_option_shift"},
				"Minus": {"canonical":"keystroke:F11","kind":"keystroke","chords":[{"mods":[],"key":"F11"}],"repeatable":false,"action":null},
				"Period": {"canonical":"keystroke:ctrl+fn+ArrowRight","kind":"keystroke","chords":[{"mods":["ctrl","fn"],"key":"ArrowRight"}],"repeatable":false,"action":"snap_right"},
				"Quote": {"canonical":"keystroke:ctrl+alt+meta+ArrowRight","kind":"keystroke","chords":[{"mods":["ctrl","alt","meta"],"key":"ArrowRight"}],"repeatable":false,"action":"window_to_monitor_right"},
				"Semicolon": {"canonical":"keystroke:alt+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["alt"],"key":"ArrowRight"}],"repeatable":true,"action":"word_next"},
				"Slash": {"canonical":"keystroke:meta+ArrowRight","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowRight"}],"repeatable":false,"action":"line_end"},
				"Space": {"canonical":"keystroke:meta+Space","kind":"keystroke","chords":[{"mods":["meta"],"key":"Space"}],"repeatable":false,"action":"spotlight"},
				"Tab": {"canonical":"keystroke:meta+Backquote","kind":"keystroke","chords":[{"mods":["meta"],"key":"Backquote"}],"repeatable":false,"action":null},
				"WheelDown": {"canonical":"keystroke:AudioVolumeDown@repeat","kind":"keystroke","chords":[{"mods":[],"key":"AudioVolumeDown"}],"repeatable":true,"action":"vol_down"},
				"WheelUp": {"canonical":"keystroke:AudioVolumeUp@repeat","kind":"keystroke","chords":[{"mods":[],"key":"AudioVolumeUp"}],"repeatable":true,"action":"vol_up"}
			}
		},
		"linux": {
			"nav": {
				"AltRight": {"canonical":"keystroke:Escape@repeat","kind":"keystroke","chords":[{"mods":[],"key":"Escape"}],"repeatable":true,"action":"escape"},
				"BracketLeft": {"canonical":"keystroke:shift+End","kind":"keystroke","chords":[{"mods":["shift"],"key":"End"}],"repeatable":false,"action":"sel_line_end"},
				"CapsLock": {"canonical":"keystroke:Backspace@repeat","kind":"keystroke","chords":[{"mods":[],"key":"Backspace"}],"repeatable":true,"action":"backspace"},
				"Comma": {"canonical":"keystroke:meta+ArrowLeft","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowLeft"}],"repeatable":false,"action":"snap_left"},
				"Digit0": {"canonical":"repeat_count:10","kind":"repeat_count","count":10},
				"Digit1": {"canonical":"repeat_count:1","kind":"repeat_count","count":1},
				"Digit2": {"canonical":"repeat_count:2","kind":"repeat_count","count":2},
				"Digit3": {"canonical":"repeat_count:3","kind":"repeat_count","count":3},
				"Digit4": {"canonical":"repeat_count:4","kind":"repeat_count","count":4},
				"Digit5": {"canonical":"repeat_count:5","kind":"repeat_count","count":5},
				"Digit6": {"canonical":"repeat_count:6","kind":"repeat_count","count":6},
				"Digit7": {"canonical":"repeat_count:7","kind":"repeat_count","count":7},
				"Digit8": {"canonical":"repeat_count:8","kind":"repeat_count","count":8},
				"Digit9": {"canonical":"repeat_count:9","kind":"repeat_count","count":9},
				"IntlBackslash": {"canonical":"keystroke:alt+shift+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["alt","shift"],"key":"ArrowUp"}],"repeatable":true,"action":"duplicate_line_up"},
				"KeyA": {"canonical":"keystroke:ctrl+shift+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"ArrowUp"}],"repeatable":true,"action":"sel_para_prev"},
				"KeyC": {"canonical":"keystroke:alt+shift+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["alt","shift"],"key":"ArrowDown"}],"repeatable":true,"action":"duplicate_line_down"},
				"KeyD": {"canonical":"keystroke:ArrowDown@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowDown"}],"repeatable":true,"action":"arrow_down"},
				"KeyE": {"canonical":"keystroke:ctrl+End","kind":"keystroke","chords":[{"mods":["ctrl"],"key":"End"}],"repeatable":false,"action":"doc_end"},
				"KeyF": {"canonical":"keystroke:ctrl+shift+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"ArrowDown"}],"repeatable":true,"action":"sel_para_next"},
				"KeyG": {"canonical":"keystroke:F12","kind":"keystroke","chords":[{"mods":[],"key":"F12"}],"repeatable":false,"action":null},
				"KeyH": {"canonical":"keystroke:shift+meta+ArrowLeft","kind":"keystroke","chords":[{"mods":["shift","meta"],"key":"ArrowLeft"}],"repeatable":false,"action":"window_to_monitor_left"},
				"KeyI": {"canonical":"keystroke:shift+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["shift"],"key":"ArrowLeft"}],"repeatable":true,"action":"sel_left"},
				"KeyJ": {"canonical":"keystroke:ctrl+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["ctrl"],"key":"ArrowLeft"}],"repeatable":true,"action":"word_prev"},
				"KeyK": {"canonical":"keystroke:ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowLeft"}],"repeatable":true,"action":"arrow_left"},
				"KeyL": {"canonical":"keystroke:ArrowRight@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowRight"}],"repeatable":true,"action":"arrow_right"},
				"KeyM": {"canonical":"keystroke:Home","kind":"keystroke","chords":[{"mods":[],"key":"Home"}],"repeatable":false,"action":"line_start"},
				"KeyN": {"canonical":"keystroke:meta+ArrowUp","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowUp"}],"repeatable":false,"action":"maximize"},
				"KeyO": {"canonical":"keystroke:shift+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["shift"],"key":"ArrowRight"}],"repeatable":true,"action":"sel_right"},
				"KeyP": {"canonical":"keystroke:ctrl+shift+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"ArrowRight"}],"repeatable":true,"action":"sel_word_next"},
				"KeyQ": {"canonical":"keystroke:ctrl+shift+Home","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"Home"}],"repeatable":false,"action":"sel_doc_start"},
				"KeyR": {"canonical":"keystroke:ctrl+shift+End","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"End"}],"repeatable":false,"action":"sel_doc_end"},
				"KeyS": {"canonical":"keystroke:ArrowUp@repeat","kind":"keystroke","chords":[{"mods":[],"key":"ArrowUp"}],"repeatable":true,"action":"arrow_up"},
				"KeyT": {"canonical":"keystroke:F2","kind":"keystroke","chords":[{"mods":[],"key":"F2"}],"repeatable":false,"action":null},
				"KeyU": {"canonical":"keystroke:ctrl+shift+ArrowLeft@repeat","kind":"keystroke","chords":[{"mods":["ctrl","shift"],"key":"ArrowLeft"}],"repeatable":true,"action":"sel_word_prev"},
				"KeyV": {"canonical":"keystroke:End,Enter@repeat","kind":"keystroke","chords":[{"mods":[],"key":"End"},{"mods":[],"key":"Enter"}],"repeatable":true,"action":"new_line_below"},
				"KeyW": {"canonical":"keystroke:ctrl+Home","kind":"keystroke","chords":[{"mods":["ctrl"],"key":"Home"}],"repeatable":false,"action":"doc_start"},
				"KeyX": {"canonical":"keystroke:alt+ArrowDown@repeat","kind":"keystroke","chords":[{"mods":["alt"],"key":"ArrowDown"}],"repeatable":true,"action":"move_line_down"},
				"KeyY": {"canonical":"keystroke:shift+Home","kind":"keystroke","chords":[{"mods":["shift"],"key":"Home"}],"repeatable":false,"action":"sel_line_start"},
				"KeyZ": {"canonical":"keystroke:alt+ArrowUp@repeat","kind":"keystroke","chords":[{"mods":["alt"],"key":"ArrowUp"}],"repeatable":true,"action":"move_line_up"},
				"Period": {"canonical":"keystroke:meta+ArrowRight","kind":"keystroke","chords":[{"mods":["meta"],"key":"ArrowRight"}],"repeatable":false,"action":"snap_right"},
				"Quote": {"canonical":"keystroke:shift+meta+ArrowRight","kind":"keystroke","chords":[{"mods":["shift","meta"],"key":"ArrowRight"}],"repeatable":false,"action":"window_to_monitor_right"},
				"Semicolon": {"canonical":"keystroke:ctrl+ArrowRight@repeat","kind":"keystroke","chords":[{"mods":["ctrl"],"key":"ArrowRight"}],"repeatable":true,"action":"word_next"},
				"Slash": {"canonical":"keystroke:End","kind":"keystroke","chords":[{"mods":[],"key":"End"}],"repeatable":false,"action":"line_end"},
				"WheelDown": {"canonical":"keystroke:AudioVolumeDown@repeat","kind":"keystroke","chords":[{"mods":[],"key":"AudioVolumeDown"}],"repeatable":true,"action":"vol_down"},
				"WheelUp": {"canonical":"keystroke:AudioVolumeUp@repeat","kind":"keystroke","chords":[{"mods":[],"key":"AudioVolumeUp"}],"repeatable":true,"action":"vol_up"}
			}
		}
	}
};
