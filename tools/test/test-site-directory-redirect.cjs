// tools/test/test-site-directory-redirect.cjs

/**
 * ==============================================================================
 * MODULE: Site Directory Redirect Test
 * DESCRIPTION:
 * Holds the loopback server of site-structure.playwright.cjs to GitHub Pages'
 * directory redirect (/x to /x/ when the site has x/index.html and no x.html)
 * and to nothing more: a redirect names one of the built site's own
 * directories, never a path echoed from the request, so "//host" cannot send
 * the browser to another host. Holds as well what that check leaves out of
 * WebKit's errors: only a request cut because its page was left.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { cutByLeaving } = require('./browser/site-page-failures.cjs');
const {
	directorySlash,
	directorySlashTargets
} = require('./browser/site-structure.playwright.cjs');

const site = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-site-redirect-'));
try {
	for (const dir of ['docs', repoPath('{docs}/deep'), 'a b', 'page', 'v1.0', 'empty'])
		fs.mkdirSync(path.join(site, dir), { recursive: true });
	for (const file of [
		repoPath('{docs}/index.html'),
		repoPath('{docs}/deep/index.html'),
		'a b/index.html',
		'page/index.html'
	])
		fs.writeFileSync(path.join(site, file), '<p>x</p>');
	fs.writeFileSync(path.join(site, 'page.html'), '<p>x</p>');
	fs.writeFileSync(path.join(site, 'v1.0', 'index.html'), '<p>x</p>');

	for (const basePath of ['', '/dev']) {
		const targets = directorySlashTargets(site, basePath);
		const slash = (url) => directorySlash(targets, basePath, url);
		assert.equal(slash(`${basePath}/docs`), `${basePath}/docs/`);
		assert.equal(slash(`${basePath}/docs?x=1`), `${basePath}/docs/?x=1`, 'the query is kept');
		assert.equal(slash(`${basePath}/docs/deep`), `${basePath}/docs/deep/`);
		assert.equal(slash(`${basePath}/a%20b`), `${basePath}/a%20b/`);
		assert.equal(slash(`${basePath}/docs/`), null, 'a slashed address is served');
		assert.equal(slash(`${basePath}/page`), null, 'x.html answers /x itself');
		assert.equal(slash(`${basePath}/empty`), null, 'a directory without index.html');
		assert.equal(slash(`${basePath}/v1.0`), null, 'an extension is a file name');
		assert.equal(slash(`${basePath}/missing`), null);
		assert.equal(slash(`${basePath}/%E0%A4%A`), null, 'a malformed escape is no target');
		// A path that echoed back would leave the site.
		for (const hostile of [`${basePath}//docs`, `${basePath}/./docs`, `${basePath}/../docs`])
			assert.equal(slash(hostile), null, `${hostile} is no target`);
	}
	assert.equal(directorySlash(directorySlashTargets(site, '/dev'), '/dev', '/docs'), null);
} finally {
	fs.rmSync(site, { recursive: true, force: true });
}

const ORIGIN = 'http://127.0.0.1:4000';
const REFUSED =
	'/127.0.0.1:4000/dev/rolls.toml due to access control checks. (on http://127.0.0.1:4000/dev/lab)';
const CUT = [`${ORIGIN}/dev/rolls.toml cancelled`];
assert.equal(cutByLeaving(REFUSED, ORIGIN, CUT), true, 'a request its page left is no error');
assert.equal(cutByLeaving(REFUSED, ORIGIN, []), false, 'an answered request is');
assert.equal(cutByLeaving(`${ORIGIN}/dev/rolls.toml HTTP 404`, ORIGIN, CUT), false, 'so is a 404');

const MODULE =
	'TypeError: Importing a module script failed. (on http://127.0.0.1:4000/learn/rolls)';
const CANCELED = `${ORIGIN}/js/motion.js Load request cancelled`;
const LOST = `${ORIGIN}/js/lab.js The network connection was lost.`;
assert.equal(cutByLeaving(MODULE, ORIGIN, [CANCELED]), true, 'nor is a module its page left');
for (const [unanswered, why] of [
	[[], 'a module that failed with nothing canceled is'],
	[[LOST], 'so is one the server dropped'],
	[[CANCELED, LOST], 'even beside a canceled one'],
	[[`${ORIGIN}/css/site.css Load request cancelled`], 'a canceled style is no module'],
	[['http://127.0.0.1:4001/js/motion.js Load request cancelled'], 'nor is another origin']
])
	assert.equal(cutByLeaving(MODULE, ORIGIN, unanswered), false, why);

console.log('[OK] the site server redirects only to its own directories.');
