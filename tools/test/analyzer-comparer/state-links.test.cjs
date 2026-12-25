// tools/test/analyzer-comparer/state-links.test.cjs

/**
 * ==============================================================================
 * MODULE: What the Comparer Takes From a Link
 * DESCRIPTION:
 * A shared link's parameters, the view another page hands over and a link's
 * blend: what the page follows, refuses by name and leaves saved.
 * ==============================================================================
 */

'use strict';

require('./state-fast-ids.cjs');
const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');
const { value, shownView, ticked, boxOf, resave, nameOf, IDLE } = require('./state-helpers.cjs');

/** The link's choices win over the saved ones without replacing them. */
async function linkFollowed() {
	const text = '😀'.repeat(2000);
	const p = await mount({
		saved: { ...IDLE, corpus: 'sample', keyboard: 'iso', tab: 'pareto', traceText: 'old' },
		search:
			'?lang=fr&keyboard=ansi&format=60&layouts=bepo,,nope,qwerty&details=bepo&versus=qwerty' +
			`&px=mark&py=sfs&text=${encodeURIComponent(text)}`
	});
	assert.equal(window._i18n_locale, 'fr');
	assert.deepEqual(p.warnings, ['layout comparer: the link names no layout nope']);
	assert.equal(value(p, 'la-keyboard'), 'ansi');
	assert.equal(value(p, 'la-format'), '60');
	assert.deepEqual(ticked(p).sort(), [nameOf('bepo'), nameOf('qwerty')].sort());
	assert.deepEqual(shownView(p), ['details'], 'a layout in detail opens « One layout »');
	await resave(p);
	let now = p.saved();
	assert.deepEqual(now.selected, ['qwerty'], 'a link’s layouts are not saved');
	assert.equal(now.tab, 'pareto', 'nor is the view it opens');
	assert.equal(now.traceText, text);
	assert.deepEqual(now.pareto, { x: 'mark', y: 'sfs', frontOnly: false });
	await p.press('la-share');
	const query = new URL(p.clipboard.at(-1)).searchParams;
	assert.equal(query.get('details'), 'bepo');
	assert.equal(query.get('versus'), 'qwerty');
	// The visitor's own tick makes the selection theirs.
	await p.press(boxOf(p, nameOf('ergol')));
	now = p.saved();
	assert.deepEqual(now.selected.sort(), ['bepo', 'ergol', 'qwerty']);
}

/** What a link asks for and the page does not know is named and left alone. */
async function linkRefused() {
	const p = await mount({
		saved: { ...IDLE, keyboard: 'ansi', tab: 'table', traceText: 'old' },
		search:
			'?lang=fra&corpus=custom&keyboard=nope&format=nope&layouts=nope&details=nope&versus=no' +
			`&tab=help&px=nope&py=nil&blend=sample:50&text=${'a'.repeat(2001)}`,
		before: () => {
			delete window._i18n_locale;
		}
	});
	assert.equal(window._i18n_locale, undefined, 'only a two-letter language is taken');
	assert.deepEqual(p.warnings, [
		'layout comparer: the link names no built-in corpus custom',
		'layout comparer: the link names no keyboard nope',
		'layout comparer: the link names no keyboard format nope',
		'layout comparer: the link names no layout nope',
		'layout comparer: the link names no layout nope (details)',
		'layout comparer: the link names no layout no (versus)',
		'layout comparer: the link names no tab help',
		'layout comparer: the link names no Pareto value nope (px)',
		'layout comparer: the link names no Pareto value nil (py)',
		'layout comparer: the link\u2019s blend sample:50 does not read'.replace('\u2019', "'"),
		'layout comparer: the link’s trace text is too long'
	]);
	assert.equal(value(p, 'la-keyboard'), 'ansi', 'the saved choice stays');
	assert.equal(value(p, 'la-corpus'), 'custom');
	assert.deepEqual(ticked(p), [nameOf('qwerty')]);
	assert.deepEqual(shownView(p), ['table']);
	await resave(p);
	assert.equal(p.saved().traceText, 'old');
}

/** The view a link opens, by what the link names. */
async function linkViews() {
	for (const [search, view] of [
		['?tab=pareto&details=qwerty', 'pareto'],
		['?layouts=qwerty', 'overview'],
		['?corpus=fr_swann', 'overview']
	]) {
		const p = await mount({
			saved: { ...IDLE, tab: 'table', selected: [] },
			search
		});
		assert.deepEqual(shownView(p), [view], search);
		if (search.includes('corpus')) assert.equal(value(p, 'la-corpus'), 'fr_swann');
	}
	// A value of the Pareto tab alone leaves the other as saved.
	for (const [search, expected] of [
		['?px=mark', { x: 'mark', y: 'sfs' }],
		['?py=mark', { x: 'lsb', y: 'mark' }]
	]) {
		const p = await mount({ saved: { ...IDLE, pareto: { x: 'lsb', y: 'sfs' } }, search });
		await resave(p);
		assert.deepEqual(p.saved().pareto, { ...expected, frontOnly: false }, search);
	}
}

/** A tab of the Optimiser's bar hands over its view, text and keyboard. */
async function handedView() {
	const handOver = (shared) => (page) => {
		// The key is the Studio's own: answer whichever one the page takes the view from.
		const read = page.sessionStorage.getItem;
		page.sessionStorage.getItem = (key) =>
			key.endsWith('.comparer_view.v1') ? JSON.stringify(shared) : read(key);
	};
	const p = await mount({
		saved: IDLE,
		before: handOver({ view: 'table', corpus: 'sample', keyboard: 'ansi' })
	});
	assert.deepEqual(shownView(p), ['table']);
	assert.equal(value(p, 'la-corpus'), 'sample');
	assert.equal(value(p, 'la-keyboard'), 'ansi');
	const q = await mount({
		saved: IDLE,
		search: '?tab=pareto',
		before: handOver({ view: 'nowhere', corpus: 'custom', keyboard: 'nope' })
	});
	assert.deepEqual(shownView(q), ['pareto']);
	assert.equal(value(q, 'la-corpus'), 'custom');
	assert.equal(value(q, 'la-keyboard'), 'iso');
}

/** A link's blend of built-in texts is mixed and compared. */
async function linkBlend() {
	const p = await mount({
		saved: { ...IDLE, selected: [] },
		search: '?blend=fr_swann:3,fr_autonomy:1'
	});
	assert.equal(value(p, 'la-corpus'), 'blend');
	assert.equal(value(p, 'la-blend-corpus-0'), 'fr_swann');
	assert.equal(value(p, 'la-blend-corpus-1'), 'fr_autonomy');
	assert.deepEqual(
		[0, 1, 2].map((i) => value(p, `la-blend-weight-${i}`)),
		['3', '1', '0']
	);
	assert.deepEqual(p.saved().blend, [
		{ id: 'fr_swann', weight: 3 },
		{ id: 'fr_autonomy', weight: 1 }
	]);
}

async function main() {
	await linkFollowed();
	await linkRefused();
	await linkViews();
	await handedView();
	await linkBlend();
	console.log('[OK] the Comparer’s links');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
