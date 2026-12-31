// tools/test/mutation/tools/dev/analyser-keycraft.test.js

/**
 * ==============================================================================
 * MODULE: keycraft Comparison Tests
 * DESCRIPTION:
 * The layout files and corpus files written for keycraft, its CSV ranking read
 * back, the gaps per corpus kind and every refusal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { analyserWorld, digest, defaultLayouts, libraryLayout } from '../lib/analyser-world.js';

const LIBRARY = [
	'qwerty',
	'dvorak',
	'colemak',
	'colemak_dh_angle',
	'workman',
	'canary',
	'engram',
	'halmak',
	'norman',
	'qgmlwy'
];
const MANIFEST = JSON.stringify({
	corpora: [{ id: 'txt' }, { id: 'tsv', format: 'tsv' }, { id: 'list', format: 'words' }]
});
const FILES = {
	'/exe': '',
	'/k/data/layouts/zed.klf': '',
	'/k/data/layouts/Abc.KLF': '',
	'/k/data/layouts/ortho.klf': '',
	'/k/data/layouts/angle.klf': '',
	'/k/data/layouts/col.klf': '',
	'/k/data/layouts/thumb.klf': '',
	'/k/data/layouts/_own.klf': '',
	'/k/data/layouts/readme': '',
	'/k/data/config/weights.txt': '',
	'/abs/analyzer/catalog/common/corpora.json': MANIFEST
};
// The keys each of its layouts holds, by position on our fake board.
const at = (entries) => {
	const keys = Array(42).fill(' ');
	for (const [k, c] of entries) keys[k] = c;
	return keys.join('');
};
const KLF = {
	zed: {
		type: 'rowstag',
		keys: at([
			[0, 'z'],
			[13, 'y']
		])
	},
	Abc: { type: 'iso', keys: at([[36, 'e']]) },
	ortho: { type: 'ortho', keys: at([[1, 'o']]) },
	angle: { type: 'anglemod', keys: at([[12, 'n']]) },
	col: { type: 'colstag', keys: at([]) },
	thumb: { type: 'rowstag', keys: at([[2, 't']]) }
};
const RAW = {
	chars: { A: 2, a: 3, ' ': 9, É: 1 },
	bigrams: { Ab: 4, 'a ': 7, ab: 1 },
	trigrams: { AbC: 5, abc: 2, 'a\nc': 3, xyz: 1 }
};

/** keycraft's CSV for the named layouts. */
const csv = (names, edit = (lines) => lines) =>
	edit([
		'loading, please wait',
		'no comma here',
		'Rank,Name,Th,Score,SFB',
		'0,Weight,,1,2',
		'1,,x,9,9',
		...names.map((name, i) => `${i},${name},"a,b",${i}.25,-${i}.50`),
		''
	]).join('\n');

async function keycraft({
	files = FILES,
	argv = [],
	rank = (names) => ({ status: 0, stdout: csv(names) }),
	raw = RAW,
	parts = () => ({ SFB: 1 }),
	layouts = defaultLayouts,
	reference = (name) => name !== '_own',
	requires = {}
} = {}) {
	const world = analyserWorld({
		argv: ['--analyser=keycraft', '--keycraft=/exe', '--keycraft-data=/k', ...argv],
		files: { ...files },
		layouts,
		score: () => 2,
		parts,
		corpus: () => raw,
		spawnSync: (exe, args) => rank(args.slice(7), args),
		requires: {
			'../../build/imports/import-keycraft-layouts.cjs': {
				readKlf: (file) =>
					KLF[
						file
							.split('/')
							.at(-1)
							.replace(/\.klf$/i, '')
					],
				isReference: reference
			},
			'../../codegen/layouts/codegen-layout-analysis-data-js.cjs': {
				corpusText: (corpus) => `counted ${corpus.id}`
			},
			...requires
		}
	});
	await world.run();
	return world;
}

test('keycraft ranks every corpus and the gaps are printed per kind', async () => {
	const world = await keycraft();
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'keycraft (text): 28 points (14 layouts, 2 of its own outside our boards), Score mean |gap| 5.1071, max 11.2500',
		"keycraft (text), per metric (ours − theirs, in the tool's unit):",
		'  Score                    28 points, mean |gap| 5.1071, max 11.2500',
		'  SFB                      28 points, mean |gap| 8.0000, max 14.5000',
		'keycraft (tables): 14 points (14 layouts, 2 of its own outside our boards), Score mean |gap| 5.1071, max 11.2500',
		"keycraft (tables), per metric (ours − theirs, in the tool's unit):",
		'  Score                    14 points, mean |gap| 5.1071, max 11.2500',
		'  SFB                      14 points, mean |gap| 8.0000, max 14.5000'
	]);
	const [first] = world.of('run');
	assert.equal(first[0], '/exe');
	assert.deepEqual(first[1], [
		'rank',
		'-c',
		'txt.txt',
		'-o',
		'csv',
		'-m',
		'all',
		'Abc',
		'angle',
		'ortho',
		'zed',
		...LIBRARY.map((id) => `_ergopti_${id}`)
	]);
	assert.deepEqual(first[2], {
		cwd: '/tmp/t1',
		encoding: 'utf8',
		maxBuffer: 1 << 28,
		timeout: 600000
	});
	assert.equal(world.files.get('/tmp/t1/data/corpus/txt.txt'), 'counted txt');
	assert.equal(world.files.get('/tmp/t1/data/corpus/tsv.txt'), 'counted tsv');
	assert.deepEqual(JSON.parse(world.files.get('/tmp/t1/data/corpus/list.txt.json')), {
		Name: 'tables',
		Unigrams: { a: 5, é: 1 },
		TotalUnigramsCount: 6,
		Bigrams: { ab: 5 },
		TotalBigramsCount: 5,
		Trigrams: { abc: 7, xyz: 1 },
		TotalTrigramsCount: 8,
		Skipgrams: { ac: 7, xz: 1 },
		TotalSkipgramsCount: 8,
		Words: {},
		TotalWordsCount: 0
	});
	const layouts = world.of('score').slice(0, 4);
	assert.deepEqual(
		layouts.map((s) => [s[1].id, s[1].rows, s[1].fingering, s[3].keyboard]),
		[
			['Abc', { Space: ['e', null, null, null] }, 'standard', 'iso'],
			['angle', { KeyA: ['n', null, null, null] }, 'angle', 'iso'],
			['ortho', { KeyW: ['o', null, null, null] }, 'standard', 'ortho'],
			['zed', { KeyQ: ['z', null, null, null], KeyB: ['y', null, null, null] }, 'standard', 'iso']
		]
	);
	assert.equal(digest(world.journal), '7ae1fa2def131df321094412');
});

test('--verbose shows the first six layouts of each corpus', async () => {
	const world = await keycraft({ argv: ['--verbose'] });
	assert.equal(
		world.out[0],
		'  txt                        Abc 0.25/2.000  angle 1.25/2.000  ortho 2.25/2.000  zed 3.25/2.000  _ergopti_qwerty 4.25/2.000  _ergopti_dvorak 5.25/2.000'
	);
});

test('a library layout is written as keycraft notation, angle mods named', async () => {
	const rows = {
		KeyQ: ['~'],
		KeyW: ['_'],
		KeyA: ['A'],
		KeyB: ['a'],
		Space: ['#']
	};
	const layouts = () =>
		defaultLayouts().map((l) => ({
			...l,
			rows: l.id === 'dvorak' ? { KeyQ: ['ab'], KeyW: [null], KeyB: [' '] } : rows,
			fingering: l.id === 'qwerty' ? 'angle' : 'standard'
		}));
	const world = await keycraft({ layouts });
	assert.deepEqual(world.err, []);
	const blank = (n) => Array(n).fill('~').join(' ');
	// Keys 0, 1, 12 and 13 sit on rows one and two; the repeated « a » is left empty.
	assert.equal(
		world.files.get('/tmp/t1/data/layouts/_ergopti_qwerty.klf'),
		`anglemod\n~~ __ ${blank(10)}\na ${blank(11)}\n${blank(12)}\n## ${blank(5)}\n`
	);
	assert.equal(
		world.files.get('/tmp/t1/data/layouts/_ergopti_dvorak.klf'),
		`rowstag\n${blank(12)}\n~ _ ${blank(10)}\n${blank(12)}\n${blank(6)}\n`
	);
});

test('a layout with a letter outside ASCII or a count that is not whole is refused', async () => {
	for (const char of ['é', '\t', '\u007f']) {
		const layouts = () => defaultLayouts().map((l) => ({ ...l, rows: { KeyQ: [char] } }));
		const world = await keycraft({ layouts });
		assert.deepEqual(world.err, [
			'verify-analyser-scores: keycraft: qwerty is not ASCII on its letter rows'
		]);
		assert.equal(world.of('rm').length, 1);
	}
	const half = await keycraft({ raw: { chars: { a: 1.5 } } });
	assert.deepEqual(half.err, ['verify-analyser-scores: keycraft: the count 1.5 is not whole']);
	const empty = await keycraft({ raw: {} });
	assert.deepEqual(empty.err, []);
});

test('keycraft refuses a missing tool or folder and reads its ranking strictly', async () => {
	for (const [gone, message] of [
		['/exe', 'no keycraft executable at /exe'],
		['/k/data/config/weights.txt', "/k is not keycraft's folder (no data/config/weights.txt)"]
	]) {
		const files = { ...FILES };
		delete files[gone];
		assert.deepEqual((await keycraft({ files })).err, [`verify-analyser-scores: ${message}`]);
	}
	assert.deepEqual((await keycraft({ files: { '/exe': '' } })).err, [
		"verify-analyser-scores: /k is not keycraft's folder (no data/layouts)"
	]);
	const failed = await keycraft({ rank: () => ({ status: 2, stderr: 'E', stdout: 'O' }) });
	assert.deepEqual(failed.err, ['verify-analyser-scores: keycraft rank on txt.txt: exit 2\nEO']);
	const noise = `x Rank,Name,\n${'n'.repeat(500)}`;
	const none = await keycraft({ rank: () => ({ status: 0, stdout: noise }) });
	assert.deepEqual(none.err, [
		`verify-analyser-scores: keycraft rank on txt.txt: no CSV\n${noise.slice(0, 400)}`
	]);
	const missing = await keycraft({
		rank: (names) => ({ status: 0, stdout: csv(names.slice(1)) })
	});
	assert.deepEqual(missing.err, ['verify-analyser-scores: keycraft on txt: no row for Abc']);
});

test('only the .klf files are keycraft layouts, read from its data folder', async () => {
	const read = [];
	const requires = {
		'../../build/imports/import-keycraft-layouts.cjs': {
			readKlf: (file) => {
				read.push(file);
				return KLF[
					file
						.split('/')
						.at(-1)
						.replace(/\.klf$/i, '')
				];
			},
			isReference: (name) => name !== '_own'
		}
	};
	const world = await keycraft({
		files: { ...FILES, '/k/data/layouts/zed.klf.bak': '' },
		requires
	});
	assert.deepEqual(world.err, []);
	assert.deepEqual(
		read,
		['Abc.KLF', 'angle.klf', 'col.klf', 'ortho.klf', 'thumb.klf', 'zed.klf'].map(
			(file) => `/k/data/layouts/${file}`
		)
	);
});

test('the ranking is read from its header on, also when it comes first', async () => {
	const bare = (names) => ({ status: 0, stdout: csv(names, (lines) => lines.slice(2)) });
	assert.deepEqual((await keycraft({ rank: bare })).err, []);
	// A line before the header that names a layout is no ranking of it.
	const early = (names) => ({
		status: 0,
		stdout: csv(
			names.filter((name) => name !== 'zed'),
			(lines) => ['1,zed,"",1,1', ...lines]
		)
	});
	const world = await keycraft({ rank: early });
	assert.equal(world.err.length, 1);
	assert.match(world.err[0], /zed/);
});

// « İ » is one character whose lower case is an « i » and a combining dot.
test('a key whose lower case only starts with an ASCII letter is refused', async () => {
	const layouts = () =>
		defaultLayouts().map((layout) => ({ ...layout, rows: { ...layout.rows, KeyQ: ['İ'] } }));
	const world = await keycraft({ layouts });
	assert.deepEqual(world.err, [
		'verify-analyser-scores: keycraft: qwerty is not ASCII on its letter rows'
	]);
});

test('two trigrams of the same ends add up in one skipgram', async () => {
	const world = await keycraft({ raw: { trigrams: { abc: 2, axc: 3 } } });
	const written = JSON.parse(world.files.get('/tmp/t1/data/corpus/list.txt.json'));
	assert.deepEqual([written.Skipgrams, written.TotalSkipgramsCount], [{ ac: 5 }, 5]);
});

test('every row after the header is a ranking, and only its weight row is skipped', async () => {
	// No weight or blank row: the first layout comes right after the header.
	const tight = (names) => ({
		status: 0,
		stdout: csv(names, (lines) => lines.filter((line) => !/^(0,Weight|1,,)/.test(line)))
	});
	assert.deepEqual((await keycraft({ rank: tight })).err, []);
	// keycraft's weight row is never the ranking of a layout named after it; any
	// other name is read, whatever it says.
	for (const [name, err] of [
		['Weight', ['verify-analyser-scores: keycraft on txt: no row for Weight']],
		['mutated', []]
	]) {
		const files = { ...FILES, [`/k/data/layouts/${name}.klf`]: '' };
		const requires = {
			'../../build/imports/import-keycraft-layouts.cjs': {
				readKlf: (file) =>
					file.endsWith(`/${name}.klf`)
						? KLF.zed
						: KLF[
								file
									.split('/')
									.at(-1)
									.replace(/\.klf$/i, '')
							],
				isReference: (layout) => layout !== '_own'
			}
		};
		const rank = (names) => ({
			status: 0,
			stdout: csv(
				names.filter((layout) => layout !== 'Weight'),
				(lines) => lines
			)
		});
		assert.deepEqual((await keycraft({ files, requires, rank })).err, err, name);
	}
});

test('the first three columns of the ranking are never read as metrics', async () => {
	// A metric named in the third column is the thumb column of keycraft: never a value.
	const shifted = (names) => ({
		status: 0,
		stdout: csv(names, (lines) =>
			lines.map((line) => (line.startsWith('Rank,') ? 'Rank,Name,SFB,Score' : line))
		)
	});
	const world = await keycraft({ rank: shifted });
	assert.equal(world.err.length, 1, world.out.join('\n'));
	assert.match(world.err[0], /SFB/);
});

test('a quoted cell of the ranking holds no value of its own', async () => {
	// keycraft quotes only its thumb column; a quoted metric reads as an empty one.
	const quoted = (names) => ({
		status: 0,
		stdout: csv(names, (lines) =>
			lines.map((line) => line.replace(/^(\d+,\w+,"a,b",)([^,]+)/, '$1"$2"'))
		)
	});
	assert.deepEqual((await keycraft({ rank: quoted })).err, []);
});
