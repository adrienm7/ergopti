// tools/test/test-phone-pages.cjs

/**
 * ==============================================================================
 * GATE: phone-pages
 * PURPOSE:
 * Android and iOS show the same settings: the same pages, sections and rows, in
 * the same order, under the same names. A row a system lacks stays at its place,
 * grayed, with its reason (maintainer, 2026-12-31). Both builds take their pages
 * from settings/pages.json through phone-pages.cjs; this gate checks:
 *   1. the two sets of pages have the same names in the same order;
 *   2. each row is there or says why it is not, and no phone hides one;
 *   3. what nobody wrote yet (`pending`) is in the baseline, which may only
 *      shrink and must be empty for the version 2.0.
 *
 * ROOT CAUSE GUARDED:
 * iOS had pages and an order of its own, and left out in silence what it lacked:
 * a person with both phones found neither the setting nor why it was missing.
 *
 * USAGE: npm run test:phone-pages [-- --shrink]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { PHONES, forSystem, nameOf, pending, read } = require('../lib/menu/phone-pages.cjs');

const TOUCH = repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common');
const BASELINE = path.join(repoPaths.abs('tools.lint'), 'baselines', 'phone-pending-baseline.json');
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/** The names of everything a phone shows, in order: pages, sections and rows. */
const outline = ({ menu, pages }) => ({
	menu: menu.map(({ id, pages: inside }) => [id, inside.map((page) => page.id)]),
	pages: Object.entries(pages).map(([id, sections]) => [
		id,
		sections.map((section) => [section.id, section.rows.map(nameOf)])
	])
});

/** The rows of a phone that are neither drawn nor explained. */
const silent = ({ pages }) =>
	Object.values(pages)
		.flat()
		.flatMap(({ rows }) => rows)
		.filter((row) => row.type === 'missing' && !(row.label && row.reason))
		.map(nameOf);

/** A link has the name and the page of what it leads to, is gray with it, and never leads to what may not be there. */
function selfTestOfLinks({ texts, gray, made, row }) {
	const both = (target) => {
		const { menu, pages } = made(target);
		const rows = [{ type: 'link', to: 'sound' }];
		return { menu, pages: { two: [{ id: 'part', title: 'Part', rows }], ...pages } };
	};
	const link = (target) => forSystem(both(target), 'ios', texts).pages.two[0].rows[0];
	const led = { id: 'link:sound', label: 'Sound', help: 'Heard.' };
	assert.deepEqual(link({ ...row, help: 'Heard.' }), {
		...{ type: 'link', to: 'sound', page: 'one' },
		...led
	});
	assert.deepEqual(link({ ...row, help: 'Heard.', ...gray }), {
		...{ type: 'missing', reason: 'Because.' },
		...{ ...led, label: 'Sound, not on iOS' }
	});
	assert.throws(() => link({ ...row, id: 'other' }), /leads to sound, which no page holds/);
	assert.throws(() => link({ ...row, when: { id: 'a', in: [1] } }), /which may be hidden/);
}

/** What the shared code refuses, and what it makes of a small set of pages. */
function selfTest() {
	const texts = { reasons: { why: 'Because.' }, missing: '{name}, not on {system}' };
	const gray = { platforms: ['android'], unavailable: 'grey', reason_key: 'why' };
	const made = (row, section = {}) => ({
		menu: [{ id: 'one', title: 'One', pages: [] }],
		pages: { one: [{ id: 'part', title: 'Part', ...section, rows: [row] }] }
	});
	const row = { id: 'sound', type: 'switch', default: true, label: 'Sound' };
	const [kept] = forSystem(made({ ...row, ...gray }), 'android', texts).pages.one[0].rows;
	assert.deepEqual(kept, row, 'the system that has a row reads it without its declaration');
	const lost = { type: 'missing', id: 'sound', label: 'Sound, not on iOS', reason: 'Because.' };
	for (const manifest of [made({ ...row, ...gray }), made(row, gray)])
		assert.deepEqual(forSystem(manifest, 'ios', texts).pages.one[0].rows, [lost]);
	const slot = {
		type: 'slot',
		slot: 'list',
		label: 'List',
		lines: [{ id: 'a', label: 'A', ...gray }]
	};
	assert.deepEqual(forSystem(made(slot), 'ios', texts).pages.one[0].rows[0].lines, [
		{ id: 'a', label: 'A, not on iOS', reason: 'Because.' }
	]);
	assert.deepEqual(pending(made({ ...row, ...gray, pending: true })), ['ios: sound']);
	assert.deepEqual(pending(made({ ...row, ...gray })), []);
	selfTestOfLinks({ texts, gray, made, row });
	for (const [wrong, said] of [
		[{ ...gray, unavailable: 'hide' }, /hides no row/],
		[{ ...gray, platforms: ['android', 'ios'] }, /platforms names some/],
		[{ ...gray, platforms: ['windows'] }, /platforms names some/],
		[{ ...gray, reason_key: undefined }, /needs its reason_key/],
		[{ ...gray, reason_key: 'gone' }, /no text is called gone/],
		[{ ...gray, pending: false }, /pending is true or absent/],
		[{ ...gray, label: undefined }, /needs its label/],
		[{ pending: true }, /platforms names some/]
	])
		assert.throws(() => forSystem(made({ ...row, ...wrong }), 'ios', texts), said);
	assert.throws(() => forSystem(made({ type: 'slot', slot: 'list' }), 'ios', texts), /its label/);
	assert.throws(() => forSystem(made(row), 'linux', texts), /no phone is called linux/);
}

function main(argv) {
	selfTest();
	const manifest = readJson(path.join(TOUCH, 'settings', 'pages.json'));
	const shown = PHONES.map((system) => read(repoPaths, system));
	assert.deepEqual(outline(shown[0]), outline(shown[1]), 'both phones show the same settings');
	for (const [i, system] of PHONES.entries())
		assert.deepEqual(silent(shown[i]), [], `${system} leaves these out without a word`);
	const listed = manifest.menu.flatMap(({ id, pages }) => [id, ...pages.map((page) => page.id)]);
	assert.deepEqual(
		listed.filter((id) => !manifest.pages[id]),
		[],
		'each page of the menu says what it holds'
	);
	const now = pending(manifest);
	const { _comment, rows } = readJson(BASELINE);
	const added = now.filter((name) => !rows.includes(name));
	assert.deepEqual(added, [], 'write these rows for this system, or say why it cannot have them');
	const gone = rows.filter((name) => !now.includes(name));
	if (argv.includes('--shrink'))
		fs.writeFileSync(BASELINE, `${JSON.stringify({ _comment, rows: now }, null, '\t')}\n`); // host-bound: --shrink rewrites the committed baseline, on request
	else
		assert.deepEqual(
			gone,
			[],
			'these rows are written now: run npm run test:phone-pages -- --shrink'
		);
	console.log(`phone pages: ok (the same on both phones, ${now.length} rows still to write)`);
}

main(process.argv.slice(2));
