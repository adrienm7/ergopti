// tools/test/analyzer-comparer/layouts-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Link And List At Their Edges
 * DESCRIPTION:
 * A layout that cannot be shared is named nowhere in the link, a trace with no
 * text of its own carries none, a two-letter list keeps its index, and removing
 * one own layout leaves the one shown in detail where it is.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');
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

run('layouts-edges', [ownNamedNowhere, removalKeepsTheFrame, twoLetters]);
