// _shared/ui/remap_import/core.js

/**
 * ==============================================================================
 * MODULE: Remap Import Core
 * DESCRIPTION:
 * Reads the key remaps of other tools (Karabiner-Elements, Kanata, KMonad,
 * keyd, xremap, AutoHotkey, PowerToys Keyboard Manager, QMK and ZMK keymaps)
 * and says, item by item, what Ergoptia's tap-hold settings can reproduce
 * and why the rest cannot. The hotstring import dialog and `npm run migrate
 * -- --remaps` both run it; nothing here writes a setting.
 *
 * FEATURES & RATIONALE:
 * 1. One model: a reader reports each remap as { key, tap, hold, kind,
 *    where } in a common key vocabulary (the readers translate their own
 *    names); kind is tap_hold, remap, shortcut, combo, layer_key, macro or
 *    other.
 * 2. The mapping rules are Ergoptia's own: a tap-hold lives on a key of the
 *    tap-hold catalogue (_shared/tap_hold/data/defaults.toml, passed in), taps
 *    an action of the action catalogue or the key itself, and holds a
 *    modifier of the hold picker or the nav layer. Everything else is listed
 *    with a closed reason code (import.remap_reason.* in every locale).
 * 3. The result is a TOML fragment of [tap_hold.keys.<id>] sections the user
 *    reviews and pastes, or applies from the tap-hold settings of each driver:
 *    the drivers' writers own tap_hold.toml (it keeps other drivers' leaves).
 *
 * Contract: the design page hotstring-import.md (section « Remaps »).
 * ==============================================================================
 */

// eslint-disable-next-line no-unused-vars
var REMAP_IMPORT = (function () {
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

	const formats = [];

	/**
	 * The tap-hold rules the judge applies, from the generated
	 * REMAP_IMPORT_CATALOG (_shared/tap_hold/data/defaults.toml and
	 * _shared/shortcuts/data/actions/actions.toml).
	 * @param {Object} data - { keys, actions, layers, modifiers } arrays.
	 * @returns {Object} The same as sets, modifiers in the hold picker's order.
	 */
	function catalogue(data) {
		for (const field of ['keys', 'actions', 'layers', 'modifiers'])
			if (!Array.isArray(data[field]) || !data[field].length)
				throw new Error(`remap import: the catalogue has no ${field}`);
		return {
			keys: new Set(data.keys),
			actions: new Set(data.actions),
			layers: new Set(data.layers),
			modifiers: new Set(data.modifiers)
		};
	}

	function registerFormat(format) {
		if (
			!format ||
			typeof format.id !== 'string' ||
			typeof format.detect !== 'function' ||
			typeof format.parse !== 'function'
		)
			throw new Error('remap import: a format needs id, detect() and parse()');
		if (formats.some((known) => known.id === format.id))
			throw new Error(`remap import: ${format.id} is registered twice`);
		formats.push(Object.freeze(format));
	}

	/**
	 * Splits a Lisp-like source (Kanata, KMonad) into nested lists; comments
	 * (;; and #| |#) are dropped and strings kept whole.
	 * @param {string} text - The source.
	 * @returns {Array} The top-level forms.
	 */
	function parseSexp(text) {
		const tokens = [];
		const pattern = /#\|[\s\S]*?\|#|;;[^\n]*|"(?:\\.|[^"\\])*"|[()]|[^\s()]+/g;
		for (const match of text.matchAll(pattern)) {
			if (match[0].startsWith('#|') || match[0].startsWith(';;')) continue;
			tokens.push(match[0]);
		}
		let index = 0;
		const read = () => {
			const token = tokens[index++];
			if (token === '(') {
				const list = [];
				while (index < tokens.length && tokens[index] !== ')') list.push(read());
				index++;
				return list;
			}
			return token;
		};
		const forms = [];
		while (index < tokens.length) forms.push(read());
		return forms;
	}

	/**
	 * Decides what Ergoptia can do with one remap.
	 * @param {Object} item - { key, tap, hold, kind, where, label }.
	 * @param {Object} catalog - catalogue() of the generated REMAP_IMPORT_CATALOG.
	 * @returns {Object} The item with { maps, reason, setting }.
	 */
	function judge(item, catalog) {
		const result = Object.assign({ maps: false, reason: null, setting: null }, item);
		const fail = (reason) => Object.assign(result, { reason });
		if (item.reason) return fail(item.reason);
		if (item.kind === KIND.SHORTCUT) return fail(REASON.SHORTCUT);
		if (item.kind === KIND.COMBO) return fail(REASON.COMBO);
		if (item.kind === KIND.MACRO) return fail(REASON.MACRO);
		if (item.kind === KIND.OTHER) return fail(REASON.UNREADABLE);
		if (!catalog.keys.has(item.key)) return fail(REASON.KEY_NOT_IN_CATALOG);
		const setting = {};
		// A key remapped to a modifier holds it and taps nothing.
		if (item.kind === KIND.REMAP && !item.hold && MODIFIER_OF_KEY[item.tap]) {
			if (!catalog.modifiers.has(MODIFIER_OF_KEY[item.tap])) return fail(REASON.HOLD_NOT_AVAILABLE);
			return Object.assign(result, {
				maps: true,
				setting: { tap_action: 'none', hold_modifier: MODIFIER_OF_KEY[item.tap] }
			});
		}
		if (item.tap !== undefined && item.tap !== null) {
			if (item.tap === item.key) setting.tap_action = '';
			else if (item.tap === 'none') setting.tap_action = 'none';
			else if (KEY_TAP_ACTIONS[item.tap] && catalog.actions.has(KEY_TAP_ACTIONS[item.tap]))
				setting.tap_action = KEY_TAP_ACTIONS[item.tap];
			else if (catalog.actions.has(item.tap)) setting.tap_action = item.tap;
			else return fail(REASON.TAP_NOT_AN_ACTION);
		}
		if (item.hold) {
			if (item.hold.layer !== undefined) {
				if (!catalog.layers.has(item.hold.layer)) return fail(REASON.LAYER_NOT_AVAILABLE);
				setting.hold_layer = item.hold.layer;
			} else {
				const modifiers = item.hold.modifiers || [];
				if (!modifiers.length || modifiers.some((modifier) => !catalog.modifiers.has(modifier)))
					return fail(REASON.HOLD_NOT_AVAILABLE);
				// The order of the hold picker, as tap_hold.toml writes it.
				setting.hold_modifier = [...catalog.modifiers]
					.filter((modifier) => modifiers.includes(modifier))
					.join('+');
			}
		} else setting.hold_modifier = '';
		return Object.assign(result, { maps: true, setting });
	}

	/**
	 * Reads a source and judges every item.
	 * @param {Object} source - A HOTSTRING_IMPORT source ({ name, files }).
	 * @param {Object} catalog - See judge().
	 * @param {string} [formatId] - The format the user chose.
	 * @returns {{format: ?string, source: string, items: Array<Object>}} The report.
	 */
	function parse(source, catalog, formatId) {
		const id = formatId || (detect(source)[0] || {}).id;
		if (!id) return { format: null, source: source.name, items: [] };
		const format = formats.find((known) => known.id === id);
		if (!format) throw new Error(`remap import: unknown format ${id}`);
		const items = [];
		const add = (item) => items.push(item);
		format.parse(source, { KIND, REASON, add, parseSexp, MODIFIER_OF_KEY });
		return { format: id, source: source.name, items: items.map((item) => judge(item, catalog)) };
	}

	function detect(source) {
		return formats
			.map((format) => {
				try {
					return { id: format.id, score: format.detect(source) };
				} catch (_) {
					return { id: format.id, score: 0 };
				}
			})
			.filter((candidate) => candidate.score > 0)
			.sort((a, b) => b.score - a.score);
	}

	/**
	 * The reports a source gets: its hotstrings, its remaps, or both when the
	 * two readers share one file (an AutoHotkey script; the catalogue's
	 * same_file_as). Otherwise the better recognized kind wins: a remap file is
	 * reported, never imported as hotstrings.
	 * @param {Object} source - A HOTSTRING_IMPORT source.
	 * @param {Array<{id: string, score: number}>} hotstrings - HOTSTRING_IMPORT.detect(source).
	 * @param {function(string): Object} entryOf - HOTSTRING_IMPORT.catalogueEntry.
	 * @returns {{hotstrings: ?string, remaps: ?string}} The reader of each report; both null
	 *   for a source nothing recognizes.
	 */
	function reports(source, hotstrings, entryOf) {
		const remap = detect(source)[0];
		const hotstring = hotstrings[0];
		if (!remap || !hotstring)
			return { hotstrings: hotstring ? hotstring.id : null, remaps: remap ? remap.id : null };
		if (entryOf(remap.id).same_file_as === hotstring.id)
			return { hotstrings: hotstring.id, remaps: remap.id };
		return remap.score > hotstring.score
			? { hotstrings: null, remaps: remap.id }
			: { hotstrings: hotstring.id, remaps: null };
	}

	/**
	 * The [tap_hold.keys.<id>] sections of the items that map, the last one of
	 * a key winning as in the source tools.
	 * @param {Array<Object>} items - Judged items.
	 * @returns {string} The TOML fragment ('' when nothing maps).
	 */
	function fragment(items) {
		const byKey = new Map();
		for (const item of items) if (item.maps) byKey.set(item.key, item.setting);
		const lines = [];
		for (const [key, setting] of byKey) {
			lines.push(`[tap_hold.keys.${key}]`);
			for (const [field, value] of Object.entries(setting))
				lines.push(`${field} = ${JSON.stringify(value)}`);
			lines.push('');
		}
		return lines.join('\n');
	}

	return Object.freeze({
		KIND,
		REASON,
		registerFormat,
		catalogue,
		get formats() {
			return formats.slice();
		},
		parseSexp,
		detect,
		reports,
		parse,
		judge,
		fragment
	});
})();
