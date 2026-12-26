// tools/test/test-css-px-to-rem.cjs

/**
 * ==============================================================================
 * MODULE: CSS px to rem Converter Tests
 * DESCRIPTION:
 * Holds the converter that removes the `px` kind of the CSS quality ratchet to
 * its contract: declaration and container query lengths become rem and media
 * query lengths em at the
 * browser's 16 px root, so a page looks the same at the default size; strings,
 * url() payloads, comments and selectors stay as written; and a sheet whose
 * root sets its own font size is refused, since rem would not be 16 px there;
 * and no app window stylesheet sizes its root.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../lib/paths.cjs');
const { allOutputs } = require('../build/generators/generators.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { convertSheet, convert, ROOT_PX } = require('../dev/site/css-px-to-rem.cjs');

assert.equal(ROOT_PX, 16);
assert.equal(convert('16', 'rem'), '1rem');
assert.equal(convert('1', 'rem'), '0.0625rem');
assert.equal(convert('0', 'rem'), '0');
assert.equal(convert('-3', 'rem'), '-0.1875rem');
assert.equal(convert('13.5', 'rem'), '0.84375rem');

const sheet = [
	'/* a 4px gap */',
	'.a-4px { margin: 4px -8px; content: "12px"; background: url(x-2px.svg); }',
	'@media (max-width: 600px) { .b { border: 1px solid; width: calc(100% - 32px); } }'
].join('\n');
const { css, count } = convertSheet(sheet);
assert.equal(count, 5);
assert.equal(
	css,
	[
		'/* a 4px gap */',
		'.a-4px { margin: 0.25rem -0.5rem; content: "12px"; background: url(x-2px.svg); }',
		'@media (max-width: 37.5em) { .b { border: 0.0625rem solid; width: calc(100% - 2rem); } }'
	].join('\n')
);
// A container query's em is the container's font size: a 13 px container moved
// its breakpoints, and a table of the layout editor left a 320 px screen
// (2026-12-22). Its rem is the root's.
assert.equal(
	convertSheet('@container pane (min-width: 640px) { .a { top: 8px; } }').css,
	'@container pane (min-width: 40rem) { .a { top: 0.5rem; } }'
);
// Idempotent: a converted sheet has nothing left to convert.
assert.equal(convertSheet(css).count, 0);
// A root font size makes rem something else than 16 px: refused.
assert.throws(
	() => convertSheet('html { font-size: 14px; } .a { top: 1px; }'),
	/root sets its font size/
);
// In a selector list too: `html, body { font-size: 13px }` made the root
// 13 px on five app windows and shrank every rem of the pages sharing them.
assert.throws(() => convertSheet('html,\nbody { font-size: 13px; }'), /root sets its font size/);
assert.throws(
	() => convertSheet(':root, .x { font: 12px sans-serif; }'),
	/root sets its font size/
);
assert.doesNotThrow(() => convertSheet('html { font-family: serif; }'));
assert.doesNotThrow(() => convertSheet('html, body { margin: 0; } body { font-size: 13px; }'));

// The app windows are written in rem against the browser's root size: a sheet
// that sizes the root, even inside a selector list, scales every window that
// links it (five did, through error_dialog/style.css, until 2026-12-22).
const UI = shared('ui');
const generated = new Set(allOutputs());
const sheets = fs
	.readdirSync(UI, { recursive: true })
	.filter((rel) => rel.endsWith('.css') && !/(^|[\\/])(vendor|fonts|_generated)[\\/]/.test(rel))
	.map((rel) => path.join(UI, rel))
	.filter(
		(abs) => !generated.has(path.relative(repoPaths.REPO_ROOT, abs).split(path.sep).join('/'))
	);
assert.ok(sheets.length >= 20, `only ${sheets.length} app window stylesheet(s) found`);
for (const abs of sheets)
	assert.doesNotThrow(
		() => convertSheet(fs.readFileSync(abs, 'utf8')),
		`${path.relative(UI, abs)} sizes the root, so its rem lengths are not what they read`
	);

console.log('[OK] css-px-to-rem converts declarations to rem and queries to em at the 16 px root');
