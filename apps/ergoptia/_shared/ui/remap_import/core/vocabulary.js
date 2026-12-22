// _shared/ui/remap_import/core/vocabulary.js

/**
 * ==============================================================================
 * MODULE: Remap Import — Vocabularies
 * DESCRIPTION:
 * The kinds of a remap, the closed reasons why one cannot be reproduced, and
 * the common key names the readers translate to. It declares the object the
 * modules of the library register on; core.js publishes what the page and the
 * command line call.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var REMAP_IMPORT_PARTS = (function () {
	'use strict';

	const KIND = Object.freeze({
		TAP_HOLD: 'tap_hold',
		REMAP: 'remap',
		SHORTCUT: 'shortcut',
		COMBO: 'combo',
		LAYER_KEY: 'layer_key',
		MACRO: 'macro',
		OTHER: 'other'
	});

	// Why an item cannot be reproduced. Each has an import.remap_reason.* key.
	const REASON = Object.freeze({
		KEY_NOT_IN_CATALOG: 'key_not_in_catalog',
		TAP_NOT_AN_ACTION: 'tap_not_an_action',
		HOLD_NOT_AVAILABLE: 'hold_not_available',
		LAYER_NOT_AVAILABLE: 'layer_not_available',
		SHORTCUT: 'shortcut',
		COMBO: 'combo',
		MACRO: 'macro',
		APP_SPECIFIC: 'app_specific',
		MOUSE: 'mouse',
		UNREADABLE: 'unreadable'
	});

	// The common key vocabulary the readers translate to: the tap-hold catalogue
	// ids for the keys it has, the action ids for the keys a tap can send, and
	// lowercase names for every other key.
	const KEY_TAP_ACTIONS = {
		escape: 'escape',
		enter: 'enter',
		tab: 'tab',
		backspace: 'backspace',
		delete: 'delete',
		space: 'space',
		caps_lock: 'caps_lock',
		home: 'home',
		end: 'end',
		page_up: 'page_up',
		page_down: 'page_down',
		up: 'arrow_up',
		down: 'arrow_down',
		left: 'arrow_left',
		right: 'arrow_right'
	};

	// A modifier key read as a modifier when it is the hold or the target of a remap.
	const MODIFIER_OF_KEY = {
		left_ctrl: 'ctrl',
		right_ctrl: 'ctrl',
		left_shift: 'shift',
		right_shift: 'shift',
		left_alt: 'alt',
		alt_gr: 'alt_gr',
		win: 'win',
		right_win: 'win'
	};

	return { KIND, REASON, KEY_TAP_ACTIONS, MODIFIER_OF_KEY };
})();
