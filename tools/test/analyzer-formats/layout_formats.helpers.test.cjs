// tools/test/analyzer-formats/layout_formats.helpers.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats Refusals And Limits
 * DESCRIPTION:
 * Where a refusal says a file is wrong, what names become identifiers, and the
 * sizes the .kbe header and the share links are held to.
 *
 * FEATURES & RATIONALE:
 * 1. A JSON or TOML error is placed by engines that word it differently, so the
 *    engine's parser is stood in for with each wording.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const zlib = require('node:zlib');
const { load } = require('./load.cjs');

/** A JSON codec failing with what « failure » returns for a text, or parsing it. */
const jsonWith = (failure) => ({
	stringify: JSON.stringify,
	parse: (text) => {
		const message = failure(text);
		if (message === null) return JSON.parse(text);
		throw new SyntaxError(message);
	}
});

const refused = (run) => {
	let error = null;
	try {
		run();
	} catch (caught) {
		error = caught;
	}
	assert.ok(error, 'refused');
	return { code: error.code, detail: error.detail, values: error.values, message: error.message };
};

const F = load('layout_formats.js', 'LAYOUT_FORMATS');
const analysis = { typingCodes: () => ['KeyA'], layoutFromRows: (layout) => layout };
const layout = (name, cell) => ({ name, rows: { KeyA: [cell, null, null, null] } });
/** A link around any JSON text, as a hostile sender writes it. */
const link = (text) => `l=1.${zlib.deflateRawSync(Buffer.from(text)).toString('base64url')}`;
const forged = (name, cell) =>
	link(JSON.stringify([{ n: name, r: { KeyA: [cell, null, null, null] } }]));

// ====================================
// ======= 1/ The refusal =============
// ====================================

/** The refusal. */
function theRefusal() {
	const bare = refused(() => F.fromKla(null));
	assert.equal(bare.message, 'format_invalid: keys');
	assert.equal(bare.values, undefined);
}

// ====================================
// ======= 2/ A JSON error ============
// ====================================

/** Json errors. */
function jsonErrors() {
	const fail = (message, text) => {
		const engine = load('layout_formats.js', 'LAYOUT_FORMATS', { JSON: jsonWith(message) });
		return refused(() => engine.fromKawalyzerRules(text));
	};
	const at = (line, column, message) => ({
		code: 'format_syntax',
		detail: `json ${message}`,
		values: { format: 'JSON', line, column },
		message: `format_syntax: json ${message}`
	});
	const named = 'bad at line 12 column 34';
	assert.deepStrictEqual(
		fail(() => named, 'x'),
		at(12, 34, named)
	);
	const offset = 'bad at position 13';
	assert.deepStrictEqual(
		fail(() => offset, 'one\ntwo\nthree\nfour'),
		at(3, 6, offset)
	);
	// An offset past the text is its end.
	assert.deepStrictEqual(
		fail(() => 'position 99', 'ab\nc'),
		at(2, 2, 'position 99')
	);
	// No place named: the shortest prefix that fails otherwise than by ending.
	const ends = [
		'Unexpected end of JSON input',
		'unexpected end of data at column 1',
		'Unterminated string',
		'UNEXPECTED END OF JSON'
	];
	for (const ending of ends)
		for (const [text, line, column] of [
			['!abcdefg', 1, 1],
			['a!cdefg', 1, 2],
			['ab\ncd!fg', 2, 3],
			['abcdefg!', 1, 8],
			['abcdefgh\n!', 2, 1],
			['abc!', 1, 4]
		]) {
			const engine = (part) => (part.includes('!') ? 'Unexpected token' : ending);
			assert.deepStrictEqual(
				fail(engine, text),
				at(line, column, 'Unexpected token'),
				`${ending} ${JSON.stringify(text)}`
			);
		}
	// A prefix the engine accepts is not broken.
	const engine = (part) => (part.length > 4 ? 'Unexpected token' : null);
	assert.deepStrictEqual(fail(engine, '1111111111'), at(1, 5, 'Unexpected token'));
	// The real engine, on a file.
	assert.deepStrictEqual(refused(() => F.read('a.json', '{"a":\n tru}', {})).values, {
		format: 'JSON',
		line: 2,
		column: 5
	});
}

// ====================================
// ======= 3/ A TOML error ============
// ====================================

/** Toml errors. */
function tomlErrors() {
	const toml = (thrown) =>
		refused(() =>
			F.read('a.toml', 'ab\ncdef', {
				parseToml: () => {
					throw thrown;
				}
			})
		);
	const tomlAt = (line, column, first) => ({
		code: 'format_syntax',
		detail: `toml ${first}`,
		values: { format: 'TOML', line, column },
		message: `format_syntax: toml ${first}`
	});
	const codec = Object.assign(new Error('bad key\n  | more'), { line: 4, column: 9 });
	assert.deepStrictEqual(toml(codec), tomlAt(4, 9, 'bad key'));
	// Without a whole line and column, the end of the text.
	for (const extra of [
		{},
		{ line: 4 },
		{ column: 9 },
		{ line: '4', column: 9 },
		{ line: 4, column: 1.5 }
	])
		assert.deepStrictEqual(
			toml(Object.assign(new Error('bad'), extra)),
			tomlAt(2, 5, 'bad'),
			JSON.stringify(extra)
		);
	assert.deepStrictEqual(toml('just text'), tomlAt(2, 5, 'just text'));
	assert.deepStrictEqual(toml(null), tomlAt(2, 5, 'null'));
}

// ====================================
// ======= 4/ Twice and names =========
// ====================================

/** Twice and names. */
function twiceAndNames() {
	assert.deepStrictEqual(
		refused(() => F.fromRows('a b c\nd e a')),
		{
			code: 'format_duplicate',
			detail: 'a 1:1 2:3',
			values: { char: 'a', row1: 1, column1: 1, row2: 2, column2: 3 },
			message: 'format_duplicate: a 1:1 2:3'
		}
	);
	for (const [name, id] of [
		['Éàç Test!!', 'eac_test'],
		['__A  b__', 'a_b'],
		['x_-_y', 'x_y'],
		['123', 'layout_123'],
		['1a', 'layout_1a'],
		['!!', 'layout_'],
		['ñ-ü', 'n_u']
	])
		assert.equal(F.fromRows('a', name).layout.id, id, name);
}

// ====================================
// ======= 5/ The .kbe header =========
// ====================================

/** Kbe header. */
function kbeHeader() {
	const kbe = (rest, length) => {
		const bytes = new Uint8Array(length);
		const view = new DataView(bytes.buffer);
		view.setUint16(0, 19, true);
		bytes.set(Buffer.from('KbdEdit export file'), 2);
		if (length >= 25) view.setUint32(21, 7, true);
		if (length >= 31) view.setUint16(29, rest, true);
		return bytes;
	};
	assert.equal(refused(() => F.fromKbe(kbe(2, 33))).detail, 'kbe version 7');
	assert.equal(refused(() => F.fromKbe(kbe(0, 31))).detail, 'kbe version 7');
	assert.equal(refused(() => F.fromKbe(kbe(0, 30))).detail, 'kbe header');
	assert.equal(refused(() => F.fromKbe(kbe(1, 31))).detail, 'kbe length');
	assert.equal(refused(() => F.fromKbe(new Uint8Array(40))).detail, 'kbe signature');
}

// ====================================
// ======= 6/ Share link limits =======
// ====================================

/** Share link counts. */
async function shareLinkCounts() {
	const sixteen = Array.from({ length: 16 }, (_, i) => layout(`n${i}`, 'a'));
	const part = await F.toLink(sixteen);
	assert.ok(part.startsWith('l=1.'));
	assert.equal((await F.fromLink(`#${part}`, analysis)).length, 16);
	for (const layouts of [[], [...sixteen, layout('z', 'a')]])
		await assert.rejects(() => F.toLink(layouts), {
			code: 'link_too_large',
			detail: `${layouts.length} layouts`
		});
	// A name is cut at 80 characters on writing, refused beyond on reading.
	const long = (await F.fromLink(await F.toLink([layout('n'.repeat(81), 'a')]), analysis))[0];
	assert.equal(long.name, 'n'.repeat(80));
	await assert.rejects(() => F.fromLink(forged('n'.repeat(81), 'a'), analysis), {
		detail: 'layout 1: name'
	});
	assert.equal((await F.fromLink(forged('n', 'c'.repeat(64)), analysis)).length, 1);
	await assert.rejects(() => F.fromLink(forged('n', 'c'.repeat(65)), analysis), {
		detail: 'layout 1: KeyA'
	});
	const seventeen = Array.from({ length: 17 }, () => ({ n: 'n', r: {} }));
	await assert.rejects(() => F.fromLink(link(JSON.stringify(seventeen)), analysis), {
		code: 'link_too_large',
		detail: '17 layouts'
	});
}

/** Share link sizes. */
async function shareLinkSizes() {
	// The unpacked JSON: 1 MiB at most, both ways.
	const base = JSON.stringify([{ n: 'a', r: { KeyA: '' } }]).length;
	const sized = (length) => [{ name: 'a', rows: { KeyA: 'x'.repeat(length - base) } }];
	assert.ok((await F.toLink(sized(1048576))).startsWith('l=1.'));
	await assert.rejects(() => F.toLink(sized(1048577)), {
		code: 'link_too_large',
		detail: '1048577'
	});
	const padded = (length) => `[${' '.repeat(length - 2)}]`;
	await assert.rejects(() => F.fromLink(link(padded(1048576)), analysis), {
		code: 'link_invalid'
	});
	await assert.rejects(() => F.fromLink(link(padded(1048577)), analysis), {
		code: 'link_too_large'
	});
	// The link's own text: 256 KiB at most.
	await assert.rejects(() => F.fromLink(`l=1.${'A'.repeat(262140)}`, analysis), {
		code: 'link_damaged'
	});
	await assert.rejects(() => F.fromLink(`l=1.${'A'.repeat(262141)}`, analysis), {
		code: 'link_too_large',
		detail: '262145'
	});
	// The form of the part: « l=<version>.<data> », whole.
	for (const bad of ['l=xl=1.abc', 'l=1.abc!', 'l=1', 'l=.abc', 'l=1.'])
		await assert.rejects(() => F.fromLink(bad, analysis), {
			code: 'link_damaged',
			detail: 'form'
		});
	await assert.rejects(() => F.fromLink('l=12.abc', analysis), {
		code: 'link_version',
		detail: '12'
	});
	assert.deepStrictEqual(await F.fromLink('#other=1', analysis), []);
}

module.exports = async () => {
	theRefusal();
	jsonErrors();
	tomlErrors();
	twiceAndNames();
	kbeHeader();
	await shareLinkCounts();
	await shareLinkSizes();
};
