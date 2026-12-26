// packages/features/keyboard-web/_generated/web/keyboard_data.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: apps/ergoptia/src/_shared/core/text/data/domain/Terminators.spec.js
// Source: apps/ergoptia/src/_shared/settings/data/features/manifest.toml
// Source: apps/ergoptia/src/_shared/settings/data/value_schema/value_schema.json
// Source: apps/ergoptia/src/_shared/keyboard/engine/caps_word_auto_off.lua
// Source: packages/features/hotstrings/catalog/common/magic_key.json
// Run: node tools/build/site/gen-keyboard-web-rules.cjs
// ==========================================

// The hotstring delimiter catalogue in menu order ({ separator: true } between
// groups), as Terminators.spec.js declares it.
export const TERMINATORS = [
	{
		"key": "space",
		"chars": [
			" "
		],
		"label_key": "terminators.label_space",
		"default_enabled": true,
		"consume": false
	},
	{
		"key": "nbsp",
		"chars": [
			" "
		],
		"label_key": "terminators.label_nbsp",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "nnbsp",
		"chars": [
			" "
		],
		"label_key": "terminators.label_nnbsp",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "minus",
		"chars": [
			"-"
		],
		"label_key": "terminators.label_minus",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "underscore",
		"chars": [
			"_"
		],
		"label_key": "terminators.label_underscore",
		"default_enabled": false,
		"consume": false
	},
	{
		"separator": true
	},
	{
		"key": "tab",
		"chars": [
			"\t"
		],
		"label_key": "terminators.label_tab",
		"default_enabled": true,
		"consume": false
	},
	{
		"key": "enter",
		"chars": [
			"\r",
			"\n"
		],
		"label_key": "terminators.label_enter",
		"default_enabled": true,
		"consume": false
	},
	{
		"key": "star",
		"chars": [
			"★"
		],
		"label_key": "terminators.label_star",
		"default_enabled": true,
		"consume": true
	},
	{
		"separator": true
	},
	{
		"key": "comma",
		"chars": [
			","
		],
		"label_key": "terminators.label_comma",
		"default_enabled": true,
		"consume": false
	},
	{
		"key": "semicolon",
		"chars": [
			";"
		],
		"label_key": "terminators.label_semicolon",
		"default_enabled": true,
		"consume": false
	},
	{
		"key": "period",
		"chars": [
			"."
		],
		"label_key": "terminators.label_period",
		"default_enabled": true,
		"consume": false
	},
	{
		"key": "ellipsis",
		"chars": [
			"…"
		],
		"label_key": "terminators.label_ellipsis",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "exclam",
		"chars": [
			"!"
		],
		"label_key": "terminators.label_exclam",
		"default_enabled": true,
		"consume": false
	},
	{
		"key": "question",
		"chars": [
			"?"
		],
		"label_key": "terminators.label_question",
		"default_enabled": true,
		"consume": false
	},
	{
		"key": "colon",
		"chars": [
			":"
		],
		"label_key": "terminators.label_colon",
		"default_enabled": true,
		"consume": false
	},
	{
		"separator": true
	},
	{
		"key": "parenright",
		"chars": [
			")"
		],
		"label_key": "terminators.label_parenright",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "braceright",
		"chars": [
			"}"
		],
		"label_key": "terminators.label_braceright",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "bracketright",
		"chars": [
			"]"
		],
		"label_key": "terminators.label_bracketright",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "anglebracketright",
		"chars": [
			">"
		],
		"label_key": "terminators.label_anglebracketright",
		"default_enabled": false,
		"consume": false
	},
	{
		"separator": true
	},
	{
		"key": "apostrophe_typo",
		"chars": [
			"’"
		],
		"label_key": "terminators.label_apostrophe_typo",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "apostrophe_straight",
		"chars": [
			"'"
		],
		"label_key": "terminators.label_apostrophe_straight",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "quote",
		"chars": [
			"\""
		],
		"label_key": "terminators.label_quote",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "equal",
		"chars": [
			"="
		],
		"label_key": "terminators.label_equal",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "slash",
		"chars": [
			"/"
		],
		"label_key": "terminators.label_slash",
		"default_enabled": false,
		"consume": false
	},
	{
		"key": "backslash",
		"chars": [
			"\\"
		],
		"label_key": "terminators.label_backslash",
		"default_enabled": false,
		"consume": false
	}
];

// [shortcuts.caps_word]: defaults, pointer kinds in manifest order, the
// delay declaration of value_schema.json and the policy lists of keys.
export const CAPS_WORD = {
	"defaults": {
		"idle_timeout_seconds": 10,
		"terminators": [
			"space",
			"nbsp",
			"nnbsp",
			"tab",
			"enter",
			"comma",
			"semicolon",
			"period"
		],
		"key_kinds": {
			"navigation": true,
			"shortcut": true,
			"tap_action": true,
			"other_key": true,
			"deletion": false
		},
		"pointer": {
			"gesture": true,
			"pointer_motion": true,
			"left_click": true,
			"right_click": true,
			"middle_click": true,
			"other_buttons": true
		}
	},
	"pointer_kinds": [
		"gesture",
		"pointer_motion",
		"left_click",
		"right_click",
		"middle_click",
		"other_buttons"
	],
	"idle_declaration": {
		"type": "decimal",
		"min": 0,
		"max": 3600,
		"special": [
			0
		]
	},
	"deletion_keys": [
		"backspace",
		"delete"
	],
	"navigation_keys": [
		"up",
		"down",
		"left",
		"right",
		"home",
		"end",
		"page_up",
		"page_down"
	],
	"waiting_keys": [
		"shift",
		"ctrl",
		"alt",
		"meta",
		"altgr",
		"caps_lock"
	]
};

// magic_key.json and the manifest defaults of hotstrings.trigger_char and
// hotstrings.repeat_key_enabled.
export const MAGIC_KEY = {
	"marker": "★",
	"layout_families": [
		{
			"id": "azerty",
			"base": {
				"KeyQ": "a",
				"KeyW": "z",
				"KeyA": "q"
			},
			"default_char": "ù"
		},
		{
			"id": "qwerty",
			"base": {
				"KeyQ": "q",
				"KeyW": "w",
				"KeyY": "y",
				"KeyA": "a"
			},
			"default_char": ";"
		}
	],
	"trigger_char_default": "★",
	"repeat_key_enabled_default": false,
	"repeat_key_enabled_recommended": true
};
