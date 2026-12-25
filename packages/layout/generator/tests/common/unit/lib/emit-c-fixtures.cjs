// packages/layout/generator/tests/common/unit/lib/emit-c-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: C Emitter Fixtures
 * DESCRIPTION:
 * An independent reader of the C initializers the emitter writes, the smallest
 * tables model and a richer one. The C text expected for both is in
 * emit-c-expected.cjs.
 *
 * The reader knows C initializers only: it holds no layout constant.
 * ==============================================================================
 */

'use strict';

const { baseModel } = require('./model-fixtures.cjs');

// =============================================
// ======= 1/ Reader of C initializers =========
// =============================================

// The members of KBDTABLES in kbd.h's order.
const KBDTABLES_FIELDS = [
	'pCharModifiers',
	'pVkToWcharTable',
	'pDeadKey',
	'pKeyNames',
	'pKeyNamesExt',
	'pKeyNamesDead',
	'pusVSCtoVK',
	'bMaxVSCtoVK',
	'pVSCtoVK_E0',
	'pVSCtoVK_E1',
	'fLocaleFlags',
	'nLgMax',
	'cbLgEntry',
	'pLigature',
	'dwType',
	'dwSubType'
];

/** Splits an initializer into its C tokens; refuses a character it does not know. */
function tokenize(text) {
	const tokens = [];
	const pattern = /\s*(0x[0-9a-f]+|\d+|[A-Za-z_]\w*|[{}(),&;])/y;
	while (pattern.lastIndex < text.length) {
		const at = pattern.lastIndex;
		const match = pattern.exec(text);
		if (!match) throw new Error(`not a C initializer: ${text.slice(at, at + 40)}`);
		tokens.push(match[1]);
		if (match[1] === ';') return tokens;
	}
	throw new Error('an initializer without its semicolon');
}

/**
 * Reads one initializer: a number, a braced list as an array, KP(x) as
 * {ref: x} (null for a null pointer) and sizeof(T) as {sizeof: T}.
 */
function parseInitializer(tokens) {
	let at = 0;
	const expect = (token) => {
		if (tokens[at] !== token) throw new Error(`expected ${token}, read ${tokens[at]}`);
		at += 1;
	};
	const value = () => {
		const token = tokens[at];
		at += 1;
		if (/^\d/.test(token)) return Number(token);
		if (token === '{') {
			const list = [];
			while (tokens[at] !== '}') {
				list.push(value());
				// C accepts a comma after the last value.
				if (tokens[at] !== '}') expect(',');
			}
			expect('}');
			return list;
		}
		if (token !== 'KP' && token !== 'sizeof') throw new Error(`unexpected ${token}`);
		expect('(');
		if (tokens[at] === '&') at += 1;
		const name = tokens[at];
		at += 1;
		expect(')');
		if (token === 'sizeof') return { sizeof: name };
		return { ref: name === '0' ? null : name };
	};
	const result = value();
	expect(';');
	return result;
}

/**
 * Every constant a C text defines.
 * @returns {Object<string, {type: string, value: *}>}
 */
function readTables(text) {
	const tables = {};
	for (const match of text.matchAll(/^static const (\w+) (\w+)(?:\[(\d*)\])? = /gm)) {
		const [head, type, name, length] = match;
		if (tables[name]) throw new Error(`${name} is defined twice`);
		const value = parseInitializer(tokenize(text.slice(match.index + head.length)));
		if (length && Number(length) !== value.length)
			throw new Error(`${name} declares ${length} entries and holds ${value.length}`);
		tables[name] = { type, value };
	}
	return tables;
}

/** The KBDTABLES members by name. */
function readKbdTables(text) {
	const { value } = readTables(text).KbdTables;
	if (value.length !== KBDTABLES_FIELDS.length) throw new Error('KBDTABLES member count');
	return Object.fromEntries(KBDTABLES_FIELDS.map((field, i) => [field, value[i]]));
}

// =====================================
// ======= 2/ The two models ===========
// =====================================

/** The smallest model the emitter takes: no key and no dead key of its own. */
function emptyModel(over = {}) {
	return baseModel({ keys: [], dead_keys: [], ...over });
}

/**
 * A model using every table: a Ctrl+Alt column placed before Ctrl, a Kana
 * column held with VK_OEM_8, a dead cell, two ligature lengths, a Caps Lock
 * row, a chained dead key, an unnamed one, key names and moved scan codes.
 */
function fullModel(over = {}) {
	return baseModel({
		dll_name: 'ergofull',
		layout_text: 'Ergopti full',
		flags: ['altgr'],
		keyboard_type: 'jis',
		columns: [0, 1, 6, 2, 8],
		modifier_vks: { kana: 0xdf },
		keys: [
			{
				vk: 0x41,
				attributes: 1,
				cells: [
					{ char: 0x61 },
					{ char: 0x41 },
					{ ligature: [0xd83d, 0xde00] },
					null,
					{ dead: 0x5e }
				]
			},
			{
				vk: 0x32,
				attributes: 2,
				cells: [{ char: 0xe9 }, { char: 0x32 }, null, null, null],
				caps_cells: [{ char: 0xc9 }, { char: 0x32 }, null, null, null]
			},
			{
				vk: 0x42,
				attributes: 0,
				cells: [{ char: 0x62 }, null, null, null, { ligature: [0x62, 0x69, 0x73] }]
			},
			{
				vk: 0x20,
				attributes: 0,
				cells: [{ char: 0x20 }, { char: 0xa0 }, { char: 0x5f }, { char: 0x20 }, { char: 0x202f }]
			}
		],
		dead_keys: [
			{
				dead: 0x5e,
				name: 'Hat',
				rules: [
					{ base: 0x61, result: 0xe2 },
					{ base: 0x5e, result: 0xa8, dead: true }
				]
			},
			{ dead: 0xa8, rules: [{ base: 0x20, result: 0xa8 }] },
			{ dead: 0x60, name: 'Bar', rules: [{ base: 0x65, result: 0xe8 }] }
		],
		key_names: [
			{ sc: 0x01, name: 'Échap' },
			{ sc: 0x3a, name: 'Maj' }
		],
		key_names_ext: [{ sc: 0x1c, name: 'Go' }],
		scancodes: [{ sc: 0x10, vk: 0x41 }],
		scancodes_e0: [
			{ sc: 0x38, vk: 0xdf },
			{ sc: 0x02, vk: 0x5d }
		],
		...over
	});
}

/** A banner names its tool by its path, whose folder is the repository's business. */
const bannerFile = (text) => text.replace(/\S+\/(kbd-dll\.cjs)/, '$1');

module.exports = { bannerFile, emptyModel, fullModel, readKbdTables, readTables };
