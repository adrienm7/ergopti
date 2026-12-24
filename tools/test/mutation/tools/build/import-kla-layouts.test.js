// tools/test/mutation/tools/build/import-kla-layouts.test.js

/**
 * ==============================================================================
 * MODULE: KLA Layout Import Tests
 * DESCRIPTION:
 * The import of a Keyboard Layout Analyzer checkout: which file is imported, a
 * duplicate or left out, under which id, name, language and credit, and what
 * the command writes into the library and its credits. The checkout, the page
 * scripts and both JSON files are the test's own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import identifiers from '../../../../lib/identifiers.cjs';
import paths from '../../../../lib/paths.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { loadBuildTool, plain, tableFs } from './lib/load-build-tool.cjs';

const TOOL = 'import-kla-layouts.cjs';
const DIR = path.join(path.sep, 'kla');
const LIBRARY = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json');
const CREDITS = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_credits.json');
const SCRIPTS = [
	'layout_analysis/_generated/analysis_data.js',
	'layout_analysis/analysis_engine.js',
	'layout_analysis/layout_formats.js'
];
const DUPLICATE = 'the same letters and digits as a library layout';
const XKB_REPLACED =
	'replaced by the official XKB layout of xkeyboard-config, with its dead keys and AltGr level';
const CODES = ['KeyQ', 'KeyW', 'KeyE', 'Digit1', 'Digit0', 'ThumbL'];

/** Rows typing one character per letter given, on Q, W and E. */
const typing = (letters) =>
	Object.fromEntries(
		Array.from(letters, (char, at) => [CODES[at], [char, null, null, null, 'fifth']])
	);

/**
 * A KLA file, which the fake reader answers as it is told.
 * @param {string|object} rows Its letters on Q, W and E, or its rows.
 * @param {object} [json] The file's own fields.
 * @param {object[]} [unmapped] What the reader could not place.
 * @returns {object} The file's JSON.
 */
const kla = (rows, json = {}, unmapped = []) => ({
	label: 'Label',
	...json,
	read: { layout: { rows: typeof rows === 'string' ? typing(rows) : rows }, unmapped }
});

/**
 * The tool on a fake checkout.
 * @param {Object<string, object>} files File name in layouts/ → JSON (kla()).
 * @param {object} [options]
 * @param {object[]} [options.known] The generated data's layouts.
 * @param {object} [options.library] The library.
 * @param {object} [options.credits] The credit file.
 * @returns {{load: function(string[]=): object, table: object}} The loader and its files.
 */
function setup(files, { known = [], library = {}, credits = {} } = {}) {
	const [data, engine, formats] = SCRIPTS.map((file) => paths.shared('ui', file));
	const table = tableFs({
		[data]: `
			if (typeof TextDecoder !== 'function') throw new Error('no TextDecoder');
			const LAYOUT_ANALYSIS_DATA = { layouts: ${JSON.stringify(known)}, at: new Error().stack };`,
		[engine]: `
			const LAYOUT_ANALYSIS = {
				typingCodes: () => ${JSON.stringify(CODES)},
				after: LAYOUT_ANALYSIS_DATA.layouts.length
			};`,
		[formats]: `
			const LAYOUT_FORMATS = {
				KLA_ACTION_SIGN: /^[⌦⇞]$/,
				fromKla: ({ read, linked }) => {
					// Two keys holding one same value, whatever it is.
					if (linked) read.layout.rows[linked[1]][0] = read.layout.rows[linked[0]][0];
					return read;
				},
				after: LAYOUT_ANALYSIS.after
			};`,
		[LIBRARY]: JSON.stringify(library),
		[CREDITS]: JSON.stringify(credits),
		...Object.fromEntries(
			Object.entries(files).map(([file, json]) => [
				path.join(DIR, 'layouts', file),
				JSON.stringify(json)
			])
		)
	});
	return { table, load: (argv) => loadBuildTool(TOOL, { fs: table, argv }) };
}

/** What classify() makes of files: {imported, notImported, credits}. */
function classify(files, options) {
	const { imported, notImported, credits } = setup(files, options).load().exports.classify(DIR);
	return { imported: plain(imported), notImported, credits: plain(credits) };
}

/** A layout of the generated data. */
const known = (id, letters, fields = {}) => ({
	id,
	name: `Name of ${id}`,
	origin: 'library',
	source: 'other',
	rows: typing(letters),
	...fields
});

/** The entry of a file left out. */
const left = (file, reason, sameAs) => ({
	source: 'kla',
	source_path: `layouts/${file}`,
	reason,
	...(sameAs ? { same_as: sameAs } : {})
});

// ==========================
// ======= 1/ Readers =======
// ==========================

test('the readers are the page scripts, each under its name', () => {
	const { F, DATA, E } = setup({}).load().exports.loadReaders();
	assert.equal(F.KLA_ACTION_SIGN.source, '^[⌦⇞]$');
	assert.deepEqual(plain(E.typingCodes()), CODES);
	assert.ok(DATA.at.includes(`at ${SCRIPTS[0]}:`), DATA.at);
});

test('a signature is the base letter of every code and the ten digits', () => {
	const { signature } = setup({}).load().exports;
	const rows = {
		KeyQ: ['é', 'x'],
		KeyW: ['ab'],
		KeyE: [null, 'x'],
		KeyR: [','],
		KeyT: [['t']],
		KeyU: ['u'],
		Digit1: ['1'],
		Digit2: ['é'],
		Digit3: [null],
		Digit5: ['5'],
		Digit6: ['6'],
		Digit7: ['7'],
		Digit8: ['8'],
		Digit9: ['9'],
		Digit0: ['àb']
	};
	assert.equal(
		signature(rows, ['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY', 'KeyU']),
		'é·····u|1é··56789àb'
	);
	assert.equal(signature({ Digit4: ['4'] }, []), '|···4······');
});

// ==========================
// ======= 2/ Imports =======
// ==========================

test('a file is imported with four levels of the keys it types on, in the board order', () => {
	const rows = {
		Digit0: ['0', '!', '@', '#', 'fifth'],
		KeyQ: ['a', 'A'],
		Unknown: ['z', null, null, null]
	};
	assert.deepEqual(classify({ 'standard.demo': kla(rows, { label: ' Demo ' }) }), {
		imported: [
			{
				id: 'demo',
				name: 'Demo',
				language: 'en',
				source: 'kla',
				source_path: 'layouts/standard.demo',
				fingering: 'standard',
				rows: { KeyQ: ['a', 'A'], Digit0: ['0', '!', '@', '#'] }
			}
		],
		notImported: [],
		credits: {}
	});
	const [{ rows: kept }] = classify({ 'standard.demo': kla(rows) }).imported;
	assert.deepEqual(Object.keys(kept), ['KeyQ', 'Digit0']);
});

test('the boards are read ISO first, then ANSI, then ErgoDox, each by name', () => {
	const files = {
		'ergodox.a': kla('i'),
		'standard.c': kla('g'),
		'european.z': kla('a'),
		'standard.b': kla('b'),
		'european.y': kla('c'),
		'standard.d': kla('h')
	};
	assert.deepEqual(
		classify(files).imported.map((entry) => entry.id),
		['y', 'z', 'b', 'c', 'd', 'a']
	);
});

test('an id is the file name in lower case with underscores, unique', () => {
	const id = (file, options) => classify({ [file]: kla('a') }, options).imported[0].id;
	assert.equal(id('standard.My-Layout v2'), 'my_layout_v2');
	assert.equal(id('standard.--a (-- b.c)--'), 'a_b_c');
	assert.equal(id('standard.3x'), 'kla_3x');
	assert.equal(id('standard.demo', { known: [known('demo', 'z')] }), 'demo_kla');
	// An earlier import of this source does not take its own ids.
	assert.equal(id('standard.demo', { known: [known('demo', 'z', { source: 'kla' })] }), 'demo');
	assert.deepEqual(
		classify({ 'european.demo': kla('a'), 'standard.demo': kla('b') }).imported.map(
			(entry) => entry.id
		),
		['demo', 'demo_kla']
	);
});

test('the Tarmak files have their own ids, which nothing else may take', () => {
	const files = {
		'standard.tarmak3': kla('a'),
		'standard.tarmak3_': kla('b'),
		'standard.tarmak4': kla('c'),
		'standard.tarmak4_': kla('d')
	};
	assert.deepEqual(
		classify(files).imported.map((entry) => entry.id),
		['tarmak3_etr', 'tarmak3', 'tarmak4_etro', 'tarmak4']
	);
	assert.throws(() => classify(files, { known: [known('tarmak4', 'z')] }), {
		message: 'standard.tarmak4_: the id tarmak4 is taken'
	});
});

test('a name already used says where it comes from', () => {
	const names = (files, options) => classify(files, options).imported.map((entry) => entry.name);
	const demo = { 'standard.demo': kla('a', { label: 'Demo' }) };
	assert.deepEqual(names(demo, { known: [known('x', 'z', { name: 'Demo' })] }), ['Demo (KLA)']);
	assert.deepEqual(names(demo, { known: [known('x', 'z', { name: 'Demo', source: 'kla' })] }), [
		'Demo'
	]);
	assert.deepEqual(names({ ...demo, 'standard.other': kla('b', { label: 'Demo' }) }), [
		'Demo',
		'Demo (KLA)'
	]);
});

test('some files have a stated language and name', () => {
	const stated = {
		'european.azerty': ['fr', null],
		'european.bepo': ['fr', null],
		'european.bvofrak1': ['fr', 'BvoFRak 1.0 FR'],
		'european.colemak-estonian': ['et', null],
		'european.colemak_hu': ['hu', null],
		'european.germandvorak2': ['de', null],
		'european.qwerty-danish': ['da', null],
		'european.qwerty-estonian': ['et', null],
		'standard.azerty': ['fr', null],
		'standard.bvofrak1': ['fr', 'BvoFRak 1.0 FR (ANSI)'],
		'standard.dangvu': ['en', 'Dangvu'],
		'standard.dvorakmod': ['en', 'Dvorak IU Swap'],
		'standard.qwerty-danish': ['da', null],
		'standard.siwei': ['en', 'Siwei'],
		'ergodox.buteck': ['de', 'BuTeck'],
		'ergodox.colemakcub': ['en', 'Colemak Cub'],
		'ergodox.gelatin': ['en', 'Gelatin'],
		'ergodox.jeff': ['en', 'Jeff'],
		'ergodox.kinesis-asr': ['sv', 'Svorak-r'],
		'ergodox.modified-upd': ['en', 'Modified UPD'],
		'ergodox.neo2_inprogress': ['de', 'Neo 2 in progress (Samuel Suther)'],
		'ergodox.neo2_inprogress2': ['de', 'Neo 2 in progress (Wolf Belschner)'],
		'ergodox.qgmlwbcub': ['en', 'QGMLWB Cub'],
		'ergodox.qgmlwycub': ['en', 'QGMLWY Cub'],
		'ergodox.taserfr': ['fr', null],
		'ergodox.workman': ['en', 'Workman Cub']
	};
	const files = Object.fromEntries(
		Object.keys(stated).map((file, at) => [
			file,
			kla(String.fromCodePoint(0x61 + at), { label: `Label of ${file}` })
		])
	);
	const { imported } = classify(files);
	assert.deepEqual(
		Object.fromEntries(
			imported.map((entry) => [
				entry.source_path.slice('layouts/'.length),
				[entry.language, entry.name]
			])
		),
		Object.fromEntries(
			Object.entries(stated).map(([file, [language, name]]) => [
				file,
				[language, name ?? `Label of ${file}`]
			])
		)
	);
});

// ===========================
// ======= 3/ Left out =======
// ===========================

test('three files are left out by judgement', () => {
	assert.deepEqual(
		classify({
			'standard.neo2': kla('a'),
			'standard.hackers-dvorak-on': kla('b'),
			'standard.spanish-dvorak': kla('c')
		}),
		{
			imported: [],
			notImported: [
				left(
					'standard.hackers-dvorak-on',
					'the same keys as standard.programmer-dvorak-on, by the same author'
				),
				left(
					'standard.neo2',
					'an earlier entry of Neo 2 without its umlauts; standard.neo2_new holds the layout'
				),
				left(
					'standard.spanish-dvorak',
					`${XKB_REPLACED}; KLA's file exchanges R and H against it, a slip of its transcription: ` +
						"Jorge Sanz, whom it credits, typed xkeyboard-config's es(dvorak) (his blog, 2011-04-16 " +
						'and 2011-05-28), whose letters have not changed since it was added in 2005 (commit 2aca64fd)',
					'spanish_dvorak'
				)
			],
			credits: {}
		}
	);
});

test('a file with a letter on two keys is left out', () => {
	const run = (rows) => classify({ 'standard.demo': kla(rows) });
	const twice = {
		KeyQ: ['z'],
		KeyW: ['a'],
		KeyE: ['z'],
		KeyR: ['a'],
		KeyT: ['z'],
		KeyY: ['b'],
		KeyU: [',', 'c'],
		KeyI: [',', 'c'],
		KeyO: [['d']],
		KeyP: [['d']],
		KeyA: ['ee'],
		KeyS: ['ee'],
		KeyD: [null],
		KeyF: [null]
	};
	assert.deepEqual(run(twice), {
		imported: [],
		notImported: [left('standard.demo', 'places a z on two keys')],
		credits: {}
	});
	for (const code of ['KeyE', 'KeyR', 'KeyT']) delete twice[code];
	assert.equal(run(twice).imported.length, 1);
	// A cell that is no text is no letter, even the same one on two keys.
	const cells = kla({ KeyQ: [['d']], KeyW: [null] }, { linked: ['KeyQ', 'KeyW'] });
	assert.equal(classify({ 'standard.demo': cells }).imported.length, 1);
});

test('a file with characters on keys the board has no code for is left out', () => {
	const run = (...details) =>
		classify({
			'standard.demo': kla(
				'a',
				{},
				details.map((detail) => (typeof detail === 'string' ? { what: 'key', detail } : detail))
			)
		}).notImported.map((entry) => entry.reason);
	const lost = (cells) => [`characters on keys the library's keyboards have no code for: ${cells}`];
	assert.deepEqual(run('16 (x ⌦ y)', '9 (⇞)', '105 (z)'), lost('x y z'));
	assert.deepEqual(run('16 (a 3 (b) c)'), lost('a 3 (b) c'));
	assert.deepEqual(run('16 (⌦ ⇞)', '17 ()', '18 ( \u00a0)'), []);
	assert.deepEqual(run({ what: 'level', detail: '16 (x)' }), []);
	assert.deepEqual(run(), []);
});

// =============================
// ======= 4/ Duplicates =======
// =============================

test('a file of the same letters and digits as a library layout is its duplicate', () => {
	const options = { known: [known('first', 'ab'), known('second', 'ab')] };
	const run = (rows) => classify({ 'standard.demo': kla(rows) }, options);
	assert.deepEqual(run('ab'), {
		imported: [],
		notImported: [left('standard.demo', DUPLICATE, 'first')],
		credits: {}
	});
	assert.equal(run('ba').imported.length, 1);
	assert.equal(run({ ...typing('ab'), Digit1: ['1'] }).imported.length, 1);
	// A copy of an earlier import of this source is imported again.
	assert.equal(
		classify({ 'standard.demo': kla('ab') }, { known: [known('demo', 'ab', { source: 'kla' })] })
			.imported.length,
		1
	);
});

test('a file of the same arrangement as an earlier file is its duplicate', () => {
	const files = {
		'standard.one': kla('ab', { author: 'Someone' }),
		'european.two': kla('ab')
	};
	assert.deepEqual(classify(files).notImported, [left('standard.one', DUPLICATE, 'two')]);
	assert.deepEqual(classify(files).credits, {}, 'its layout is not a library one yet');
});

test('some duplicates state their reason or their layout', () => {
	const files = {
		'european.qwerty-spanish': kla('a'),
		'standard.adnw': kla('b'),
		'standard.neo2_new': kla('c')
	};
	const options = { known: [known('es', 'a'), known('klanext', 'b'), known('neo', 'c')] };
	assert.deepEqual(classify(files, options).notImported, [
		left('european.qwerty-spanish', XKB_REPLACED, 'es'),
		left('standard.adnw', DUPLICATE, 'adnw'),
		left('standard.neo2_new', XKB_REPLACED, 'neo')
	]);
	for (const file of Object.keys(files))
		assert.throws(() => classify({ [file]: kla('d') }, options), {
			message: `${file}: STATED_DUPLICATES names a file that is not a duplicate`
		});
});

// ==========================
// ======= 5/ Credits =======
// ==========================

test('an imported layout is credited to its author, KLA’s own author aside', () => {
	const credit = (json) => classify({ 'standard.demo': kla('a', json) }).credits.demo;
	const url = 'https://a.org';
	assert.deepEqual(credit({ author: ' Someone ' }), { authors: ['Someone'] });
	for (const author of ['Patrick Gillespie', 'PatrickGillespie', '', undefined])
		assert.equal(credit({ author }), undefined, author);
	for (const author of ['By Patrick Gillespie', 'Patrick Gillespie Jr', 'Patrick  Gillespie'])
		assert.deepEqual(credit({ author }), { authors: [author] });
	const linked = (authorUrl, moreInfoUrl) =>
		credit({ author: 'Someone', authorUrl, moreInfoUrl }).url;
	assert.equal(linked(url, 'https://b.org'), url);
	assert.equal(linked('http://a.org'), 'http://a.org');
	assert.equal(linked(undefined, url), url);
	for (const invalid of ['', 'ftp://a.org', 'see https://a.org', 'https:/a.org', [url]]) {
		assert.equal(linked(invalid, url), url);
		assert.equal(linked(invalid, invalid), undefined);
	}
});

test('a duplicate credits a library layout that has no credit yet', () => {
	const credits = (files, fields) =>
		classify(files, { known: [known('first', 'ab', fields)] }).credits;
	const by = (author, url) => kla('ab', { author, authorUrl: url });
	assert.deepEqual(credits({ 'standard.a': by(' Someone ', 'https://a.org') }), {
		first: { authors: ['Someone'], url: 'https://a.org' }
	});
	assert.deepEqual(credits({ 'standard.a': by('One'), 'standard.b': by('Two') }), {
		first: { authors: ['One'] }
	});
	assert.deepEqual(credits({ 'standard.a': by('Someone') }, { origin: 'registry' }), {});
	for (const author of ['Patrick Gillespie', '', undefined])
		assert.deepEqual(credits({ 'standard.a': by(author) }), {});
});

// ============================
// ======= 6/ Rewriting =======
// ============================

const SOURCE = {
	name: 'Keyboard Layout Analyzer',
	url: `https://${identifiers.hosts.github}/patorjk/keyboard-layout-analyzer/tree/c4f2f9bb43ca8de98c8cb0cd28a78043602c7dcb/layouts`,
	commit: 'c4f2f9bb43',
	licence:
		'MIT (repository, « Copyright (C) 2015-present Patrick Gillespie and other contributors »); arrangements re-encoded'
};
const entry = (id, letters, fields = {}) => ({
	id,
	name: 'Label',
	language: 'en',
	source: 'kla',
	source_path: `layouts/standard.${id}`,
	fingering: 'standard',
	rows: plain(typing(letters)),
	...fields
});
/** An entry as the import states it: four levels. */
const fresh = (id, letters, fields) => {
	const made = entry(id, letters, fields);
	for (const code of Object.keys(made.rows)) made.rows[code] = made.rows[code].slice(0, 4);
	return made;
};

/** A checkout, a library and credits that hold one case of each kind. */
function sample() {
	const files = {
		'standard.kept': kla('a', { author: 'Kept Author', authorUrl: 'https://kept.org' }),
		'standard.new': kla('b', { label: 'New', author: 'New Author' }),
		'standard.checked': kla('c', { label: 'Checked', author: 'Checked Author' }),
		'standard.copy': kla('z', { author: 'Copy Author' }),
		'standard.twice': kla('dd'),
		'standard.anonymous': kla('e', { label: 'Anonymous' })
	};
	const handmade = { id: 'handmade', source: 'other', rows: {}, extra: 1 };
	const library = {
		note: 'kept',
		sources: { kla: { name: 'outdated' }, other: { name: 'Other' } },
		layouts: [
			entry('gone', 'x'),
			handmade,
			entry('kept', 'y', {
				name: 'Old name',
				language: 'fr',
				fingering: 'old',
				source_path: 'layouts/old',
				dead_keys: { acute: 1 }
			}),
			entry('anonymous', 'e')
		],
		not_imported: [
			left('standard.gone', 'old'),
			{ source: 'other', source_path: 'x', reason: 'theirs' },
			{ ...left('standard.twice', 'old'), note: 'dropped' }
		]
	};
	const credits = {
		about: 'kept',
		credits: {
			gone: { authors: ['Gone'], basis: 'collection' },
			anonymous: { authors: ['Once'], basis: 'collection' },
			theirs: { authors: ['Theirs'], basis: 'collection' },
			handmade: { authors: ['By hand'], basis: 'collection' },
			kept: { authors: ['Old'], url: 'https://old.org', basis: 'collection' },
			checked: { authors: ['The designer'], basis: 'author' },
			copied: { authors: ['Unsure'], basis: 'collection' }
		}
	};
	return { files, options: { known: [known('copied', 'z')], library, credits }, handmade };
}

/** What the import makes of sample(). */
function rewritten(handmade) {
	return {
		library: {
			note: 'kept',
			sources: { kla: SOURCE, other: { name: 'Other' } },
			layouts: [
				handmade,
				{ ...fresh('kept', 'a', { name: 'Label (KLA)' }), dead_keys: { acute: 1 } },
				fresh('anonymous', 'e', { name: 'Anonymous' }),
				fresh('checked', 'c', { name: 'Checked' }),
				fresh('new', 'b', { name: 'New' })
			],
			not_imported: [
				{ source: 'other', source_path: 'x', reason: 'theirs' },
				left('standard.twice', 'places d on two keys'),
				left('standard.copy', DUPLICATE, 'copied')
			]
		},
		credits: {
			about: 'kept',
			credits: {
				theirs: { authors: ['Theirs'], basis: 'collection' },
				handmade: { authors: ['By hand'], basis: 'collection' },
				kept: { authors: ['Kept Author'], url: 'https://kept.org', basis: 'collection' },
				checked: { authors: ['The designer'], basis: 'author' },
				copied: { authors: ['Copy Author'], basis: 'collection' },
				new: { authors: ['New Author'], basis: 'collection' }
			}
		}
	};
}

test('the command rewrites its own entries at their places and nothing else', () => {
	const { files, options, handmade } = sample();
	options.known.push(known('labelled', 'q', { name: 'Label' }));
	const { load, table } = setup(files, options);
	const { failure, logs } = load([DIR]);
	assert.equal(failure, null);
	const expected = rewritten(handmade);
	assert.deepEqual(table.writes, [LIBRARY, CREDITS]);
	const text = (value) => `${JSON.stringify(value, null, '\t')}\n`;
	assert.equal(table.files.get(LIBRARY), text(expected.library));
	assert.equal(table.files.get(CREDITS), text(expected.credits));
	assert.deepEqual(logs, [
		'import-kla-layouts — 4 imported, 2 not imported (1 duplicates)',
		`  layouts/standard.copy: ${DUPLICATE} (copied)`,
		'  layouts/standard.twice: places d on two keys'
	]);
});

test('the import returns its result without writing it', () => {
	const { files, options } = sample();
	delete options.library.not_imported;
	const { load, table } = setup(files, options);
	const tool = load();
	assert.deepEqual([tool.logs, tool.errors], [[], []]);
	const creditFile = plain(options.credits);
	const result = tool.exports.importInto(DIR, creditFile);
	assert.deepEqual(Object.keys(result), ['library', 'creditFile', 'imported', 'notImported']);
	assert.equal(result.creditFile, creditFile);
	assert.deepEqual(Object.keys(creditFile.credits.new), ['authors', 'basis'], 'no empty link');
	assert.deepEqual(
		result.imported.map((item) => item.id),
		['anonymous', 'checked', 'kept', 'new']
	);
	assert.deepEqual(result.library.not_imported, result.notImported);
	assert.equal(result.notImported.length, 2);
	assert.deepEqual(table.writes, []);
});

test('the command needs a KLA checkout', () => {
	for (const argv of [[], [path.join(path.sep, 'elsewhere')]]) {
		const { load, table } = setup({ 'standard.demo': kla('a') });
		assert.equal(
			load(argv).failure.message,
			'usage: node tools/build/import-kla-layouts.cjs <checkout of patorjk/keyboard-layout-analyzer>'
		);
		assert.deepEqual(table.writes, []);
	}
});
