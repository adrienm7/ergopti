// tools/test/test-mutation-android-tools-hotstrings.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Hotstrings Test
 * DESCRIPTION:
 * Runs make-assets.mjs on planted families: which hotstrings each file holds,
 * their flags and escapes, and the cases that compare the two engines.
 *
 * ROOT CAUSE ENCODED:
 * A family offered on its own must not stay inside its parent too, and a case
 * answered with the memory of the previous one would compare the wrong thing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { assetsSandbox, item, APP } = require('./lib/mutation-android-tools-assets.cjs');

const usual = { id: 'three', name: 'Three', rows: {} };
const data = { library_sources: {}, layouts: [usual], boards: {} };
const flagged = [
	item('p', 'plain'),
	item('w', 'word', { wordStart: true }),
	item('i', 'now', { expand: 'immediate' }),
	item('c', 'exact', { conformCase: false }),
	item('s', 'sensitive', { caseSensitive: true, priority: 7 }),
	item('a\tb\tc', 'x\ny\nz', {
		wordStart: true,
		expand: 'immediate',
		conformCase: false,
		caseSensitive: true,
		priority: -1
	}),
	item('k', '{cursor}'),
	item('d', 'on {date}')
];
const families = {
	fam: [...flagged, item('own', 'alone', { section: 'own' })],
	famous: [item('f', 'famous'), item('g', 'extra', { section: 'own' })],
	off: [item('o', 'off')],
	french: [item('bjr', 'bonjour')]
};
const box = assetsSandbox({
	offered: [
		{ id: 'fam', on: true },
		{ id: 'fam.own', on: false },
		{ id: 'famous', on: true },
		{ id: 'off', on: false },
		{ id: 'french', on: true }
	],
	presets: { recommended: ['fam.main', 'fam.own', 'famous.own', 'off', 'french'], all: [] },
	families,
	data
});
const made = box.make();
assert.equal(made.status, 0, made.stderr);
// Six of fam, one of famous and one of french are on; `off` is offered but off. The board of big keys counts as a layout.
assert.equal(made.stdout, '2 layouts, 8 hotstrings on by default.\n');

// ==============================
// ======= 1/ The files =========
// ==============================

const rows = (...list) => `${list.map((row) => row.join('\t')).join('\n')}\n`;
assert.equal(
	box.asset('hotstrings/fam.tsv'),
	rows(
		['p', 'plain', 0, 0],
		['w', 'word', 1, 0],
		['i', 'now', 2, 0],
		['c', 'exact', 4, 0],
		['s', 'sensitive', 8, 7],
		['a\\tb\\tc', 'x\\ny\\nz', 15, -1]
	)
);
assert.equal(box.asset('hotstrings/fam.own.tsv'), rows(['own', 'alone', 0, 0]));
assert.equal(box.asset('hotstrings/famous.tsv'), rows(['g', 'extra', 0, 0]));
assert.equal(box.asset('hotstrings/off.tsv'), rows(['o', 'off', 0, 0]));
// Those of a language go to its file, never in the application.
assert.equal(box.read(`${APP}/out/files/hotstrings/french.tsv`), rows(['bjr', 'bonjour', 0, 0]));
assert.throws(() => box.asset('hotstrings/french.tsv'), /ENOENT/);
assert.throws(() => box.read(`${APP}/out/files/hotstrings/fam.tsv`), /ENOENT/);

// ==============================
// ======= 2/ The cases =========
// ==============================

const small = assetsSandbox({
	offered: [
		{ id: 'fam', on: true },
		{ id: 'off', on: false }
	],
	presets: { recommended: ['fam', 'off'] },
	families: {
		fam: [item('ab', '1', { expand: 'immediate' }), item('c𝕒', '2')],
		off: [item('o', 'off')]
	},
	data
});
assert.equal(small.make().status, 0);
const cases = small.read(`${APP}/out/cases.tsv`).split('\n');
const LEADS = ['', 'le ', 'x', '(', '«\u00a0'];
const escaped = (text) => text.replaceAll('\n', '\\n');
/** The stand-in engine answers from the hotstrings that are on, and says it was reset. */
const answer = (before, key) => {
	if (key === ' ') return [before, key, -1, '', ''];
	if (key === '.') return [before, key, 0, '', ''];
	return [before, escaped(key), before.length, 'engine2\\tfresh', `${before}\\n`];
};
const expected = [];
const add = (typed, ends) => {
	for (const word of typed)
		for (const lead of LEADS)
			for (const end of ends) {
				const characters = [...(lead + word + end)];
				const key = characters.pop();
				expected.push(answer(characters.join(''), key).join('\t'));
			}
};
add(['ab', 'AB', 'Ab', 'aB'], ['']);
add(['c𝕒', 'C𝕒', 'C𝕒', 'c𝕒'], [' ', '.', '★', '\n']);
assert.deepEqual(cases, expected);

// =================================
// ======= 3/ An empty family ======
// =================================

const empty = assetsSandbox({
	offered: [{ id: 'fam', on: true }],
	presets: { recommended: ['fam'] },
	families: { fam: [item('k', '{cursor}')] },
	data
});
const failed = empty.make();
assert.notEqual(failed.status, 0);
assert.ok(failed.stderr.includes('Error: No hotstring in fam.'), failed.stderr);

console.log('android tools hotstrings: ok');
