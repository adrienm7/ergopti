// tools/test/analyzer-comparer/layouts-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Link And List At Their Edges
 * DESCRIPTION:
 * A layout that cannot be shared is named nowhere in the link, a trace with no
 * text of its own carries none, a two-letter list keeps its index, and removing
 * one own layout leaves the one shown in detail where it is and the other kept.
 * The search reads whole words, in any case; a rename hidden by the search is
 * given up without a fault; a host corpus without a title is not « My typing ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf } = require('../lib/comparer-mount.cjs');
const { say, trim, layout, keepImported, item, names, run } = require('./layouts-helpers.cjs');

/** The query of the copied link. */
async function linked(page) {
	const before = page.clipboard.length;
	await page.press('la-share');
	for (let turn = 0; turn < 3000 && page.clipboard.length === before; turn++)
		await new Promise((resolve) => setTimeout(resolve, 2));
	assert.equal(page.clipboard.length, before + 1);
	return new URLSearchParams(page.clipboard.at(-1).split('#')[0].split('?')[1]);
}

const own = (search) => ({
	saved: { selected: ['qwerty', 'bepo', 'user_one', 'user_two'] },
	search,
	before: (fresh) => {
		trim();
		keepImported(fresh, [layout('user_one', 'One'), layout('user_two', 'Two')]);
	}
});

/** A compared own layout is neither the link's detail nor its comparison. */
async function ownNamedNowhere() {
	const page = await mount(own('?details=user_one&versus=user_two&tab=trace'));
	assert.equal(page.$('la-frame-main').value, 'user_one');
	assert.equal(page.$('la-frame-comp').value, 'user_two');
	const query = await linked(page);
	assert.equal(query.get('layouts'), 'bepo,qwerty');
	assert.equal(query.has('details'), false);
	assert.equal(query.has('versus'), false);
	assert.equal(query.get('tab'), 'trace');
	assert.equal(query.has('text'), false);
}

/** Removing another own layout keeps the one detailed and the one compared. */
async function removalKeepsTheFrame() {
	const page = await mount(own('?details=bepo&versus=user_two&tab=details'));
	const remove = item(page, 'One').querySelectorAll('.la-mine-actions button')[2];
	await page.press(remove);
	assert.ok(!names(page).includes('One'));
	assert.equal(page.$('la-frame-main').value, 'bepo');
	assert.equal(page.$('la-frame-comp').value, 'user_two');
	assert.equal(page.one('.la-mine-status').className, 'la-mine-status la-ok');
}

/** Two headings are enough for an index; a layout with no author matches no author's name. */
async function twoLetters() {
	const page = await mount({
		host: {
			layouts: [layout('zz_x', 'Alpha zzq'), layout('zz_y', 'Beta zzq')]
		},
		before: () => trim()
	});
	await page.choose('la-filter', 'zzq');
	assert.equal(page.$('la-letters').hidden, false);
	assert.equal(page.all('#la-letters a').length, 2);
	await page.choose('la-filter', 'stryker');
	assert.deepEqual(names(page), []);
	assert.equal(
		page.text('la-pick-count'),
		say('layouts.count', { shown: 0, total: 7, selected: 3 })
	);
}

/** The removed layout leaves the saved ones; the other stays. */
async function removalKeepsTheOther() {
	const page = await mount(own(''));
	await page.press(item(page, 'Two').querySelectorAll('.la-mine-actions button')[2]);
	assert.deepEqual(
		page.saved().imported.map((entry) => entry.id),
		['user_one']
	);
}

/** Words of a name, an id and the authors are found apart, never run together. */
async function searchWords() {
	const page = await mount({
		host: { layouts: [layout('zz_x', 'Alpha QQ', { authors: ['Ada', 'Bo'] })] },
		before: () => trim()
	});
	const found = async (filter) => {
		await page.choose('la-filter', filter);
		return names(page).includes('Alpha QQ');
	};
	assert.equal(await found('alpha qq'), true);
	assert.equal(await found('ADA bo'), true);
	assert.equal(await found('adabo'), false);
	assert.equal(await found('qqzz'), false);
	await page.choose('la-filter', '');
	// The list holds its letter groups alone.
	const list = page.$('la-layout-list');
	assert.equal(list.firstChild.localName, 'section');
	assert.equal(item(page, 'Alpha QQ').querySelector('b.la-layout-name').textContent, 'Alpha QQ');
}

/** A rename the search has since hidden is cancelled without a fault. */
async function hiddenRename() {
	const page = await mount(own(''));
	await page.press(item(page, 'One').querySelectorAll('.la-mine-actions button')[0]);
	const cancel = page.one('.la-rename button[type="button"]');
	await page.choose('la-filter', 'no such layout');
	cancel.click();
	await page.settle();
	assert.deepEqual(names(page), []);
}

/** A corpus the host names by no title is listed under none, not as « My typing ». */
async function untitled() {
	await mount();
	const bare = { ...corpusOf('bare'), title: '' };
	const page = await mount({ host: { corpora: [corpusOf('sample'), bare] } });
	const option = page.one('#la-corpus option[value="bare"]');
	assert.equal(option.textContent, '');
}

run('layouts-edges', [
	ownNamedNowhere,
	removalKeepsTheFrame,
	removalKeepsTheOther,
	twoLetters,
	searchWords,
	hiddenRename,
	untitled
]);
