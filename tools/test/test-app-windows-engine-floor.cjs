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
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { gitPaths } = require('../lib/git-paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { scanEngineFloor } = require('../lib/quality/engine-floor.cjs');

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

const ui = repoPaths.rel('ergoptia.shared', 'ui');
const files = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z', `${ui}/*.js`]).filter(
	(file) => !file.includes('/vendor/')
);
assert.ok(files.length > 100, `only ${files.length} app window script(s) found`);

const failures = files.flatMap((file) =>
	scanEngineFloor(fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8')).map(
		({ line, name, since }) => `${file}:${line}: ${name} needs ${since}`
	)
);
assert.deepEqual(failures, [], 'a page would break on the oldest supported WebView');
console.log(`[OK] ${files.length} app window scripts run on the oldest supported WebView.`);
