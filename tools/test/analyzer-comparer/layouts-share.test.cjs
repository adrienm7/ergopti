// tools/test/analyzer-comparer/layouts-share.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Share Link
 * DESCRIPTION:
 * What the copied link names and carries, where it opens, and what the page
 * says of the copy: own layouts in the fragment, a long link, a refusal.
 *
 * FEATURES & RATIONALE:
 * 1. The clipboard holds the link: every case is read from it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
const { say, trim, layout, keepImported, item, run } = require('./layouts-helpers.cjs');

/** The address the mounted page is served from. */
const ownAddress = (page) => `${page.location.origin}${page.location.pathname}`;
const status = (page) => page.text('la-share-status');

/** Waits until the page says how the copy went. */
async function announced(page) {
	for (let turn = 0; turn < 3000 && page.$('la-share-status').hidden; turn++)
		await new Promise((resolve) => setTimeout(resolve, 2));
	assert.equal(page.$('la-share-status').hidden, false, 'the copy was never announced');
}

/** Copies the link and returns what reached the clipboard. */
async function copied(page) {
	const before = page.clipboard.length;
	await page.press('la-share');
	await announced(page);
	assert.equal(page.clipboard.length, before + 1);
	return page.clipboard.at(-1);
}

/** The user's own layout travels in the fragment, the others by their id. */
async function ownInFragment(page) {
	const format = read('LAYOUT_ANALYSIS').defaultKeyboardFormat();
	const [url, fragment] = (await copied(page)).split('#');
	assert.equal(
		url,
		`${ownAddress(page)}?corpus=fr_swann&keyboard=iso&format=${format}` +
			'&layouts=bepo,qwerty&details=bepo&versus=qwerty&tab=details&lang=fr'
	);
	const carried = await read('window.LAYOUT_FORMATS').fromLink(
		`#${fragment}`,
		read('LAYOUT_ANALYSIS')
	);
	assert.deepEqual(
		carried.map((entry) => entry.name),
		['One']
	);
	assert.equal(status(page), say('share.copied'));
}

/** A browser that cannot deflate says so, and copies nothing. */
async function cannotCompress(page) {
	const compression = globalThis.CompressionStream;
	globalThis.CompressionStream = undefined;
	const count = page.clipboard.length;
	await page.press('la-share');
	await announced(page);
	globalThis.CompressionStream = compression;
	assert.equal(page.clipboard.length, count);
	const refusal = say('formats.refused.link_unsupported', { detail: 'CompressionStream' });
	assert.equal(status(page), refusal);
}

/** Own layout out of the comparison: no fragment. The Pareto tab's two values. */
async function paretoLink(page) {
	await page.press(item(page, 'One').querySelector('input'));
	await page.openView('pareto');
	const x = page.$('la-pareto-x').value;
	const y = page.$('la-pareto-y').value;
	const link = await copied(page);
	assert.ok(link.endsWith(`&tab=pareto&px=${x}&py=${y}&lang=fr`), link);
	assert.ok(!link.includes('#'));
	assert.ok(!link.includes('text='));
}

/** Nothing is announced before the copy is done; a refusal shows the link. */
async function clipboardOutcomes(page) {
	const writeText = navigator.clipboard.writeText;
	let release;
	navigator.clipboard.writeText = () => new Promise((resolve) => (release = resolve));
	await page.press('la-share');
	assert.equal(page.$('la-share-status').hidden, true);
	release();
	await announced(page);
	assert.equal(status(page), say('share.copied'));

	let offered;
	navigator.clipboard.writeText = (text) => {
		offered = text;
		return Promise.reject(new Error('denied'));
	};
	await page.press('la-share');
	await announced(page);
	assert.equal(status(page), say('share.failed', { url: offered }));
	assert.ok(offered.startsWith(`${ownAddress(page)}?`), offered);
	navigator.clipboard.writeText = writeText;
}

const shownBase = async (page) => (await copied(page)).split('?')[0];

/** The site frames the page: the link is the framing page's, when readable. */
async function framedAddress(page) {
	const origin = page.location.origin;
	const framing = { origin, protocol: 'https:', pathname: '/lab/framing' };
	const framedBy = async (top) => {
		globalThis.top = top;
		try {
			return await shownBase(page);
		} finally {
			globalThis.top = globalThis;
		}
	};
	assert.equal(await framedBy({ location: framing }), `${origin}/lab/framing`);
	const other = { ...framing, origin: 'https://other.test' };
	assert.equal(await framedBy({ location: other }), ownAddress(page));
	const closed = {
		get location() {
			throw new Error('cross-origin');
		}
	};
	assert.equal(await framedBy(closed), ownAddress(page));
}

/** A page with no web address of its own (the app's window) shares the site's. */
async function noWebAddress(page) {
	const protocol = page.location.protocol;
	const shared = async (scheme) => {
		page.location.protocol = scheme;
		return shownBase(page);
	};
	assert.equal(await shared('http:'), ownAddress(page));
	const site = await shared('file:');
	const address = new URL(site);
	assert.equal(address.protocol, 'https:');
	assert.equal(address.pathname, '/lab/comparer');
	assert.notEqual(address.host, page.location.host);
	for (const scheme of ['app+https:', 'https:x']) assert.equal(await shared(scheme), site, scheme);
	page.location.protocol = protocol;
}

/** The host's address wins; a link too long for a chat says its size. */
async function hostAndLength(page) {
	const host = globalThis.LAYOUT_ANALYSIS_HOST;
	const { format } = read('window.LAYOUT_ANALYSIS_INFO');
	const long = read('window.LAYOUT_FORMATS').LINK_LONG;
	host.shareUrl = 'https://host.test/c';
	assert.equal(await shownBase(page), 'https://host.test/c');
	const rest = (await copied(page)).length - host.shareUrl.length;
	const padded = async (length) => {
		host.shareUrl = 'h'.repeat(length - rest);
		assert.equal((await copied(page)).length, length);
		return status(page);
	};
	assert.equal(await padded(long), say('share.copied'));
	for (const length of [long + 1, 20480]) {
		const size = format(length / 1024, 0);
		assert.equal(await padded(length), say('share.copied_long', { size }));
	}
}

async function shareWithOwn() {
	const page = await mount({
		saved: { corpus: 'fr_swann', selected: ['qwerty', 'bepo', 'user_one'] },
		search: '?details=bepo&versus=qwerty&lang=fr',
		before: (fresh) => {
			trim();
			keepImported(fresh, [layout('user_one', 'One')]);
		}
	});
	for (const step of [
		ownInFragment,
		cannotCompress,
		paretoLink,
		clipboardOutcomes,
		framedAddress,
		noWebAddress,
		hostAndLength
	])
		await step(page);
}

/** A layout not compared or not shareable is named nowhere; a trace's text is. */
async function traceAndOwnText() {
	const page = await mount({
		saved: { selected: ['qwerty', 'bepo'] },
		search: '?tab=trace&text=a,b+c&details=azerty&versus=user_one',
		before: (fresh) => {
			trim();
			keepImported(fresh, [layout('user_one', 'One')]);
		}
	});
	const link = await copied(page);
	const query = new URLSearchParams(link.split('?')[1]);
	assert.equal(query.get('layouts'), 'bepo,qwerty');
	// The host's own corpus is not named: its text stays on the device.
	for (const name of ['corpus', 'blend', 'lang']) assert.equal(query.has(name), false, name);
	assert.equal(query.get('format'), read('LAYOUT_ANALYSIS').defaultKeyboardFormat());
	assert.equal(query.get('tab'), 'trace');
	assert.equal(query.get('text'), 'a,b c');
	assert.ok(link.includes('text=a,b'));
	assert.notEqual(query.get('details'), 'azerty');
	assert.notEqual(query.get('versus'), 'user_one');
	assert.equal(status(page), say('share.copied_partial'));
	// Another tab carries no text.
	await page.openView('table');
	assert.ok(!(await copied(page)).includes('text='));
}

run('layouts-share', [shareWithOwn, traceAndOwnText]);
