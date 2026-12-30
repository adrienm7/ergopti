// packages/features/ergotype-engine/src/common/engine/board.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Board
 * DESCRIPTION:
 * What the typing trainer gives @ergopti/keyviz to draw a layout of
 * the Lab's library: keyviz reads a .keylayout into its model (per physical
 * key, the cell each layer types, and every dead key's outputs); a library
 * layout holds the same facts as rows of four levels and dead-key tables, so
 * this module writes that model from the rows. keyviz itself is not changed
 * and draws it as it draws any layout. Also the per-key options that mark
 * the next key to type and the modifiers it needs, and the layer the board
 * shows for it.
 *
 * FEATURES & RATIONALE:
 * 1. Levels map to keyviz layers one to one: base, Shift, AltGr (option),
 *    Shift+AltGr (shift_option); a dead key's terminator is its rule for
 *    Space, as typing.js types it.
 * 2. A dead key's outputs follow its rules for each character typed; a rule
 *    entering another dead key is a dead cell, so the board can chain them.
 * 3. Pure: no DOM; the page mounts keyviz. Fail fast on an undeclared dead key.
 * 4. The board reads as the site's (keyviz's classic look, maintainer
 *    2026-12-21): keycaps (a letter shows its capital, a different Shift
 *    output stacked over the base), the layout's name on the space bar; a
 *    character on AltGr shows that layer alone, and a waiting dead key its
 *    outputs, so the next key is always drawn with what it types.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var TYPING_TRAINER_BOARD = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	// The keyviz layer of each library level, in the rows' order.
	const LAYERS = Object.freeze([
		Object.freeze({ level: 'base', layer: 'base', modifiers: Object.freeze([]) }),
		Object.freeze({ level: 'shift', layer: 'shift', modifiers: Object.freeze(['shift']) }),
		Object.freeze({ level: 'altgr', layer: 'option', modifiers: Object.freeze(['option']) }),
		Object.freeze({
			level: 'shift_altgr',
			layer: 'shift_option',
			modifiers: Object.freeze(['shift', 'option'])
		})
	]);
	// The keys a modifier of a level is held with, by keyviz geometry id.
	const MODIFIER_KEYS = Object.freeze({
		shift: Object.freeze(['ShiftLeft', 'ShiftRight']),
		altgr: Object.freeze(['AltRight'])
	});
	const DEAD_TYPED = 'dead:';
	const SPACE = ' ';
	// The library's rows are keyed like an ISO board (IntlBackslash beside the left Shift).
	const CONVENTION = 'iso';
	// The class keyviz gives a held modifier; the next key gets the trainer's own.
	const PRESSED_CLASS = 'keyviz-pressed';
	const NEXT_CLASS = 'tr-next-key';
	// A key just pressed: right or wrong, for the board to light it up.
	const HIT_CLASSES = Object.freeze({ right: 'tr-key-right', wrong: 'tr-key-wrong' });

	// The keycap view of the base and Shift layers (keyviz's keycap slots).
	const KEYCAP_SLOTS = Object.freeze(['base', 'shift']);
	// The key that carries the layout's name.
	const SPACE_ID = 'Space';

	const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);

	// ============================
	// ======= 2/ Model ===========
	// ============================

	/**
	 * The keyviz layout model of a library layout.
	 * @param {{id: string, name?: string, rows: object, dead?: object}} layout
	 * @returns {object} {name, convention, layers, combinations, keys, deadKeys, unmappedCodes}.
	 */
	function keyvizModel(layout) {
		if (!layout || typeof layout.id !== 'string' || !layout.rows || typeof layout.rows !== 'object')
			throw new Error('typing trainer: a layout needs an id and its rows');
		const dead = layout.dead || {};
		const table = (state) => {
			if (!own(dead, state))
				throw new Error(`typing trainer: ${layout.id} names the undeclared dead key ${state}`);
			return dead[state];
		};
		const terminator = (state) => {
			const rule = table(state)[SPACE];
			return typeof rule === 'string' ? rule : '';
		};
		const deadCell = (state) => ({ kind: 'dead', state, terminator: terminator(state) });

		/** The cells of every key, as typed directly or after a dead key. */
		const cellsAfter = (state) => {
			const keys = {};
			for (const [code, row] of Object.entries(layout.rows)) {
				const out = {};
				LAYERS.forEach((entry, index) => {
					const cell = row[index];
					let drawn = null;
					if (state === null) {
						if (typeof cell === 'string' && cell !== '') drawn = { kind: 'text', text: cell };
						else if (cell && typeof cell.dead === 'string') drawn = deadCell(cell.dead);
					} else {
						const key = cell && typeof cell.dead === 'string' ? DEAD_TYPED + cell.dead : cell;
						const rule =
							typeof key === 'string' && own(table(state), key) ? table(state)[key] : null;
						if (typeof rule === 'string' && rule !== '') drawn = { kind: 'text', text: rule };
						else if (rule && typeof rule.dead === 'string') drawn = deadCell(rule.dead);
					}
					if (drawn) out[entry.layer] = drawn;
				});
				if (Object.keys(out).length) keys[code] = out;
			}
			return keys;
		};

		const deadKeys = {};
		for (const state of Object.keys(dead).sort())
			deadKeys[state] = { state, terminator: terminator(state), keys: cellsAfter(state) };
		return {
			name: layout.name || layout.id,
			convention: CONVENTION,
			layers: LAYERS.map((entry, index) => ({
				id: entry.layer,
				index,
				modifiers: [...entry.modifiers]
			})),
			combinations: Object.fromEntries(LAYERS.map((entry) => [entry.layer, entry.layer])),
			keys: cellsAfter(null),
			deadKeys,
			unmappedCodes: []
		};
	}

	// ============================
	// ======= 3/ Marks ===========
	// ============================

	/**
	 * The keyviz `keys` option marking the next stroke: its key and the
	 * modifiers its level holds.
	 * @param {{code: string, level: string}|null} stroke - The next stroke, or none.
	 * @param {Set<string>} ids - The geometry's key ids.
	 * @param {{code: string, right: boolean}|null} [hit] - The key just pressed.
	 * @returns {Object<string,{classes: string[]}>}
	 */
	function marks(stroke, ids, hit) {
		const out = {};
		if (hit && ids.has(hit.code))
			out[hit.code] = { classes: [hit.right ? HIT_CLASSES.right : HIT_CLASSES.wrong] };
		if (!stroke) return out;
		const entry = LAYERS.find((layer) => layer.level === stroke.level);
		if (!entry) throw new Error(`typing trainer: no level ${stroke.level}`);
		if (ids.has(stroke.code))
			out[stroke.code] = {
				classes: [...(out[stroke.code] ? out[stroke.code].classes : []), NEXT_CLASS]
			};
		const held = stroke.level === 'base' ? [] : stroke.level.split('_');
		for (const modifier of held)
			for (const id of MODIFIER_KEYS[modifier])
				if (ids.has(id)) out[id] = { classes: [PRESSED_CLASS] };
		return out;
	}

	/**
	 * The keyviz options of the board for the next stroke: the layer its
	 * key types on (keycaps for the base and Shift, the AltGr layers alone),
	 * the dead key that waits, the marks and the layout's name on the space bar.
	 * Every layer option is set, so an update replaces the previous one.
	 * @param {{stroke: {code: string, level: string}|null, pending: string|null,
	 *   name: string, ids: Set<string>, hit?: {code: string, right: boolean}|null}} next
	 * @returns {object} keyviz options: slots, keycap, single, deadKey, keys.
	 */
	function drawing(next) {
		const { stroke, pending, name, ids, hit } = next;
		if (typeof name !== 'string' || name === '')
			throw new Error('typing trainer: a board needs its name');
		const keys = marks(stroke, ids, hit || null);
		if (ids.has(SPACE_ID)) keys[SPACE_ID] = { ...(keys[SPACE_ID] || {}), caption: name };
		const entry = stroke ? LAYERS.find((layer) => layer.level === stroke.level) : LAYERS[0];
		const alone = entry.layer === 'option' || entry.layer === 'shift_option';
		return {
			slots: alone ? undefined : [...KEYCAP_SLOTS],
			keycap: !alone,
			single: alone ? entry.layer : undefined,
			deadKey: typeof pending === 'string' ? pending : null,
			keys
		};
	}

	return Object.freeze({ LAYERS, NEXT_CLASS, HIT_CLASSES, keyvizModel, marks, drawing });
})();
