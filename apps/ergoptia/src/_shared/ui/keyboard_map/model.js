// _shared/ui/keyboard_map/model.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map Model
 * DESCRIPTION:
 * « My keyboard » shows what every key does now. Each driver sends one snapshot
 * of its live state, a flat list of rows with no meaning added; this module
 * turns it into the entries the window draws, lists and searches, and finds the
 * rows that hide one another.
 *
 * THE SNAPSHOT (schema 1):
 *   os        'windows', 'macos' or 'linux'
 *   paused    whether the driver is paused
 *   layout    the name of the layout in use
 *   levels    {base, shift, altgr, shift_altgr}, each {W3C code: what the key
 *             types}, a text or {dead: accent}; a level the driver cannot read
 *             is left out
 *   labels    action id -> its label in the user's language, sign included
 *   layers    layer id -> its name, for the layers the user named
 *   rows      [{family, keys, modifiers, taps, hold, action, opens, binding, layer, where, on, reason, ref}]
 * A row says « when these keys are used this way, do this »:
 *   family    one of FAMILIES
 *   keys      key ids as the driver names them, W3C codes, or char:<character>
 *             for a key asked by what it types; first key first
 *   modifiers modifier ids held with them (a shortcut)
 *   taps      how many taps (1 when left out); hold: held instead of tapped
 *   action    what runs, an action id; or opens, the layer a hold opens; or
 *             binding, what a layer's file writes on the key (LayerModel says it)
 *   layer     the layer this key belongs to (family layer alone)
 *   where     the gesture's own name (family gesture alone, which has no key)
 *   on        whether it runs now; reason: a locale key saying why it does not
 *   ref       what the driver needs to open the editor of this row, given back
 *
 * FEATURES & RATIONALE:
 * 1. Pure and shared: the three drivers replay one corpus
 *    (_shared/tests/corpus/keyboard_map), and none of them judges a conflict.
 * 2. A row the model cannot read is refused with its place, never skipped: a
 *    map that leaves something out lies.
 * 3. PRECEDENCE is the order the drivers ask: a pair answers before the layer
 *    its first key holds, and macOS's fixed rules before everything.
 * ==============================================================================
 */

const KeyboardMapModel = (function () {
	'use strict';

	const SCHEMA = 1;
	const SYSTEMS = Object.freeze(['windows', 'macos', 'linux']);
	const FAMILIES = Object.freeze([
		'fixed',
		'key',
		'tap_hold',
		'pair',
		'chord',
		'release',
		'sequence',
		'script',
		'layer',
		'shortcut',
		'gesture'
	]);
	const LEVELS = Object.freeze(['base', 'shift', 'altgr', 'shift_altgr']);
	const CHARACTER = 'char:';
	// Which family answers first when two ask for one key under one held key.
	const PRECEDENCE = Object.freeze(['fixed', 'pair', 'script', 'layer', 'shortcut']);

	// The physical key of each key id whose W3C code is not the id itself in
	// capitals (caps_lock is CapsLock). The macOS ids are Karabiner's.
	const KEY_CODES = Object.freeze({
		left_shift: 'ShiftLeft',
		right_shift: 'ShiftRight',
		left_ctrl: 'ControlLeft',
		left_control: 'ControlLeft',
		right_ctrl: 'ControlRight',
		right_control: 'ControlRight',
		left_alt: 'AltLeft',
		left_option: 'AltLeft',
		alt_gr: 'AltRight',
		right_option: 'AltRight',
		win: 'MetaLeft',
		left_command: 'MetaLeft',
		right_command: 'MetaRight',
		spacebar: 'Space',
		return_or_enter: 'Enter',
		delete_or_backspace: 'Backspace',
		delete_forward: 'Delete'
	});
	const KEY_ID = /^[a-z][a-z0-9]*(?:_[a-z0-9]+)*$/;
	const KEY_CODE = /^[A-Z][A-Za-z0-9]*$/;

	/** Refuses a snapshot, naming the place that is wrong. */
	function refuse(place, message) {
		throw new Error(`keyboard map: ${place} ${message}`);
	}

	/**
	 * The W3C code of a key.
	 * @param {string} key - A driver's key id, or a code.
	 * @returns {string|null} null when it is neither.
	 */
	function codeOf(key) {
		if (typeof key !== 'string') return null;
		if (KEY_CODE.test(key)) return key;
		if (!KEY_ID.test(key)) return null;
		if (Object.prototype.hasOwnProperty.call(KEY_CODES, key)) return KEY_CODES[key];
		return key.replace(/(?:^|_)([a-z0-9])/g, (_, letter) => letter.toUpperCase());
	}

	const isText = (value) => typeof value === 'string' && value !== '';

	/** What a row does: the action it runs, the layer its hold opens, or its layer's binding. */
	function effectOf(row, place, labels) {
		if (row.family === 'layer') {
			if (row.binding === undefined) refuse(`${place}.binding`, 'is missing');
			return { action: null, opens: null, label: null, binding: row.binding };
		}
		if (isText(row.action) === isText(row.opens))
			refuse(place, 'needs an action, or a layer to open');
		if (row.opens) return { action: null, opens: row.opens, label: null };
		const label = Object.prototype.hasOwnProperty.call(labels, row.action)
			? labels[row.action]
			: null;
		if (!isText(label)) refuse(place, `runs « ${row.action} », which has no label`);
		return { action: row.action, opens: null, label };
	}

	/** The keys of a row: their codes, null for a character no key types alone. */
	function keysOf(row, place, typed) {
		if (!Array.isArray(row.keys)) refuse(`${place}.keys`, 'must be a list');
		if ((row.keys.length === 0) !== (row.family === 'gesture'))
			refuse(`${place}.keys`, 'names no key');
		if (isText(row.where) !== (row.family === 'gesture'))
			refuse(`${place}.where`, 'names its gesture');
		return row.keys.map((key) => {
			if (typeof key === 'string' && key.startsWith(CHARACTER) && key !== CHARACTER) {
				const character = key.slice(CHARACTER.length);
				return { code: typed.get(character) || null, character };
			}
			return { code: codeOf(key) || refuse(`${place}.keys`, `« ${key} »`), character: null };
		});
	}

	/** One row as an entry, or an error naming the row. */
	function entryOf(row, index, labels, typed) {
		const place = `rows[${index}]`;
		if (!row || typeof row !== 'object') refuse(place, 'must be an object');
		if (!FAMILIES.includes(row.family)) refuse(`${place}.family`, `« ${row.family} » is unknown`);
		const keys = keysOf(row, place, typed);
		const taps = row.taps === undefined ? 1 : row.taps;
		if (!Number.isInteger(taps) || taps < 1) refuse(`${place}.taps`, 'must count from 1');
		if (isText(row.layer) !== (row.family === 'layer'))
			refuse(`${place}.layer`, 'names its own layer');
		if (typeof row.on !== 'boolean') refuse(`${place}.on`, 'must be true or false');
		return {
			family: row.family,
			codes: keys.map(({ code }) => code),
			characters: keys.map(({ character }) => character),
			where: row.where || null,
			modifiers: (row.modifiers || []).slice(),
			taps,
			hold: row.hold === true,
			layer: row.layer || null,
			...effectOf(row, place, labels),
			on: row.on,
			reason: row.reason || null,
			ref: row.ref === undefined ? null : row.ref
		};
	}

	/** The layers the keys held now open: layer id -> the codes holding it. */
	function holdersOf(entries) {
		const holders = new Map();
		for (const entry of entries)
			if (entry.on && entry.hold && entry.opens)
				holders.set(entry.opens, [...(holders.get(entry.opens) || []), entry.codes[0]]);
		return holders;
	}

	/**
	 * Where an entry is asked for: « this key while that one is held ». A layer's
	 * key is asked under each key that holds the layer.
	 * @returns {string[]} None for an entry no other can hide.
	 */
	function occasions(entry, holders) {
		if (entry.codes.includes(null)) return [];
		const last = entry.codes[entry.codes.length - 1];
		if (entry.family === 'layer')
			return (holders.get(entry.layer) || []).map((held) => `${held} ${last}`);
		if (PRECEDENCE.includes(entry.family) && entry.codes.length === 2)
			return [`${entry.codes[0]} ${last}`];
		if (entry.modifiers.length) return [`${entry.modifiers.slice().sort().join('+')} ${last}`];
		return [];
	}

	/**
	 * The entries that hide one another, each place once: the family asked first
	 * wins, whatever the entry (the tap and the hold of one pair share a place).
	 * @param {object[]} entries - With their ids.
	 * @returns {{held: string, code: string, winner: string, hidden: string[]}[]}
	 */
	function conflictsOf(entries) {
		const holders = holdersOf(entries);
		const asked = new Map();
		for (const entry of entries) {
			if (!entry.on) continue;
			for (const place of occasions(entry, holders))
				asked.set(place, [...(asked.get(place) || []), entry]);
		}
		const rank = (entry) => PRECEDENCE.indexOf(entry.family);
		return [...asked].flatMap(([place, claims]) => {
			const winner = claims.reduce((best, entry) => (rank(entry) < rank(best) ? entry : best));
			const hidden = claims.filter(
				(entry) => entry.family !== winner.family && !sameEffect(entry, winner)
			);
			const [held, code] = place.split(' ');
			return hidden.length
				? [{ held, code, winner: winner.id, hidden: hidden.map((entry) => entry.id) }]
				: [];
		});
	}

	/** Whether two entries do the same: neither is missed when one hides the other. */
	const sameEffect = (a, b) => {
		const effect = (entry) => entry.action || entry.binding || null;
		return effect(a) !== null && effect(a) === effect(b);
	};

	/** The levels read, each cell a text or a dead key's accent. */
	function levelsOf(levels) {
		const read = {};
		for (const [level, cells] of Object.entries(levels || {})) {
			if (!LEVELS.includes(level)) refuse(`levels.${level}`, 'is unknown');
			for (const [code, cell] of Object.entries(cells))
				if (!KEY_CODE.test(code) || !(isText(cell) || (cell && isText(cell.dead))))
					refuse(`levels.${level}.${code}`, 'must be a text or a dead key');
			read[level] = cells;
		}
		return read;
	}

	/**
	 * Reads a driver's snapshot.
	 * @param {object} snapshot - See the module's header.
	 * @returns {{os: string, paused: boolean, entries: object[], conflicts: object[]}}
	 *   entries keep the driver's order; each has an id of its own.
	 * @throws {Error} On a snapshot it cannot read whole.
	 */
	function read(snapshot) {
		if (!snapshot || snapshot.schema !== SCHEMA) refuse('schema', `must be ${SCHEMA}`);
		if (!SYSTEMS.includes(snapshot.os)) refuse('os', `« ${snapshot.os} » is unknown`);
		if (!Array.isArray(snapshot.rows)) refuse('rows', 'must be a list');
		const labels = snapshot.labels || {};
		const levels = levelsOf(snapshot.levels);
		const typed = new Map();
		for (const [code, text] of Object.entries(levels.base || {}))
			if (typeof text === 'string' && !typed.has(text)) typed.set(text, code);
		const entries = snapshot.rows.map((row, index) => ({
			id: `entry-${index + 1}`,
			...entryOf(row, index, labels, typed)
		}));
		return {
			os: snapshot.os,
			paused: snapshot.paused === true,
			layout: snapshot.layout || '',
			levels,
			layers: snapshot.layers || {},
			entries,
			conflicts: conflictsOf(entries)
		};
	}

	/** Functions of one map: each given its context, the first thing it takes. */
	const bind = (context, functions) =>
		Object.fromEntries(
			Object.entries(functions).map(([name, run]) => [name, (...values) => run(context, ...values)])
		);

	return { bind, FAMILIES, LEVELS, SCHEMA, codeOf, read };
})();
