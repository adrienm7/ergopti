// tools/test/analyzer-comparer/host-links.test.cjs

/**
 * ==============================================================================
 * MODULE: Layouts the Comparer is handed as it starts
 * DESCRIPTION:
 * The editor's hand-off and the layouts a shared link carries, framed or not,
 * before or after the page's strings land.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	open,
	strings,
	read,
	libraryEntry,
	dom,
	tr,
	names,
	item,
	input
} = require('./host-helpers.cjs');

const turn = () => new Promise((done) => setTimeout(done, 10));
const HANDOFF_KEY = 'ergopti.studio.compare_handoff.v1';
/** A library layout under another id and name, the visitor's own. */
const mine = (id, name) => ({ ...libraryEntry('qwerty'), id, name, origin: 'user' });

/** Waits for what the page does after it has settled (a link read, a store). */
async function until(page, condition, what) {
	for (let i = 0; i < 300 && !condition(); i++) await turn();
	await page.settle();
	assert.ok(condition(), what);
}

async function handOffAndLinks() {
	const F = read('window.LAYOUT_FORMATS');
	const part = await F.toLink([mine('a', 'Linked')]);
	const marked = `Linked (${tr('layout_analysis.share.from_link')})`;

	const handed = await open({
		autostart: true,
		before: (p) => p.sessionStorage.setItem(HANDOFF_KEY, JSON.stringify(mine('h', 'Handed')))
	});
	assert.ok(names(handed).includes('Handed'));
	assert.equal(handed.sessionStorage.getItem(HANDOFF_KEY), null);
	assert.equal(names(handed).length, 6);

	const linked = await open({ autostart: true, hash: `#${part}` });
	await until(linked, () => names(linked).includes(marked), 'the link’s layout is compared');
	assert.equal(names(linked).length, 6);
	assert.equal(linked.$('la-share-status').hidden, true);

	// A fragment that does not read is refused whole, in words.
	const broken = await open({ autostart: true, hash: '#l=1.garbage' });
	const status = () => broken.$('la-share-status');
	await until(broken, () => !status().hidden, 'the refusal is shown');
	const refused = tr('layout_analysis.share.link_refused', { reason: '' });
	assert.ok(status().textContent.startsWith(refused.trim()), status().textContent);
	assert.ok(status().textContent.length > refused.length);
	assert.equal(names(broken).length, 5);
}

async function framedLinks() {
	const F = read('window.LAYOUT_FORMATS');
	const part = await F.toLink([mine('a', 'Linked')]);
	const marked = `Linked (${tr('layout_analysis.share.from_link')})`;
	// Framed: the link is the framing page's, on the same origin only.
	const realTop = window.top;
	const origin = 'https://ergopti.test';
	const frames = [
		[{ location: { origin, hash: `#${part}` } }, '', true],
		[{ location: { origin: 'https://other.test', hash: `#${part}` } }, '', false],
		[{ location: { origin: 'https://other.test', hash: '' } }, `#${part}`, true],
		[
			{
				get location() {
					throw new Error('cross-origin');
				}
			},
			`#${part}`,
			true
		]
	];
	try {
		for (const [top, hash, compared] of frames) {
			const page = await open({ autostart: true, hash, before: () => (window.top = top) });
			if (compared) await until(page, () => names(page).includes(marked), 'framed link');
			else {
				for (let i = 0; i < 20; i++) await turn();
				assert.equal(names(page).length, 5, 'another origin’s link is not read');
			}
		}
	} finally {
		window.top = realTop;
	}
}

async function lateStrings() {
	const F = read('window.LAYOUT_FORMATS');
	const part = await F.toLink([mine('a', 'Linked')]);
	const marked = `Linked (${tr('layout_analysis.share.from_link')})`;
	// The mark is part of the name: the link waits for the page's strings.
	const late = await open({
		autostart: true,
		hash: `#${part}`,
		before: () => delete window._i18n_strings['layout_analysis.share.from_link']
	});
	const announce = async () => {
		late.document.dispatchEvent(new dom.Event('i18n:applied'));
		for (let i = 0; i < 20; i++) await turn();
		await late.settle();
	};
	await announce();
	assert.equal(names(late).length, 5, 'still no strings');
	window._i18n_strings = strings('en');
	await announce();
	await until(late, () => names(late).includes(marked), 'read once the strings land');
	const listed = item(late, marked);
	listed.querySelector('input').click();
	await late.settle();
	await announce();
	assert.equal(item(late, marked).querySelector('input').checked, false, 'read once only');

	// No strings object at all yet.
	const bare = await open({
		autostart: true,
		hash: `#${part}`,
		before: () => (window._i18n_strings = undefined)
	});
	window._i18n_strings = strings('en');
	bare.document.dispatchEvent(new dom.Event('i18n:applied'));
	await until(bare, () => names(bare).includes(marked), 'read once the strings exist');
}

async function main() {
	// The first mount loads the page’s scripts, which the corpora are built with.
	await open();
	await handOffAndLinks();
	await framedLinks();
	await lateStrings();
	console.log('layouts the comparer is handed as it starts: OK');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
