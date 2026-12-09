// tools/test/test-site-directory-redirect.cjs

/**
 * ==============================================================================
 * MODULE: Site Directory Redirect Test
 * DESCRIPTION:
 * Holds the loopback server of site-structure.playwright.cjs to GitHub Pages'
 * directory redirect (/x to /x/ when the site has x/index.html and no x.html)
 * and to nothing more: a redirect names one of the built site's own
 * directories, never a path echoed from the request, so "//host" cannot send
 * the browser to another host.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	directorySlash,
	directorySlashTargets
} = require('./browser/site-structure.playwright.cjs');

const site = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-site-redirect-'));
try {
	for (const dir of ['docs', 'docs/deep', 'a b', 'page', 'v1.0', 'empty'])
		fs.mkdirSync(path.join(site, dir), { recursive: true });
	for (const file of [
		'docs/index.html',
		'docs/deep/index.html',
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

console.log('[OK] the site server redirects only to its own directories.');
