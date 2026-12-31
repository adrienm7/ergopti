// tools/lib/layouts/layout_drafts.cjs

/**
 * ==============================================================================
 * MODULE: Layout Drafts
 * DESCRIPTION:
 * Reads the drafts that led to Ergopti (Optimot, then Optim7) back whole: each
 * is a .keylayout, and drafts.json beside them holds the little a .keylayout
 * has no place for.
 *
 * FEATURES & RATIONALE:
 * 1. A .keylayout knows macOS key codes only. An ErgoDox has keys without one
 *    (thumbs, outer and inner columns, the row under the letters), and a draft
 *    puts Tab, Shift or an arrow where it wants: those keys are in drafts.json.
 * 2. Keys are numbered as KLAnext numbers them, the tool the drafts were drawn
 *    in: its board tables come from the analyzer's reader (layout_formats.js).
 * 3. A fingerprint of each source is kept, so the test proves that every key
 *    and every layer is still there without the source file.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../repo-paths.cjs');

const DRAFTS_DIR = repoPaths.abs('layouts', 'docs', 'history', 'layout_drafts');
const DATA_FILE = path.join(DRAFTS_DIR, 'drafts.json');
/** The four layers, as KLAnext names them and as keyviz does. */
const FIELDS = Object.freeze(['primary', 'shift', 'altGr', 'shiftAltGr']);
const LAYERS = Object.freeze(['base', 'shift', 'option', 'shift_option']);
const NOTHING = -1;
const FIRST_CHARACTER = 32;
/** The codes KLAnext gives the keys that type nothing, by keyviz's name of their legend. */
const ACTIONS = Object.freeze({
	8: 'backspace',
	9: 'tab',
	13: 'enter',
	16: 'shift',
	17: 'control',
	18: 'alt',
	20: 'caps_lock',
	27: 'escape',
	'-16': 'shift_right',
	'-18': 'alt_graph',
	'-91': 'meta',
	'-93': 'menu'
});
const CODES = new Map(Object.entries(ACTIONS).map(([code, name]) => [name, Number(code)]));
/** What a cell is written as when it is empty, a space, or a sign nobody could read. */
const WORDS = Object.freeze({ none: NOTHING, space: FIRST_CHARACTER, unknown: null });
const NAMED = /^<([a-z_]+)>$/;

/** KLAnext's boards, from the analyzer's reader. */
const formats = vm.runInNewContext(
	`${fs.readFileSync(repoPaths.abs('analyzer', 'src', 'common', 'layout_formats.js'), 'utf8')};LAYOUT_FORMATS`
);

/**
 * Writes one cell of a source as drafts.json does.
 * @param {number|null} value A code point, one of ACTIONS, -1, or null when unreadable.
 * @returns {string} The character, or a name between angle brackets.
 */
function writeCell(value) {
	const word = Object.keys(WORDS).find((name) => WORDS[name] === value);
	if (word) return `<${word}>`;
	if (ACTIONS[value]) return `<${ACTIONS[value]}>`;
	if (!(value > FIRST_CHARACTER)) throw new Error(`layout drafts: no name for the code ${value}`);
	return String.fromCodePoint(value);
}

/**
 * Reads one cell of drafts.json.
 * @param {string} text What writeCell gave.
 * @returns {number|null} The source's value.
 */
function readCell(text) {
	const name = NAMED.exec(text)?.[1];
	if (name === undefined) return text.codePointAt(0);
	if (Object.hasOwn(WORDS, name)) return WORDS[name];
	if (!CODES.has(name)) throw new Error(`layout drafts: unknown cell ${text}`);
	return CODES.get(name);
}

/** The four cells of a key in one text, the empty ones at its end left out. */
const writeKey = (cells) =>
	cells
		.map(writeCell)
		.join(' ')
		.replace(/( <none>)+$/, '');

/** The four cells of a key, from writeKey's text. */
function readKey(text) {
	const cells = text.split(' ').map(readCell);
	return FIELDS.map((_, layer) => (layer < cells.length ? cells[layer] : NOTHING));
}

/** The keys of a KLAnext file, by number: its four cells and the finger that types it. */
function sourceKeys(source) {
	return source.keys.map((key, index) => {
		if (key.id !== index)
			throw new Error(`layout drafts: ${source.label}, key ${index} is ${key.id}`);
		if ((key.numpad ?? NOTHING) !== NOTHING)
			throw new Error(`layout drafts: ${source.label}, key ${index} has a keypad layer`);
		return { cells: FIELDS.map((field) => key[field]), finger: key.finger };
	});
}

/**
 * Everything a source file says, in one form to compare and to fingerprint.
 * @param {object} source A KLAnext file.
 * @returns {object} The same facts, always in the same order.
 */
function facts(source) {
	const keys = sourceKeys(source);
	return {
		label: source.label,
		board: source.keyboardType,
		author: source.author,
		url: source.authorUrl,
		more: [source.moreInfoUrl, source.moreInfoText],
		rests: Object.entries(source.fingerStart).sort(([a], [b]) => (a < b ? -1 : 1)),
		fingers: keys.map(({ finger }) => finger),
		cells: keys.map(({ cells }) => cells)
	};
}

/** The fingerprint of a source's facts. */
const fingerprint = (value) =>
	crypto.createHash('sha256').update(JSON.stringify(value)).digest('hex');

/** The keys of a board a .keylayout can hold: KLAnext's number and the key's code. */
function heldKeys(board, codes) {
	return Object.entries(formats.KLA_KEYS[board])
		.map(([number, code]) => [Number(number), code])
		.filter(([, code]) => codes.has(code));
}

/**
 * Reads the characters of a .keylayout as a source numbers them.
 * @param {object} model The file, as keyviz's parseKeylayout reads it.
 * @param {string} board KLAnext's name of the board.
 * @param {number} size How many keys the board has.
 * @param {Set<string>} codes The codes of the character keys.
 * @returns {number[][]} Four cells per key.
 */
function keylayoutCells(model, board, size, codes) {
	const cells = Array.from({ length: size }, () => FIELDS.map(() => NOTHING));
	const taken = new Set();
	for (const [number, code] of heldKeys(board, codes)) {
		if (taken.has(code) || !model.keys[code]) continue;
		taken.add(code);
		cells[number] = LAYERS.map((layer) => {
			const cell = model.keys[code][layer];
			return cell?.kind === 'text' ? cell.text.codePointAt(0) : NOTHING;
		});
	}
	return cells;
}

/** The numbering of the two ISO keys in the files the converter writes. */
const CONVENTION = 'iso';

/**
 * Loads keyviz's reader and the codes of the character keys.
 * @returns {Promise<{read: Function, codes: Set<string>}>} The tools readDraft takes.
 */
async function loadReader() {
	const { LAYOUT_CODES, parseKeylayout } = await import('@ergopti/keyviz');
	return {
		read: (text) => parseKeylayout(text, { convention: CONVENTION }),
		codes: new Set(LAYOUT_CODES)
	};
}

/** drafts.json, parsed. */
const loadData = () => JSON.parse(fs.readFileSync(DATA_FILE, 'utf8'));

/** The .keylayout of a draft. */
const fileOf = (id) => path.join(DRAFTS_DIR, `${id}.keylayout`);

/**
 * Rebuilds what a draft's source said, from its .keylayout and drafts.json.
 * @param {object} draft An entry of drafts.json.
 * @param {object} data drafts.json.
 * @param {{read: Function, codes: Set<string>}} reader From loadReader.
 * @param {string} [text] The .keylayout's text, read from its file when omitted.
 * @returns {object} The facts, as facts() gives them for the source.
 */
function readDraft(draft, data, reader, text = fs.readFileSync(fileOf(draft.id), 'utf8')) {
	const { kla, rests } = data.boards[draft.board];
	const fingers = data.typed_by[draft.typed_by];
	const cells = keylayoutCells(reader.read(text), kla, fingers.length, reader.codes);
	for (const [number, written] of Object.entries(draft.keys)) cells[number] = readKey(written);
	return {
		label: draft.label,
		board: kla,
		author: draft.author,
		url: draft.url ?? '',
		more: ['', ''],
		rests: Object.entries(rests).sort(([a], [b]) => (a < b ? -1 : 1)),
		fingers,
		cells
	};
}

module.exports = {
	ACTIONS,
	CONVENTION,
	DATA_FILE,
	DRAFTS_DIR,
	facts,
	fileOf,
	fingerprint,
	formats,
	heldKeys,
	keylayoutCells,
	loadData,
	loadReader,
	NOTHING,
	readDraft,
	writeKey
};
