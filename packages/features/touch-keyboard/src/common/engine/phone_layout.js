// packages/features/touch-keyboard/src/common/engine/phone_layout.js

/**
 * ==============================================================================
 * MODULE: A Layout As The Phone Keyboards Read It
 * DESCRIPTION:
 * Turns a layout of the shared library, or one any reader of the Lab gave
 * (layout_formats.js), into the shape the Android and iOS keyboards keep: four
 * levels for each key and a table for each dead key, all of them texts.
 *
 * FEATURES & RATIONALE:
 * 1. One owner: the layouts the apps carry and the ones a user brings go through
 *    the same conversion, so the same layout types the same on both ways in.
 * 2. A phone has no place for the levels after the fourth. Who brings a layout
 *    says so first, with the Lab's own words (LAYOUT_FORMATS.levelLosses).
 * 3. A classic script that defines one global, for the page the apps open and
 *    for the build of the apps, which runs it in a function.
 * ==============================================================================
 */

/* exported PHONE_LAYOUT */
var PHONE_LAYOUT = (function () {
	'use strict';

	/** A value that starts with this character names a dead key (Layout.java, Layout.swift). */
	const DEAD = '\u0001';
	/** What the library writes before a dead key typed after another one. */
	const DEAD_TYPED = 'dead:';
	const LEVELS = 4;
	/** Keys of a computer that the phones draw themselves, whatever the layout. */
	const OWN_KEYS = ['Enter', 'Tab'];

	/** A cell of the library as one text; null for nothing. */
	function value(cell) {
		if (cell === null || cell === undefined) return null;
		if (typeof cell === 'string') return cell;
		return cell.dead ? DEAD + cell.dead : null;
	}

	/** The four levels of each key. */
	function rowsOf(layout) {
		const rows = {};
		for (const [code, levels] of Object.entries(layout.rows))
			if (!OWN_KEYS.includes(code)) rows[code] = levels.slice(0, LEVELS).map(value);
		return rows;
	}

	/** What each dead key makes of each sign, dead keys included. */
	function deadOf(layout) {
		const dead = {};
		for (const [name, table] of Object.entries(layout.dead || {})) {
			dead[name] = {};
			for (const [typed, made] of Object.entries(table)) {
				const text = value(made);
				if (text === null) continue;
				const key = typed.startsWith(DEAD_TYPED) ? DEAD + typed.slice(DEAD_TYPED.length) : typed;
				dead[name][key] = text;
			}
		}
		return dead;
	}

	/**
	 * A layout as the phones keep it.
	 * @param {object} layout - The layout, in the library's shape.
	 * @returns {{name: string, language: string, rows: object, dead: object}}
	 */
	function from(layout) {
		return {
			name: layout.name,
			language: layout.language || '',
			rows: rowsOf(layout),
			dead: deadOf(layout)
		};
	}

	/** One text as a cell of the library. */
	function cell(text) {
		if (text === null || text === undefined || text === '') return null;
		return text.startsWith(DEAD) ? { dead: text.slice(DEAD.length) } : text;
	}

	/**
	 * A layout of the phones as the library writes one: from()'s reverse.
	 * @param {{name: string, language?: string, rows: object, dead?: object}} layout - As the phones keep it.
	 * @returns {object} The layout, in the library's shape.
	 */
	function to(layout) {
		const rows = {};
		for (const [code, levels] of Object.entries(layout.rows))
			rows[code] = Array.from({ length: LEVELS }, (_, level) => cell(levels[level]));
		const dead = {};
		for (const [name, table] of Object.entries(layout.dead || {})) {
			dead[name] = {};
			for (const [typed, made] of Object.entries(table)) {
				const key = typed.startsWith(DEAD) ? DEAD_TYPED + typed.slice(DEAD.length) : typed;
				dead[name][key] = cell(made);
			}
		}
		return { id: layout.name, name: layout.name, language: layout.language || '', rows, dead };
	}

	return Object.freeze({ DEAD, from, to });
})();
