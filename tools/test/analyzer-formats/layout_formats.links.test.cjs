// tools/test/analyzer-formats/layout_formats.links.test.cjs

/**
 * ==============================================================================
 * MODULE: Share Link Behaviour
 * DESCRIPTION:
 * The « l=1.<data> » fragment toLink writes and fromLink reads back: versioned,
 * compact (deflated JSON, base64url), capped, and refused whole with a stable
 * code and the place that is wrong.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const zlib = require('node:zlib');
const { ANALYSIS, formats, plain } = require('./layout_formats.writers_fixtures.cjs');

const MAX_TEXT = 262144;
const MAX_JSON = 1048576;

// =============================
// ======= 1/ Fixtures =========
// =============================

const F = formats();
const good = { n: 'Mine', r: { KeyQ: ['a', 'A', null, null] } };

/** A link holding these bytes, as raw deflate then base64url. */
const linkOfBytes = (bytes) => `#l=1.${zlib.deflateRawSync(bytes).toString('base64url')}`;
/** A link holding this JSON value. */
const linkOf = (value) => linkOfBytes(Buffer.from(JSON.stringify(value)));

/** The JSON a written part carries. */
const unpack = (part) =>
	JSON.parse(zlib.inflateRawSync(Buffer.from(part.slice(4), 'base64url')).toString('utf8'));

/** Asserts the refusal of a promise: its code and its detail. */
const refused = (promise, code, detail, what) =>
	assert.rejects(
		promise,
		(error) => {
			assert.equal(error.code, code, `${what}: code ${error.code} ${error.message}`);
			if (detail instanceof RegExp) assert.match(error.detail, detail, what);
			else assert.equal(error.detail, detail, what);
			return true;
		},
		what
	);

/** Deterministic text that deflate cannot shrink much. */
function noise(length) {
	const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
	let seed = 7;
	let out = '';
	for (let i = 0; i < length; i++) {
		seed = (Math.imul(seed, 1103515245) + 12345) >>> 0;
		out += alphabet[seed >>> 26];
	}
	return out;
}

// =============================
// ======= 2/ Writing ==========
// =============================

async function writing() {
	const layouts = [
		{ id: 'ident', rows: { KeyQ: ['a'] }, dead: {}, command: {} },
		{
			id: 'x',
			name: 'N'.repeat(81),
			rows: { KeyW: ['b'] },
			dead: { acute: { a: 'á' } },
			command: { KeyW: 'z' },
			levels: [{ id: 'base' }],
			modifiers: { mod3: { label: 'Mod3' } }
		}
	];
	const part = await F.toLink(layouts);
	assert.match(part, /^l=1\.[A-Za-z0-9_-]+$/);
	assert.deepStrictEqual(unpack(part), [
		{ n: 'ident', r: { KeyQ: ['a'] } },
		{
			n: 'N'.repeat(80),
			r: { KeyW: ['b'] },
			d: { acute: { a: 'á' } },
			c: { KeyW: 'z' },
			v: [{ id: 'base' }],
			m: { mod3: { label: 'Mod3' } }
		}
	]);
	// A layout stating neither dead keys nor shortcuts writes neither.
	assert.deepStrictEqual(unpack(await F.toLink([{ id: 'a', rows: {} }])), [{ n: 'a', r: {} }]);

	// Base64url carries every byte: no « + », « / » or padding, whatever the length.
	for (let length = 1; length <= 24; length++) {
		const sent = { name: noise(length), rows: { KeyQ: [noise(length * 3), null, null, null] } };
		const written = await F.toLink([sent]);
		assert.match(written, /^l=1\.[A-Za-z0-9_-]+$/, `length ${length}`);
		assert.deepStrictEqual(unpack(written), [{ n: sent.name, r: sent.rows }], `length ${length}`);
		if (length * 3 > 64) continue;
		const [back] = await F.fromLink(written, ANALYSIS);
		assert.deepStrictEqual(plain(back.rows), sent.rows, `read back at length ${length}`);
	}

	await refused(F.toLink([]), 'link_too_large', '0 layouts', 'no layout');
	await refused(
		F.toLink(Array(17).fill({ id: 'a', rows: {} })),
		'link_too_large',
		'17 layouts',
		'17 layouts'
	);
	assert.match(await F.toLink(Array(16).fill({ id: 'a', rows: {} })), /^l=1\./);
	await refused(
		formats({ CompressionStream: undefined }).toLink([{ id: 'a', rows: {} }]),
		'link_unsupported',
		'CompressionStream',
		'no CompressionStream'
	);
}

async function writingCaps() {
	// The unpacked JSON is capped at exactly one MiB.
	const sized = (size) => {
		const frame = JSON.stringify([{ n: 'x', r: { KeyQ: [''] } }]).length;
		return [{ id: 'x', rows: { KeyQ: ['a'.repeat(size - frame)] } }];
	};
	assert.match(await F.toLink(sized(MAX_JSON)), /^l=1\./);
	await refused(
		F.toLink(sized(MAX_JSON + 1)),
		'link_too_large',
		String(MAX_JSON + 1),
		'JSON too large'
	);

	// The part itself is capped at exactly 262144 characters: find noise whose
	// deflated size gives that length, then one character more.
	const layoutOf = (length) => [{ id: 'x', rows: { KeyQ: [noise(length)] } }];
	const partLength = (length) => {
		const json = JSON.stringify([{ n: 'x', r: layoutOf(length)[0].rows }]);
		return 4 + zlib.deflateRawSync(Buffer.from(json)).toString('base64url').length;
	};
	let low = 200000;
	let high = 330000;
	while (high - low > 1) {
		const mid = (low + high) >> 1;
		if (partLength(mid) > MAX_TEXT) high = mid;
		else low = mid;
	}
	let exact = 0;
	for (let length = low; length > low - 40 && !exact; length--)
		if (partLength(length) === MAX_TEXT) exact = length;
	assert.ok(exact, 'no fixture of the exact cap');
	assert.equal((await F.toLink(layoutOf(exact))).length, MAX_TEXT);
	await refused(
		F.toLink(layoutOf(high)),
		'link_too_large',
		String(partLength(high)),
		'part too large'
	);
	// A deflated size past the cap stops the stream itself.
	await refused(F.toLink(layoutOf(420000)), 'link_too_large', /^\d+$/, 'deflated too large');
}

// =============================
// ======= 3/ Reading ==========
// =============================

async function fragments() {
	for (const empty of ['', '#', '#section', 'tab=a', undefined, null, 'l#=1.AAAA', '#xl=1.AAAA'])
		assert.deepStrictEqual(await F.fromLink(empty, ANALYSIS), [], `fragment ${empty}`);
	const part = linkOf([good]).slice(1);
	for (const hash of [part, `#${part}`, `#tab=a&${part}&x=1`])
		assert.equal((await F.fromLink(hash, ANALYSIS)).length, 1, hash);
	for (const [hash, code, detail] of [
		[`#${part}&${part}`, 'link_damaged', 'parts'],
		['#l=', 'link_damaged', 'form'],
		['#l=1.', 'link_damaged', 'form'],
		['#l=1.AAAA!', 'link_damaged', 'form'],
		['#l=zl=1.AAAA', 'link_damaged', 'form'],
		['#l=2.AAAA', 'link_version', '2'],
		['#l=12.AAAA', 'link_version', '12'],
		['#l=1.AAAAA', 'link_damaged', 'base64'],
		['#l=1.AAAA', 'link_damaged', 'deflate'],
		[linkOfBytes(Buffer.from('{')), 'link_damaged', 'json'],
		// Not UTF-8: a byte no decoder may replace in silence.
		[
			linkOfBytes(
				Buffer.concat([
					Buffer.from('[{"n":"'),
					Buffer.from([0xff]),
					Buffer.from('","r":{"KeyQ":["a",null,null,null]}}]')
				])
			),
			'link_damaged',
			'json'
		],
		[`#l=1.${'A'.repeat(MAX_TEXT - 4)}`, 'link_damaged', /^(deflate|base64)$/],
		[`#l=1.${'A'.repeat(MAX_TEXT - 3)}`, 'link_too_large', String(MAX_TEXT + 1)],
		[linkOf({ n: 'x' }), 'link_invalid', 'layouts'],
		[linkOf(null), 'link_invalid', 'layouts'],
		[linkOf([]), 'link_invalid', 'layouts'],
		[linkOf(Array(17).fill(good)), 'link_too_large', '17 layouts']
	])
		await refused(F.fromLink(hash, ANALYSIS), code, detail, hash.slice(0, 40));
	assert.equal((await F.fromLink(linkOf(Array(16).fill(good)), ANALYSIS)).length, 16);
	await refused(
		formats({ DecompressionStream: undefined }).fromLink(`#${part}`, ANALYSIS),
		'link_unsupported',
		'DecompressionStream',
		'no DecompressionStream'
	);
	// The unpacked JSON is read up to exactly one MiB.
	const padded = (size) =>
		linkOfBytes(Buffer.from(JSON.stringify([good]).padEnd(size, ' '), 'utf8'));
	assert.equal((await F.fromLink(padded(MAX_JSON), ANALYSIS)).length, 1);
	await refused(
		F.fromLink(padded(MAX_JSON + 1), ANALYSIS),
		'link_too_large',
		String(MAX_JSON + 1),
		'inflated too large'
	);
}

// ====================================
// ======= 4/ Layouts of a link =======
// ====================================

const LEVELS = [
	{ id: 'base' },
	{ id: 'shift', shift: true },
	{ id: 'mod3', hold: ['mod3'] },
	{ id: 'shift_mod3', shift: true, hold: ['mod3'] },
	{ id: 'mod4', hold: ['mod4'] }
];
const MODIFIERS = {
	mod3: { label: 'Mod3', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] },
	mod4: { label: 'Mod4', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] }
};

async function layoutsRead() {
	const state = 's'.repeat(64);
	const full = {
		n: `  ${'N'.repeat(76)}  `,
		r: { KeyQ: ['a', 'c'.repeat(64), { dead: state }, null] },
		d: { [state]: { ['t'.repeat(64)]: 'x', b: { dead: 'y' } } },
		c: { KeyQ: 'z' }
	};
	const leveled = { n: 'L', r: { KeyQ: ['a', 'A', 'b', 'c', 'd'] }, v: LEVELS, m: MODIFIERS };
	const [one, two] = await F.fromLink(linkOf([full, leveled]), ANALYSIS);
	assert.deepStrictEqual(
		[one.id, one.name, one.origin, two.id, two.name],
		['link_1', 'N'.repeat(76), 'user', 'link_2', 'L']
	);
	assert.deepStrictEqual(plain([one.rows, one.dead, one.command]), [full.r, full.d, full.c]);
	assert.equal(one.levels, undefined);
	assert.deepStrictEqual(plain([two.levels, two.modifiers]), [LEVELS, MODIFIERS]);
	const [bare] = await F.fromLink(linkOf([good]), ANALYSIS);
	assert.deepStrictEqual(plain([bare.dead, bare.command]), [{}, {}]);
	const [eighty] = await F.fromLink(linkOf([{ ...good, n: 'n'.repeat(80) }]), ANALYSIS);
	assert.equal(eighty.name.length, 80);
}

/** Each entry a link may not hold, with the place its refusal names. */
function refusedEntries() {
	const row = (cell) => ({ r: { KeyQ: [cell, null, null, null] } });
	return [
		[null, 'layout 1'],
		['x', 'layout 1'],
		[[], 'layout 1'],
		[{ ...good, x: 1 }, 'layout 1: x'],
		[{ ...good, v: LEVELS }, 'layout 1: levels'],
		[{ ...good, m: MODIFIERS }, 'layout 1: levels'],
		[{ ...good, v: { length: 5 }, m: MODIFIERS }, 'layout 1: levels'],
		[{ ...good, v: LEVELS, m: [] }, 'layout 1: levels'],
		[{ ...good, n: 7 }, 'layout 1: name'],
		[{ ...good, n: '   ' }, 'layout 1: name'],
		[{ ...good, n: 'n'.repeat(81) }, 'layout 1: name'],
		[{ n: 'x' }, 'layout 1: keys'],
		[{ n: 'x', r: [] }, 'layout 1: keys'],
		[{ n: 'x', r: {} }, 'layout 1: keys'],
		[{ n: 'x', r: { Nowhere: [null, null, null, null] } }, 'layout 1: Nowhere'],
		[{ n: 'x', r: { KeyQ: 'aaaa' } }, 'layout 1: KeyQ'],
		[{ n: 'x', r: { KeyQ: ['a', 'A', null] } }, 'layout 1: KeyQ'],
		[{ n: 'x', r: { KeyQ: ['a', 'A', null, null, null] } }, 'layout 1: KeyQ'],
		[{ ...good, ...row(7) }, 'layout 1: KeyQ'],
		[{ ...good, ...row('') }, 'layout 1: KeyQ'],
		[{ ...good, ...row('c'.repeat(65)) }, 'layout 1: KeyQ'],
		[{ ...good, ...row({}) }, 'layout 1: KeyQ'],
		[{ ...good, ...row(['x']) }, 'layout 1: KeyQ'],
		[{ ...good, ...row({ dead: 'x', y: 1 }) }, 'layout 1: KeyQ'],
		[{ ...good, ...row({ live: 'x' }) }, 'layout 1: KeyQ'],
		[{ ...good, ...row({ dead: 1 }) }, 'layout 1: KeyQ'],
		[{ ...good, ...row({ dead: '' }) }, 'layout 1: KeyQ'],
		[{ ...good, ...row({ dead: 'd'.repeat(65) }) }, 'layout 1: KeyQ'],
		[{ ...good, d: null }, 'layout 1: dead keys'],
		[{ ...good, d: [] }, 'layout 1: dead keys'],
		[{ ...good, d: { s: null } }, 'layout 1: s'],
		[{ ...good, d: { s: ['a'] } }, 'layout 1: s'],
		[{ ...good, d: { s: { ['t'.repeat(65)]: 'a' } } }, 'layout 1: s'],
		[{ ...good, d: { s: { a: null } } }, 'layout 1: s'],
		[{ ...good, d: { s: { a: 5 } } }, 'layout 1: s'],
		[{ ...good, c: null }, 'layout 1: shortcuts'],
		[{ ...good, c: ['a'] }, 'layout 1: shortcuts'],
		[{ ...good, c: { Nowhere: 'a' } }, 'layout 1: Nowhere'],
		[{ ...good, c: { KeyQ: 3 } }, 'layout 1: KeyQ'],
		[{ ...good, c: { KeyQ: null } }, 'layout 1: KeyQ'],
		[{ ...good, c: { KeyQ: { dead: 'x' } } }, 'layout 1: KeyQ'],
		[{ ...good, c: { KeyQ: '' } }, 'layout 1: KeyQ'],
		// The engine refuses the rest: four levels stated as levels of its own.
		[
			{ ...good, v: LEVELS.slice(0, 4), m: MODIFIERS },
			/^layout 1: layout_analysis: link_1 levels must list/
		]
	];
}

async function layoutsRefused() {
	for (const [entry, detail] of refusedEntries())
		await refused(
			F.fromLink(linkOf([entry]), ANALYSIS),
			'link_invalid',
			detail,
			JSON.stringify(entry)
		);
	await refused(
		F.fromLink(linkOf([good, null]), ANALYSIS),
		'link_invalid',
		'layout 2',
		'second layout'
	);
}

module.exports = async () => {
	await writing();
	await writingCaps();
	await fragments();
	await layoutsRead();
	await layoutsRefused();
};
