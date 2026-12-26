// tools/test/mutation/tools/build/import-kla-layouts.test.js

/**
 * ==============================================================================
 * MODULE: KLA Layout Import Tests
 * DESCRIPTION:
 * The import of a Keyboard Layout Analyzer checkout: which file is imported or
 * left out, under which id, name and language. The checkout, the page scripts
 * and both JSON files are the test's own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { plain } from './lib/load-build-tool.cjs';
import {
	XKB_REPLACED,
	kla,
	setup,
	classify,
	known,
	left,
	CODES,
	SCRIPTS
} from './lib/kla-world.cjs';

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
	assert.throws(() => classify(files, { known: [known('tarmak3', 'z')] }), {
		message: 'standard.tarmak3_: the id tarmak3 is taken'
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

test('every digit of the number row takes part in a signature', () => {
	const { signature } = setup({}).load().exports;
	assert.equal(signature({ Digit3: ['3'] }, []), '|··3·······');
});
