// tools/test/test-site-former-address.cjs

/**
 * ==============================================================================
 * TEST MODULE: Opening A Former Address Of The Site
 * DESCRIPTION:
 * WebKit once followed the server's slash redirect, asked for the page and stayed on its
 * blank one for ten minutes (run 52085243180): the site check turned red for a browser
 * that had shown nothing. Such an opening is made again; a page that leads elsewhere,
 * and an address that never opens, are still refused. A page is closed once its downloads
 * are over: WebKit's network process crashed on those it canceled while they connected.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	INTERNAL_ERROR,
	forgetReopened,
	networkProcesses,
	networkProcessFate
} = require('./browser/site-page-failures.cjs');
const { reachFormer } = require('./browser/site-former-address.cjs');

const TARGET = 'http://site.test/dev/help#faq';
const TIMEOUT = 'page.goto: Timeout 15000ms exceeded.';

/** A browser whose pages stand, one after the other, where the case says. */
function browserOf(...openings) {
	const context = { opened: 0, closed: 0, closedOnceIdle: 0 };
	const browser = { browserType: () => ({ name: () => 'webkit' }) };
	context.browser = () => browser;
	context.newPage = async () => {
		const { at, says, failed = [] } = openings[context.opened++];
		let idle = false;
		const onFailed = [];
		return {
			on: (event, listener) => {
				if (event === 'requestfailed') onFailed.push(listener);
			},
			context: () => context,
			route: async () => {},
			goto: async () => {
				for (const request of failed) for (const listener of onFailed) listener(request);
				if (says) throw new Error(says);
			},
			evaluate: async () => at.shift() ?? 'about:blank',
			locator: () => ({ waitFor: async () => {} }),
			waitForLoadState: async (state) => {
				idle = state === 'networkidle';
			},
			close: async () => {
				context.closed++;
				if (idle) context.closedOnceIdle++;
			}
		};
	};
	return context;
}
const reach = (context) =>
	reachFormer(context, 'http://site.test', '/dev', { from: '/old#faq', target: TARGET });
const failedRequest = (url, reason, navigation) => ({
	url: () => url,
	failure: () => ({ errorText: reason }),
	isNavigationRequest: () => navigation
});
const stuck = () => ({ at: [], says: TIMEOUT });

async function main() {
	const first = browserOf({ at: [TARGET] });
	await reach(first);
	assert.deepEqual([first.opened, first.closed], [1, 1]);
	assert.equal(first.closedOnceIdle, 1, 'a shown page is closed once its downloads are over');

	const second = browserOf(stuck(), { at: ['http://site.test/dev/old/', TARGET] });
	await reach(second);
	assert.deepEqual([second.opened, second.closed], [2, 2], 'a blank page is opened again');

	// The navigation is replaced while it opens: an error of its own, then the target.
	const replaced = browserOf({ at: ['about:blank', TARGET], says: 'WebKit internal error' });
	await reach(replaced);
	assert.equal(replaced.opened, 1);

	// The same error, and nothing shown after it: the site was never judged.
	const refused = { at: [], says: 'page.goto: WebKit encountered an internal error' };
	const again = browserOf(refused, { at: [TARGET] });
	await reach(again);
	assert.equal(again.opened, 2, 'an opening WebKit gave up is made again');

	// WebKit also writes the opening it gave up in the console (run 52898002862): the walk
	// forgets that line, once, because the same address was then reached.
	const old = 'http://site.test/dev/old/';
	const said = (address) => `Failed to load resource: ${INTERNAL_ERROR} (${address})`;
	const failed = [
		failedRequest(old, INTERNAL_ERROR, true),
		failedRequest('http://site.test/dev/a.css', INTERNAL_ERROR, false),
		failedRequest('http://site.test/dev/lost/', 'The network connection was lost.', true)
	];
	const reopened = await reach(browserOf({ ...refused, failed }, { at: [TARGET] }));
	assert.deepEqual(reopened, [old], 'only the navigation WebKit gave up');
	assert.deepEqual(await reach(browserOf({ at: [TARGET] })), []);
	assert.deepEqual(forgetReopened([said(old)], reopened), []);
	const kept = [said(old), said('http://site.test/dev/help/'), `${old} HTTP 404`];
	assert.deepEqual(forgetReopened([said(old), ...kept], reopened), kept, 'one line per opening');
	assert.deepEqual(forgetReopened([said(old)], []), [said(old)], 'never opened again');
	// The console line names the anchor, which no request has (run 52946359518).
	const anchored = said(`${old}#input-text`);
	assert.deepEqual(forgetReopened([anchored, anchored], reopened), [anchored]);
	assert.deepEqual(forgetReopened([said(`${old}more#a`)], reopened), [said(`${old}more#a`)]);

	const never = browserOf(stuck(), stuck(), stuck());
	await assert.rejects(reach(never), /Former address \/old#faq never opened[^]*Timeout 15000ms/);
	assert.equal(never.closed, 3);

	// An internal error says whether WebKit's network process ended (run 52691673546).
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-processes-'));
	try {
		for (const [pid, name] of [
			['6', 'WPENetworkProce'],
			['7', 'WebKitNetworkPr'],
			['8', 'WPEWebProcess']
		]) {
			fs.mkdirSync(path.join(folder, pid));
			fs.writeFileSync(path.join(folder, pid, 'comm'), name + '\n');
		}
		fs.mkdirSync(path.join(folder, 'sys'));
		assert.deepEqual(networkProcesses(folder).sort(), ['6', '7'], 'without a window and with one');
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
	assert.equal(networkProcesses(folder), null, 'a system that cannot say');
	assert.match(networkProcessFate(['7'], ['9']), /ended meanwhile \(7; now 9\)/);
	assert.match(networkProcessFate(['7'], []), /ended meanwhile \(7; now none\)/);
	assert.match(networkProcessFate(['7'], ['7']), /lived on \(7\)/);
	assert.match(networkProcessFate([], []), /was not found/, 'nothing seen is no proof of life');
	assert.equal(networkProcessFate(null, null), '');
	console.log('[OK] A former address is judged by the page the browser shows.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
