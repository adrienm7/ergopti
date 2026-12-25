// tools/test/tools-codegen/a-g/analysis-data-layouts.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Codegen, Layout Library
 * DESCRIPTION:
 * How codegen-layout-analysis-data-js.cjs turns registry layouts, alphabetic
 * blocks and whole layouts into library entries: which cell every character
 * ends on, how dead keys compose, who is credited, and what is refused.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	codegen,
	plain,
	QWERTY,
	block,
	whole,
	fromRows,
	libraryMeta,
	library,
	build
} = require('../helpers/analysis-data-layouts-fixture.cjs');

test('a block gets the number row, the US Shift pairs and every displaced character', () => {
	const entry = codegen().fromAlphaBlock(
		block({ KeyQ: "'", KeyW: '-', Slash: 'q', KeyE: '«' }),
		QWERTY
	);
	assert.deepEqual(
		{ ...entry, rows: undefined },
		{
			id: 'b',
			name: 'Block',
			language: 'en',
			origin: 'library',
			fingering: 'angle',
			source: 'src',
			rows: undefined,
			command: {},
			dead: {}
		}
	);
	// The freed and outer cells take the characters QWERTY lost.
	assert.equal(
		Object.entries(entry.rows)
			.map(([code, cells]) => `${code} ${JSON.stringify(cells)}`)
			.join('\n'),
		`Backquote ["\`","~",null,null]
Digit1 ["1","!",null,null]
Digit2 ["2","@",null,null]
Digit3 ["3","#",null,null]
Digit4 ["4","$",null,null]
Digit5 ["5","%",null,null]
Digit6 ["6","^",null,null]
Digit7 ["7","&",null,null]
Digit8 ["8","*",null,null]
Digit9 ["9","(",null,null]
Digit0 ["0",")",null,null]
Minus ["e","_",null,null]
Equal ["=","+",null,null]
Space [" "," ",null,null]
KeyQ ["'","\\"",null,null]
KeyW ["-","_",null,null]
Slash ["q","Q",null,null]
KeyE ["«","E",null,null]
Quote ["w","W",null,null]
BracketLeft ["[","{",null,null]`
	);
	// « / » and « ? » find no free cell and stay out, last in QWERTY's order.
	for (const left of ['/', '?'])
		assert.equal(Object.values(entry.rows).flat().includes(left), false);
});

test('a block with a thumb space states its own space key, with no shared space bar', () => {
	const entry = codegen().fromAlphaBlock(block({ KeyQ: ' ' }), QWERTY);
	assert.equal(Object.hasOwn(entry.rows, 'Space'), false);
	assert.deepEqual(entry.rows.KeyQ, [' ', ' ', null, null]);
});

test('what an outer key keeps is not typed twice, and a spare cell stays empty', () => {
	const entry = codegen().fromAlphaBlock(block({ KeyQ: '«' }), {
		...QWERTY,
		// No letter key of QWERTY is displaced, so nothing is left to place.
		KeyQ: ['«', '«'],
		KeyW: ['«', '«'],
		KeyE: ['«', '«'],
		Slash: ['«', '«']
	});
	assert.deepEqual(entry.rows.KeyQ, ['«', null, null, null]);
	assert.deepEqual(entry.rows.BracketLeft, ['[', '{', null, null]);
});

test('an outer key the block uses is not taken back', () => {
	const entry = codegen().fromAlphaBlock(block({ Quote: 'w', KeyW: ',' }), QWERTY);
	assert.deepEqual(entry.rows.Quote, ['w', 'W', null, null]);
	assert.deepEqual(entry.rows.KeyW, [',', '<', null, null]);
});

test('a whole layout is taken as written, with nothing completed', () => {
	const layout = plain(fromRows(whole({ KeyA: ['a', null, 'ü', null] })));
	assert.deepEqual(layout, {
		id: 'w',
		name: 'Whole',
		language: 'de',
		origin: 'library',
		fingering: 'f',
		source: 's',
		rows: { KeyA: ['a', null, 'ü', null] },
		command: {},
		dead: {}
	});
});

test('a layout may declare more levels, which its rows then fill', () => {
	const levels = ['base', 'shift', 'a', 'b', 'c', 'd'];
	const modifiers = { a: 'x' };
	const layout = fromRows(whole({ KeyA: ['a', 'A', 'b', 'c', 'd', null] }, { levels, modifiers }));
	assert.deepEqual(layout.levels, levels);
	assert.deepEqual(layout.modifiers, modifiers);
	assert.equal(layout.rows.KeyA.length, 6);
});

test('a key the engine does not measure, or a malformed row, is refused', () => {
	assert.throws(() => fromRows(whole({ KeyZ: ['z', null, null, null] })), /w: KeyZ is not a/);
	for (const row of [
		'abcd',
		['a', 'b', 'c'],
		['a', 'b', 'c', 'd', 'e'],
		['', null, null, null],
		[1, null, null, null],
		[{ dead: '' }, null, null, null],
		[{ dead: 3 }, null, null, null],
		[{}, null, null, null],
		[undefined, null, null, null]
	])
		assert.throws(
			() => fromRows(whole({ KeyA: row })),
			/w: KeyA is not 4 characters, dead keys or null/,
			JSON.stringify(row)
		);
});

test('a character named as a dead key becomes one on every cell, composing by accent', () => {
	const layout = plain(
		fromRows(
			whole(
				{ KeyA: ['^', 'e', null, null], KeyB: ['a', '^', 'q', null] },
				{ dead_keys: { '^': 'circumflex' } }
			)
		)
	);
	assert.deepEqual(layout.rows, {
		KeyA: [{ dead: 'circumflex' }, 'e', null, null],
		KeyB: ['a', { dead: 'circumflex' }, 'q', null]
	});
	// « q » has no composed circumflex form; the space types the accent alone.
	assert.deepEqual(layout.dead, { circumflex: { e: 'ê', a: 'â', ' ': '^' } });
});

test('a dead key naming no accent or no cell is refused', () => {
	assert.throws(
		() => fromRows(whole({ KeyA: ['^', null, null, null] }, { dead_keys: { '^': 'hat' } })),
		/dead key \^ names no standard accent \(hat\)/
	);
	assert.throws(
		() => fromRows(whole({ KeyA: ['a', null, null, null] }, { dead_keys: { '^': 'acute' } })),
		/dead key \^ is on no key/
	);
});

test('stated rules win over composition, and a chain may run through unlisted states', () => {
	const layout = plain(
		fromRows(
			whole(
				{ KeyA: [{ dead: 'acute' }, 'e', null, null], KeyB: [{ dead: 'greek' }, 'a', null, null] },
				{
					dead_rules: {
						// Listed before the states that reach it, so reachability has to
						// be followed until nothing changes.
						last: { a: 'z' },
						middle: { b: { dead: 'last' } },
						greek: { a: 'α', 'dead:acute': 'ΐ', c: { dead: 'middle' } },
						acute: { a: 'A' }
					}
				}
			)
		)
	);
	assert.deepEqual(layout.rows.KeyA, [{ dead: 'acute' }, 'e', null, null]);
	assert.deepEqual(layout.dead.greek, { a: 'α', 'dead:acute': 'ΐ', c: { dead: 'middle' } });
	assert.deepEqual(layout.dead.middle, { b: { dead: 'last' } });
	assert.deepEqual(layout.dead.last, { a: 'z' });
	assert.equal(layout.dead.acute.a, 'A');
	assert.equal(layout.dead.acute.e, 'é');
	assert.equal(layout.dead.acute[' '], '´');
});

test('each broken dead rule is named', () => {
	const rows = { KeyA: [{ dead: 'greek' }, 'a', null, null] };
	const cases = [
		[{ greek: { a: 'α' }, other: { a: 'b' } }, /dead_rules other is on no key and no rule/],
		[{ greek: { ab: 'α' } }, /dead_rules greek has the invalid key ab/],
		[{ greek: { 'dead:acute': 'α' } }, /greek has the invalid key dead:acute/],
		[{ greek: { a: { dead: 'x' } } }, /greek\.a enters x, which has no rules/],
		[{ greek: { a: '' } }, /greek\.a types no text/],
		[{ greek: { a: 4 } }, /greek\.a types no text/],
		[{ greek: { a: { dead: '' } } }, /greek\.a types no text/]
	];
	for (const [dead_rules, message] of cases)
		assert.throws(() => fromRows(whole(rows, { dead_rules })), message);
});

test('a dead cell needs rules or a standard accent, and one spelling only', () => {
	assert.throws(
		() => fromRows(whole({ KeyA: [{ dead: 'greek' }, null, null, null] })),
		/dead key greek is no standard accent and has no rules/
	);
	assert.throws(
		() =>
			fromRows(
				whole({ KeyA: [{ dead: 'acute' }, '´', null, null] }, { dead_keys: { '´': 'acute' } })
			),
		/dead key acute is both a cell and a dead_keys character/
	);
});

test('left-out files name a known source, a path, a reason and a real layout', () => {
	const api = codegen();
	assert.doesNotThrow(() => api.checkNotImported(libraryMeta(), new Set(['b'])));
	assert.doesNotThrow(() =>
		api.checkNotImported({ ...libraryMeta(), not_imported: undefined }, new Set())
	);
	for (const [change, message] of [
		[(l) => (l.sources.col.name = '  '), /source col needs a display name/],
		[(l) => delete l.sources.col.name, /source col needs a display name/],
		[(l) => (l.not_imported[0].source = 'x'), /needs a known source, a path and a reason/],
		[(l) => (l.not_imported[0].source_path = ''), /needs a known source/],
		[(l) => delete l.not_imported[0].reason, /needs a known source/],
		[(l) => (l.not_imported[0].same_as = 'z'), /p names z, not in the library/]
	]) {
		const library = libraryMeta();
		change(library);
		assert.throws(() => api.checkNotImported(library, new Set(['b'])), message);
	}
});

test('every collection states a licence its table names', () => {
	const api = codegen();
	const known = api.licenceCheck(libraryMeta());
	assert.equal(known('mit', 'x'), 'mit');
	assert.equal(known(null, 'x'), null);
	assert.throws(() => known('gpl', 'here'), /here: layout_library\.json has no licence gpl/);
	for (const change of [
		(l) => delete l.sources.col.licence_id,
		(l) => (l.sources.col.reencoded = 'no')
	]) {
		const library = libraryMeta();
		change(library);
		assert.throws(() => api.licenceCheck(library), /source col needs a licence_id and reencoded/);
	}
	const unknown = libraryMeta();
	unknown.sources.col.licence_id = 'gpl';
	assert.throws(() => api.licenceCheck(unknown), /source col: .* no licence gpl/);
});

test('a credit writes its authors, year, address, licence and basis', () => {
	const api = codegen();
	const known = api.licenceCheck(libraryMeta());
	const full = { id: 'l' };
	api.creditFrom(
		{ authors: ['A'], year: 2001, url: 'u', licence: 'mit', basis: 'readme' },
		full,
		known
	);
	assert.deepEqual(full, {
		id: 'l',
		authors: ['A'],
		year: 2001,
		url: 'u',
		licence: 'mit',
		credit_basis: 'readme'
	});
	const bare = { id: 'l' };
	api.creditFrom({ authors: [], basis: 'b' }, bare, known);
	assert.deepEqual(bare, { id: 'l', authors: [], credit_basis: 'b' });
	const none = { id: 'l' };
	api.creditFrom(undefined, none, known);
	assert.deepEqual(none, { id: 'l', authors: [] });
});

test('the library lists shipped registry layouts, then references, then the catalogue', () => {
	const layouts = build(library(), { blk: { authors: ['C'], basis: 'site' } });
	assert.deepEqual(
		layouts.map((layout) => [layout.id, layout.origin, layout.fingering]),
		[
			['reg', 'registry', 'standard'],
			['flat', 'registry', 'standard'],
			['qwerty', 'reference', 'standard'],
			['azerty', 'reference', 'standard'],
			['blk', 'library', 'standard'],
			['rows', 'library', 'f']
		]
	);
	const [reg, flat, qwerty, azerty, blk, rows] = layouts;
	assert.equal(reg.name, 'Registry');
	assert.equal(reg.language, 'fr');
	assert.equal(reg.family, 'fam');
	assert.equal(reg.geometry, 'iso');
	assert.equal(Object.hasOwn(flat, 'geometry'), false);
	assert.equal(qwerty.name, 'QWERTY');
	assert.equal(qwerty.language, 'en');
	assert.equal(azerty.language, 'fr');
	// The engine's converter keeps dead keys, and a shortcut only when it differs.
	assert.deepEqual(reg.rows.KeyA.slice(0, 2), ['a', 'A']);
	assert.deepEqual(reg.rows.KeyB[0], { dead: 'circ' });
	assert.deepEqual(reg.command, { KeyB: 'z' });
	assert.deepEqual(reg.dead.circ, { a: 'â', ' ': '^' });
	// Attribution: the registry from meta.toml, the rest from the credits file.
	assert.deepEqual(
		[reg.source, reg.authors, reg.url, reg.licence, reg.credit_basis],
		['registry', ['Ann'], 'https://x', 'mit', 'source']
	);
	assert.deepEqual([flat.authors, flat.url, flat.licence], [['Bo'], undefined, undefined]);
	assert.deepEqual([qwerty.source, qwerty.authors], ['reference', []]);
	assert.deepEqual([blk.source, blk.authors, blk.credit_basis], ['col', ['C'], 'site']);
	assert.deepEqual(rows.rows.IntlRo, ['r', null, null, null]);
});

test('a library entry has keys or rows, never both or neither', () => {
	for (const change of [{ rows: {} }, { keys: undefined }]) {
		const data = library();
		Object.assign(data.layouts[0], change);
		assert.throws(() => build(data), /blk: a library entry has either keys or rows/);
	}
});

test('a duplicate id, a stray credit or an unknown licence is refused', () => {
	const data = library();
	data.layouts[1].id = 'blk';
	assert.throws(() => build(data), /duplicate layout id blk/);
	assert.throws(
		() => build(library(), { ghost: { authors: [] } }),
		/credits ghost, which the library does not hold/
	);
	assert.throws(
		() => build(library(), {}, { reg: 'author = "A"\nlicence = "gpl"\n' }),
		/reg: .* no licence gpl/
	);
});
