// tools/test/test-lib-download-only-layouts.cjs

/**
 * ==============================================================================
 * MODULE: Download-Only Layouts Test
 * DESCRIPTION:
 * Tells the files of a planted registry's download-only layouts from every other
 * path.
 *
 * ROOT CAUSE ENCODED:
 * Their licence refuses commercial use, so one of their files in an installer
 * is a licence breach, and one of another layout left out breaks the app.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { filesOf } = require('../lib/layouts/download-only-layouts.cjs');

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-registry-'));
const registry = path.relative(REPO_ROOT, folder).split(path.sep).join('/');
try {
	fs.writeFileSync(
		path.join(folder, 'index.json'),
		JSON.stringify({
			layouts: [
				{ id: 'one', distribution: 'download' },
				{ id: 'bundled', distribution: 'bundled' },
				{ id: 'two', distribution: 'download' },
				{ id: 'plain' }
			]
		})
	);
	const downloaded = filesOf(registry);
	for (const [file, expected] of [
		[`${registry}/one/layout.json`, true],
		[`${registry}/two/sub/layout.json`, true],
		[`${registry}/bundled/layout.json`, false],
		[`${registry}/plain/layout.json`, false],
		[`${registry}/one-more/layout.json`, false],
		[`${registry}/index.json`, false],
		[`copy/${registry}/one/layout.json`, false],
		['one/layout.json', false]
	])
		assert.equal(downloaded(file), expected, file);
	fs.writeFileSync(path.join(folder, 'index.json'), JSON.stringify({ layouts: [] }));
	assert.equal(filesOf(registry)(`${registry}/one/layout.json`), false);
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
console.log('[OK] download-only layouts: their files, and no other, are told apart.');
