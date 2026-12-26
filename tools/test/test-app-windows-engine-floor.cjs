// tools/test/test-app-windows-engine-floor.cjs

/**
 * ==============================================================================
 * TEST: App Windows Run On The Oldest Supported WebView
 * DESCRIPTION:
 * Every script an app window loads only calls what the declared floors have
 * (WebView2 87, macOS 11's WebKit, WebKitGTK 2.32). On 2026-12-22 both
 * dashboards, the hotstring editor and the action picker called
 * Object.hasOwn, which Chromium 87 to 92 and Safari before 15.4 lack, and the
 * trainer's drills held a lookbehind no Safari before 16.4 can read, which
 * refuses the whole file. The list of late functions is engine-floor.cjs.
 *
 * The scripts written in the pages themselves are read too, and no stylesheet
 * may use @layer: those engines drop the block with every rule in it, and the
 * hotstring editor, wholly layered, showed without its look. Other late CSS
 * loses one declaration, which the page survives.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { isAppWindowFile } = require('../lib/quality/app-window-files.cjs');
const { scanEngineFloor, scanPage, scanSheet } = require('../lib/quality/engine-floor.cjs');

// The scanner sees each kind, and only in code.
const names = (source) => scanEngineFloor(source).map(({ name }) => name);
assert.deepEqual(names('if (Object.hasOwn(a, b)) structuredClone(a);'), [
	'Object.hasOwn',
	'structuredClone'
]);
assert.deepEqual(names('rows.at(-1); rows?.findLast(f);'), ['.at()', '.findLast()']);
assert.deepEqual(names('text.split(/(?<=[.!?])\\s+/u); /(?<year>\\d+)/.test(a);'), [
	'regular expression lookbehind'
]);
assert.deepEqual(names('// Object.hasOwn(a, b)\nconst s = "rows.at(-1)"; own.hasOwn(a);'), []);

assert.deepEqual(
	scanPage('<p>\n<script src="a.js"></script>\n<script>\nObject.hasOwn(a, b);\n</script>'),
	[{ line: 4, name: 'Object.hasOwn', since: 'Chromium 93, Safari 15.4' }]
);
assert.deepEqual(
	scanSheet('/* @layer a; */\n.a { top: 0; }\n@media print {\n@layer a { .b { top: 0; } } }'),
	[{ line: 4, name: '@layer', since: 'Chromium 99, Safari 15.4' }]
);

const SCANNERS = { '.js': scanEngineFloor, '.html': scanPage, '.css': scanSheet };
const files = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z', '*.js', '*.html', '*.css']).filter(
	(file) => isAppWindowFile(file) && !file.includes('/vendor/')
);
for (const [extension, least] of [
	['.js', 100],
	['.html', 25],
	['.css', 25]
]) {
	const found = files.filter((file) => file.endsWith(extension)).length;
	assert.ok(found >= least, `only ${found} app window ${extension} file(s) found`);
}

const failures = files.flatMap((file) =>
	SCANNERS[path.extname(file)](fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8')).map(
		({ line, name, since }) => `${file}:${line}: ${name} needs ${since}`
	)
);
assert.deepEqual(failures, [], 'a page would break on the oldest supported WebView');
console.log(`[OK] ${files.length} app window files run on the oldest supported WebView.`);
