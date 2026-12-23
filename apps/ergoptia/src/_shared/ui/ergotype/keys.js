// packages/features/ergotype-engine/src/common/engine/keys.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Keys
 * DESCRIPTION:
 * The input and mapping engine of the typing trainer:
 * which physical keys type a character with a layout of
 * the Lab's library (the strokes the trainer shows on the keyboard and that
 * its drills restrict), and what a key press types. A press goes through the
 * « Essayer » tab's typist (layout_try/typing.js), so the trainer and the try
 * page read a layout the same way, levels and dead keys included.
 *
 * FEATURES & RATIONALE:
 * 1. Strokes: each character a layout types maps to its shortest sequence of
 *    presses, a physical key (KeyboardEvent code) and a level (base, Shift,
 *    AltGr, Shift+AltGr); a dead-key composition is the dead key's stroke and
 *    then the typed key's. Fewer presses win, then the lower level, then the
 *    earlier key in the layout's rows, so the result is stable.
 * 2. Emulation: a key press reads its code through the selected layout, so a
 *    visitor whose system has another layout still types the chosen one. The
 *    space bar types a space on every system layout; a library layout that
 *    does not list it (a few do not) still gets it, as on the real keyboard.
 * 3. Restriction: a drill passes the keys it allows; a character is typable
 *    only when every stroke of its sequence is on an allowed key and level.
 * 4. Pure: no DOM, no clock; the page turns a KeyboardEvent into a plain
 *    object. Fail fast on a layout without rows or an unknown level.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var TYPING_TRAINER_KEYS = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	// The physical space bar: every system layout types a space there.
	const SPACE_CODE = 'Space';
	const SPACE = ' ';
	// A dead key's rule for another dead key is keyed « dead:<state> » (typing.js).
	const DEAD_TYPED = 'dead:';
	// The modifiers each level holds, for the keyboard to show them pressed.
	const LEVEL_MODIFIERS = Object.freeze({
		base: Object.freeze([]),
		shift: Object.freeze(['shift']),
		altgr: Object.freeze(['altgr']),
		shift_altgr: Object.freeze(['shift', 'altgr'])
	});

	const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);

	/** Checks the typist a caller passes: the « Essayer » tab's (layout_try/typing.js). */
	function checkedTypist(typist) {
		if (!typist || !Array.isArray(typist.LEVELS) || typeof typist.create !== 'function')
			throw new Error('typing trainer: pass the « Essayer » typist (LAYOUT_TRY_TYPING)');
		return typist;
	}

	// ============================
	// ======= 2/ Strokes =========
	// ============================

	/**
	 * Every character a layout types, with its shortest stroke sequence.
	 * @param {{id: string, rows: object, dead?: object}} layout - A library layout.
	 * @param {object} typist - The « Essayer » typist (LAYOUT_TRY_TYPING), for its levels.
	 * @returns {Map<string, {code: string, level: string}[]>} Character to strokes.
	 */
	function strokeIndex(layout, typist) {
		if (!layout || typeof layout.id !== 'string' || !layout.rows || typeof layout.rows !== 'object')
			throw new Error('typing trainer: a layout needs an id and its rows');
		const levels = checkedTypist(typist).LEVELS;
		const dead = layout.dead || {};
		const direct = new Map();
		// Dead keys reachable by one press, with the stroke that opens them.
		const opens = new Map();
		const better = (a, b) =>
			a.length !== b.length
				? a.length < b.length
				: levels.indexOf(a[0].level) < levels.indexOf(b[0].level);
		const offer = (map, char, strokes) => {
			if (!map.has(char) || better(strokes, map.get(char))) map.set(char, strokes);
		};
		for (const [code, row] of Object.entries(layout.rows))
			for (let index = 0; index < levels.length; index++) {
				const cell = row[index];
				const stroke = { code, level: levels[index] };
				if (typeof cell === 'string' && cell !== '') offer(direct, cell, [stroke]);
				else if (cell && typeof cell.dead === 'string') {
					if (!own(dead, cell.dead))
						throw new Error(
							`typing trainer: ${layout.id} names the undeclared dead key ${cell.dead}`
						);
					offer(opens, cell.dead, [stroke]);
				}
			}
		if (!direct.has(SPACE)) direct.set(SPACE, [{ code: SPACE_CODE, level: levels[0] }]);
		const index = new Map(direct);
		for (const [state, opener] of opens)
			for (const [typed, result] of Object.entries(dead[state])) {
				if (typeof result !== 'string' || result === '' || typed.startsWith(DEAD_TYPED)) continue;
				const then = direct.get(typed);
				if (!then) continue;
				offer(index, result, opener.concat(then));
			}
		return index;
	}

	/**
	 * Whether a stroke sequence stays on the allowed keys and levels.
	 * @param {{code: string, level: string}[]} strokes
	 * @param {{codes?: Set<string>, levels?: Set<string>}} allowed - Absent sets allow all.
	 */
	function strokesAllowed(strokes, allowed) {
		return strokes.every(
			(stroke) =>
				(!allowed.codes || allowed.codes.has(stroke.code)) &&
				(!allowed.levels || allowed.levels.has(stroke.level))
		);
	}

	/**
	 * A predicate saying whether a text is typable with the layout's strokes on
	 * the allowed keys only.
	 * @param {Map<string, object[]>} index - From strokeIndex.
	 * @param {{codes?: Set<string>, levels?: Set<string>}} [allowed]
	 * @param {function(string): string[]} [acceptedOf] - The characters a key may type
	 *   for an expected one (TYPING_TRAINER_SESSION.accepted with the settings); the
	 *   expected character alone by default.
	 * @returns {function(string): boolean}
	 */
	function typableBy(index, allowed, acceptedOf) {
		const limits = allowed || {};
		const cache = new Map();
		return (text) => {
			for (const char of text) {
				if (!cache.has(char)) {
					const candidates = acceptedOf ? acceptedOf(char) : [char];
					cache.set(
						char,
						candidates.some((candidate) => {
							const strokes = index.get(candidate);
							return Boolean(strokes) && strokesAllowed(strokes, limits);
						})
					);
				}
				if (!cache.get(char)) return false;
			}
			return true;
		};
	}

	/**
	 * The modifiers the strokes of a character hold, by stroke.
	 * @param {string} level - A level id.
	 * @returns {readonly string[]}
	 */
	function modifiersOf(level) {
		if (!own(LEVEL_MODIFIERS, level)) throw new Error(`typing trainer: no level ${level}`);
		return LEVEL_MODIFIERS[level];
	}

	// ============================
	// ======= 3/ Input ===========
	// ============================

	/**
	 * An input that types with a layout whatever the system's layout is.
	 * @param {object} layout - A library layout.
	 * @param {object} typist - The « Essayer » typist (LAYOUT_TRY_TYPING).
	 * @returns {{press: function(object): {kind: string, text?: string}, reset: function(): void,
	 *   pending: function(): string|null}} press takes {code, shift, altgr, caps}
	 *   and answers {kind: 'text', text}, {kind: 'erase'} for Backspace,
	 *   {kind: 'wait'} while a dead key waits, or {kind: 'none'}.
	 */
	function emulatedInput(layout, typist) {
		const typing = checkedTypist(typist).create(layout);
		return {
			press(event) {
				if (event.code === 'Backspace') {
					typing.reset();
					return { kind: 'erase' };
				}
				const held = {
					shift: Boolean(event.shift),
					altgr: Boolean(event.altgr),
					caps: Boolean(event.caps)
				};
				const result = typing.press(event.code, held);
				if (!result.owned)
					return event.code === SPACE_CODE ? { kind: 'text', text: SPACE } : { kind: 'none' };
				if (result.text) return { kind: 'text', text: result.text };
				return result.pending !== null ? { kind: 'wait' } : { kind: 'none' };
			},
			reset: () => typing.reset(),
			pending: () => typing.pending()
		};
	}

	return Object.freeze({
		SPACE_CODE,
		LEVEL_MODIFIERS,
		strokeIndex,
		strokesAllowed,
		typableBy,
		modifiersOf,
		emulatedInput
	});
})();
