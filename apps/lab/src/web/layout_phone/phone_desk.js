// apps/lab/src/web/layout_phone/phone_desk.js

/**
 * ==============================================================================
 * MODULE: The Lab's Desk On A Phone
 * DESCRIPTION:
 * What the phone page does with a layout, without a screen: reads one in any
 * format of the Lab, says what a phone cannot keep of it, changes it with the
 * Studio's own model, and gives it in the shape the keyboards write with
 * (phone_layout.js).
 *
 * FEATURES & RATIONALE:
 * 1. Nothing of a format, a key or a dead key is decided here: LAYOUT_FORMATS
 *    reads, LayoutEditorModel edits, LayoutSourceIO checks, as in the Studio.
 * 2. A phone writes four levels. Whatever is read is first brought to them, and
 *    each level or special key left out is named by the Lab's own words.
 * 3. A state is never changed: each edit gives another one, which the Studio's
 *    history (edit_history.js) keeps for undo.
 * ==============================================================================
 */

/* global LAYOUT_COMPOSER_DATA, LAYOUT_FORMATS, LAYOUT_SCANCODES, LAYOUT_TEXT_LEVELS, LayoutComposer, LayoutEditorModel, LayoutSourceIO, PHONE_LAYOUT */
/* exported LAYOUT_PHONE */
var LAYOUT_PHONE = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	/** The four levels a phone writes: the Studio's layer ids, and the words of its « Fill a layer ». */
	const LEVELS = Object.freeze(['base', 'shift', 'altgr', 'shift_altgr']);
	/** What holds each one, for a level a layout does not have yet. */
	const HOLDS = {
		base: [],
		shift: ['shift'],
		altgr: ['alt_right'],
		shift_altgr: ['alt_right', 'shift']
	};
	const CONVENTION = 'iso';
	const FALLBACK_ID = 'layout';
	const SOURCE = /^\s*format\s*=\s*"ergopti-layout"/m;
	/** The part of a link of the Lab that holds its layouts. */
	const LINK = /[#&](l=\d+\.[A-Za-z0-9_-]+)/;
	const PLACE = /^[A-Z][A-Za-z0-9]+$/;
	/** The place where a keyboard parts for two hands, in keys from its left edge; the number row, half a key further. */
	const MIDDLE = 6.5;
	const NUMBER_ROW = 1;
	const NUMBER_ROW_SHIFT = 0.5;
	/** The row of the space bar, which a phone draws in its own place. */
	const LAST_ROW = 4;

	/** How many letters show what a dead key does. */
	const SAMPLES = 3;

	const TABLE = LAYOUT_COMPOSER_DATA;

	// ===========================
	// ======= 2/ Reading ========
	// ===========================

	const isPlain = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);

	/** What the readers need: the Studio's TOML codec, the scan codes of a KLC, the keyboard of a .keylayout. */
	const tools = () => ({
		parseToml: (text) => window.exports.parse(text),
		scancodes: LAYOUT_SCANCODES,
		composer: LayoutComposer,
		table: TABLE,
		convention: CONVENTION,
		// The signs another touch keyboard gives held down are those of a long press here.
		held: true
	});

	/** An error of the source model, as the readers write theirs. */
	function refuse(code, detail) {
		const error = new Error(`${code}: ${detail}`);
		error.code = code;
		error.detail = detail;
		throw error;
	}

	/** A layout with levels of its own, brought to four; the levels left out are added to `losses`. */
	function flat(layout, losses) {
		LAYOUT_FORMATS.levelLosses(layout, losses);
		const rows = {};
		for (const [code, cells] of Object.entries(layout.rows)) {
			const kept = LEVELS.map((_, level) => (cells[level] === undefined ? null : cells[level]));
			if (kept.some((cell) => cell !== null)) rows[code] = kept;
		}
		return {
			id: layout.id,
			name: layout.name,
			language: layout.language,
			rows,
			dead: layout.dead || {}
		};
	}

	/** A layout of the library's shape as a state to edit. */
	function stateOf(layout, held) {
		const name = String(layout.name || layout.id || '').trim();
		const model = LAYOUT_FORMATS.toSource({ ...layout, id: name || FALLBACK_ID, name });
		let { doc } = LayoutSourceIO.startFromDocument(
			model,
			LayoutSourceIO.identifierFrom(name, FALLBACK_ID),
			name || FALLBACK_ID
		);
		const present = LayoutEditorModel.layers(doc).map(({ id }) => id);
		for (const level of LEVELS)
			if (!present.includes(level)) doc = LayoutEditorModel.addLayer(doc, level, HOLDS[level], []);
		return Object.freeze({ doc, held: { ...held }, language: layout.language || '' });
	}

	/** One layout read, with what was left behind. */
	function found(format, layout, unmapped) {
		const losses = [...unmapped];
		const state = stateOf(flat(layout, losses), {});
		return { format, name: state.doc.layout.name, losses, state };
	}

	/** A source of the Lab: its text levels, or its own levels when it has some. */
	function fromLab(text) {
		const read = LayoutSourceIO.parse(text);
		if (!read.ok) refuse('format_invalid', `${read.error.code} ${read.error.path}`);
		let { doc } = read;
		const losses = [];
		if (LayoutSourceIO.isPreserved(doc)) ({ doc } = LayoutSourceIO.convertImport(doc));
		const codes = TABLE.keys.map(({ code }) => code);
		const own = LAYOUT_FORMATS.sourceHoldSets(doc) !== null;
		if (!own) losses.push(...LAYOUT_TEXT_LEVELS.textLevelLosses(doc));
		const layout = own
			? LAYOUT_FORMATS.fromSource(doc, {}, codes)
			: LAYOUT_TEXT_LEVELS.fromTextLevels(doc);
		return [found('ergopti', layout, losses)];
	}

	/** The layouts of a link of the Comparer. */
	async function fromLink(part) {
		const layouts = await LAYOUT_FORMATS.fromLink(part, {
			typingCodes: () => TABLE.keys.map(({ code }) => code),
			layoutFromRows: (layout) => layout
		});
		return layouts.map((layout) => found('link', layout, []));
	}

	/** Whether a parsed JSON is a layout as the phones keep it (what one exports, the other reads). */
	const isPhone = (json) =>
		isPlain(json) &&
		isPlain(json.rows) &&
		Object.entries(json.rows).every(([code, cells]) => PLACE.test(code) && Array.isArray(cells));

	function parsed(text) {
		if (!/^\s*\{/.test(text)) return null;
		try {
			return JSON.parse(text);
		} catch {
			// Not one of ours: the reader of its format says where it is wrong.
			return null;
		}
	}

	/** A state from a layout of the phones, with the signs of its long presses. */
	function open(layout, held = {}) {
		return stateOf(flat(PHONE_LAYOUT.to(layout), []), held);
	}

	/**
	 * Reads what the user gave.
	 * @param {{name?: string, bytes?: Uint8Array, text?: string}} given - A file, or a text pasted or shared.
	 * @returns {Promise<{format: string, name: string, losses: object[], state: object}[]>} The layouts it holds.
	 * @throws {Error} What LAYOUT_FORMATS.refusalMessage words.
	 */
	async function read({ name = '', bytes, text }) {
		const words = text === undefined ? LAYOUT_FORMATS.decode(bytes) : String(text);
		const link = LINK.exec(words);
		if (link && !words.trim().includes('\n')) return fromLink(link[1]);
		if (SOURCE.test(words)) return fromLab(words);
		const json = parsed(words);
		if (isPhone(json)) {
			const state = open(json);
			return [{ format: 'phone', name: state.doc.layout.name, losses: [], state }];
		}
		const result = bytes
			? LAYOUT_FORMATS.readBytes(name, bytes, tools())
			: LAYOUT_FORMATS.readText(words, tools());
		const one = found(result.format, result.layout, result.unmapped);
		return [{ ...one, state: { ...one.state, held: { ...result.held } } }];
	}

	// ============================
	// ======= 3/ The keys ========
	// ============================

	/** The keys of a computer in rows, each hand apart, then those a phone draws below: the space bar, the thumb keys. */
	function board(state) {
		const left = [];
		const right = [];
		const below = [];
		const drawn = new Set();
		for (const { code, geometry } of TABLE.keys) {
			const place = geometry[CONVENTION];
			if (!place || place.row > LAST_ROW) continue;
			drawn.add(code);
			const from = place.col + (place.row === NUMBER_ROW ? NUMBER_ROW_SHIFT : 0);
			const hand = from < MIDDLE ? left : right;
			(hand[place.row - 1] = hand[place.row - 1] || []).push({ code, ...place });
		}
		for (const rows of [left, right])
			for (const row of rows) row.sort((one, other) => one.col - other.col);
		const used = new Set(state.doc.layers.flatMap((layer) => Object.keys(layer.keys)));
		for (const code of ['Space', ...used])
			if (!drawn.has(code) && !below.includes(code)) below.push(code);
		return { left, right, below };
	}

	/** What a key writes on a level: `{text}`, `{dead: id}` or null. */
	function cell(state, code, level) {
		const at = LayoutEditorModel.mappingAt(state.doc, LEVELS[level], code, null);
		if (!at) return null;
		const { mapping } = at;
		if (LayoutEditorModel.kindOf(mapping) === 'dead_key') return { dead: mapping.dead_key };
		return mapping.text ? { text: mapping.text } : null;
	}

	/** The keys that write something. */
	const count = (state) => Object.keys(phone(state).rows).length;

	/** What a key is called: what it writes first, else its place on the keyboard. */
	function named(state, code) {
		const base = cell(state, code, 0);
		return base && base.text ? base.text.toUpperCase() : code;
	}

	const step = (key, values) => ({
		key: `edit_history.step.${key}`,
		...(values ? { values } : {})
	});
	const changed = (state, next, label) => ({ state: Object.freeze({ ...state, ...next }), label });

	/**
	 * Changes what a key writes on a level.
	 * @param {object} state - The layout.
	 * @param {string} code - The key.
	 * @param {number} level - Its level, from 0.
	 * @param {{text: string}|{dead: string}|null} value - What it writes from now on.
	 * @returns {{state: object, label: object}} The new state, and the name of the step.
	 */
	function setCell(state, code, level, value) {
		const text = value && value.text !== undefined ? value.text.normalize('NFC') : null;
		const mapping = value && value.dead ? { dead_key: value.dead } : text ? { text } : null;
		const doc = LayoutEditorModel.setMapping(state.doc, LEVELS[level], code, mapping, null);
		return changed(state, { doc }, step('change_key', { key: named(state, code) }));
	}

	/** Changes the signs a long press offers; null gives back the usual ones. */
	function setHeld(state, code, signs) {
		const held = { ...state.held };
		if (signs === null) delete held[code];
		else held[code] = signs.trim().split(/\s+/).join(' ');
		return changed(state, { held }, step('change_key', { key: named(state, code) }));
	}

	/** Swaps two keys whole: their four levels and their long presses. */
	function swap(state, from, to) {
		let { doc } = state;
		for (const level of LEVELS)
			doc = LayoutEditorModel.transferMapping(doc, level, from, to, null, false);
		const held = { ...state.held };
		for (const [code, other] of [
			[from, to],
			[to, from]
		])
			if (state.held[other] === undefined) delete held[code];
			else held[code] = state.held[other];
		return changed(
			state,
			{ doc, held },
			step('move_keys', { keys: `${named(state, from)} ↔ ${named(state, to)}` })
		);
	}

	function rename(state, name) {
		const id = LayoutSourceIO.identifierFrom(name, FALLBACK_ID);
		const doc = LayoutEditorModel.setLayout(state.doc, { id, name });
		return changed(state, { doc }, step('rename'));
	}

	const speak = (state, language) => changed(state, { language }, step('details'));

	// =============================
	// ======= 4/ Dead keys ========
	// =============================

	/** What a dead key is shown as: the sign it writes alone and a few it makes, which no language has to translate. */
	function shownAs(id, alone, made) {
		const some = made.filter((text) => text && text !== alone).slice(0, SAMPLES);
		return [alone.trim(), ...some].filter(Boolean).join(' ') || id;
	}

	/** The dead keys, with the sign each one writes alone. */
	const deadKeys = (state) =>
		(state.doc.dead_keys || []).map(({ id, name, terminator, rules }) => ({
			id,
			name:
				name ||
				shownAs(
					id,
					terminator,
					rules.map(({ text }) => text)
				),
			alone: terminator,
			rules
		}));

	/** What a dead key is called. */
	const deadName = (state, id) => deadKeys(state).find((dead) => dead.id === id).name;

	/** The accents a dead key can be made of: the name the Lab gives each one, and what it is shown as. */
	const accents = (state) =>
		Object.keys(LAYOUT_FORMATS.ACCENTS)
			.map((accent) => {
				const { [' ']: alone = '', ...made } = composed(state, accent, accent);
				return {
					accent,
					made: Object.values(made),
					name: shownAs(accent, alone, Object.values(made))
				};
			})
			.filter(({ made }) => made.length > 0);

	/** What an accent makes of every letter the layout writes. */
	function composed(state, id, accent) {
		const layout = { ...LAYOUT_TEXT_LEVELS.fromTextLevels(state.doc), dead: {} };
		return LAYOUT_FORMATS.composeAccent(layout, id, accent);
	}

	/** A free name for a dead key. */
	function freeId(state, wish) {
		const taken = deadKeys(state).map(({ id }) => id);
		const base = LayoutSourceIO.identifierFrom(wish, 'dead');
		let id = base;
		for (let n = 2; taken.includes(id); n++) id = `${base}_${n}`;
		return id;
	}

	/** Adds a dead key that makes every letter the layout writes with that accent. */
	function addDead(state, wish) {
		const id = freeId(state, wish);
		const { [' ']: alone = '', ...made } = composed(state, id, wish);
		let doc = LayoutEditorModel.setDeadKey(state.doc, id, '', alone);
		for (const [input, text] of Object.entries(made))
			doc = LayoutEditorModel.setDeadRule(doc, id, input, { text });
		return { ...changed(state, { doc }, step('dead_key', { name: id })), id };
	}

	/** Changes what a dead key makes of a sign; an empty text takes the rule away. */
	function setRule(state, id, input, text) {
		const doc = LayoutEditorModel.setDeadRule(state.doc, id, input, text === '' ? null : { text });
		return changed(state, { doc }, step('dead_key', { name: id }));
	}

	/** Changes what a dead key writes before a space. */
	function setAlone(state, id, text) {
		const { name } = state.doc.dead_keys.find((entry) => entry.id === id);
		const doc = LayoutEditorModel.setDeadKey(state.doc, id, name || '', text);
		return changed(state, { doc }, step('dead_key', { name: id }));
	}

	function removeRule(state, id, rule) {
		const doc = LayoutEditorModel.removeDeadRule(state.doc, id, rule);
		return changed(state, { doc }, step('dead_key', { name: id }));
	}

	/** Takes a dead key away with the keys and the rules that lead to it. */
	function removeDead(state, id) {
		let { doc } = state;
		for (const layer of doc.layers)
			for (const [code, mapping] of Object.entries(layer.keys))
				if (mapping.dead_key === id)
					doc = LayoutEditorModel.setMapping(doc, layer.id, code, null, null);
		for (const entry of doc.dead_keys)
			for (const rule of entry.rules)
				if (rule.next === id || rule.input_dead_key === id)
					doc = LayoutEditorModel.removeDeadRule(doc, entry.id, rule);
		doc = LayoutEditorModel.removeDeadKey(doc, id);
		return changed(state, { doc }, step('dead_key', { name: id }));
	}

	// ==========================
	// ======= 5/ Giving ========
	// ==========================

	/** The layout as the keyboards of the phones keep it. */
	const phone = (state) =>
		PHONE_LAYOUT.from({
			...LAYOUT_TEXT_LEVELS.fromTextLevels(state.doc),
			language: state.language
		});

	/** The layout as a file for the Lab, or for Kalamine. */
	function file(state, format) {
		if (format === 'toml') return { text: LayoutSourceIO.serialize(state.doc), losses: [] };
		const { text, unmapped } = LAYOUT_FORMATS.toKalamineToml(
			LAYOUT_TEXT_LEVELS.fromTextLevels(state.doc)
		);
		return { text, losses: unmapped };
	}

	return Object.freeze({
		...{ LEVELS, read, open, board, cell, named, count },
		...{ setCell, setHeld, swap, rename, speak },
		...{ deadKeys, deadName, accents, addDead, setRule, setAlone, removeRule, removeDead },
		...{ phone, file }
	});
})();
