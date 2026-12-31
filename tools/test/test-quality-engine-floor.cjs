// tools/test/test-quality-engine-floor.cjs

/**
 * ==============================================================================
 * MODULE: Engine Floor Scan
 * DESCRIPTION:
 * What the scan of the app's windows reports as newer than the oldest WebView
 * the app runs in, and on which line. Each late call, method, flag and pattern
 * has a near twin that every WebView has and that must stay silent: a scan that
 * reports it would be switched off, one that misses it ships a blank window.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { scanEngineFloor, scanPage, scanSheet } = require('../lib/quality/engine-floor.cjs');
const { isAppWindowFile } = require('../lib/quality/app-window-files.cjs');
const { mountList } = require('../build/mounts/build-module-mounts.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

/** What a script reports, each as « line name ». */
const names = (source) => scanEngineFloor(source).map((late) => `${late.line} ${late.name}`);

// ===========================
// ======= 1/ Scripts =======
// ===========================

const LATE = {
	'Object.hasOwn(a, b);': ['1 Object.hasOwn'],
	'Object.groupBy(a, b);': ['1 Object.groupBy'],
	'Map.groupBy(a, b);': ['1 Map.groupBy'],
	'Array.fromAsync(a);': ['1 Array.fromAsync'],
	'Promise.withResolvers();': ['1 Promise.withResolvers'],
	'AbortSignal.timeout(1);': ['1 AbortSignal.timeout'],
	'AbortSignal.any([]);': ['1 AbortSignal.any'],
	'crypto.randomUUID();': ['1 crypto.randomUUID'],
	'\nstructuredClone(a);': ['2 structuredClone'],
	'a.at(-1);': ['1 .at()'],
	'a?.at(-1);': ['1 .at()'],
	'a.b.findLast(c);': ['1 .findLast()'],
	'a.findLastIndex(c);': ['1 .findLastIndex()'],
	'a.toReversed();': ['1 .toReversed()'],
	'f().toSorted();': ['1 .toSorted()'],
	'a.toSpliced(1);': ['1 .toSpliced()'],
	'a.showPopover();': ['1 .showPopover()'],
	'a.hidePopover();': ['1 .hidePopover()'],
	'a.togglePopover();': ['1 .togglePopover()'],
	'x = /(?<=a)b/;': ['1 regular expression lookbehind'],
	'x = /(?<!a)b/;': ['1 regular expression lookbehind'],
	'x = /a/d;': ['1 regular expression flag d'],
	'x = /a/v;': ['1 regular expression flag v'],
	'x = /(?<!a)b/gd;': ['1 regular expression lookbehind', '1 regular expression flag d'],
	'import a from "b";\nfunction f() {\n\treturn [1, () => a.at(0)];\n}': ['3 .at()'],
	'a.at(0);\nb.at(1);': ['1 .at()', '2 .at()'],
	'let a; let a; a.at(0);': ['1 .at()']
};
for (const [source, expected] of Object.entries(LATE))
	assert.deepEqual(names(source), expected, source);
const EVERYWHERE = [
	'hasOwn(a, b);',
	'other.hasOwn(a);',
	'a.Object.hasOwn(b);',
	'a.structuredClone(b);',
	'structuredClone;',
	'at(1);',
	'a.at;',
	'a[at](1);',
	'a["at"](1);',
	'a.toString();',
	'toString();',
	'Object.assign(a);',
	'x = /(?<name>a)(?=b)(?!c)/gimsuy;',
	'(function () {})();',
	'const [, b] = a;'
];
for (const source of EVERYWHERE) assert.deepEqual(names(source), [], source);
for (const source of Object.keys(LATE))
	for (const late of scanEngineFloor(source))
		assert.match(late.since, /^Chromium \d+, Safari \d+(\.\d+)?$/, `${late.name} says since when`);

// ===========================
// ======= 2/ Pages =======
// ===========================

const onPage = (html) => scanPage(html).map((late) => `${late.line} ${late.name}`);
const PAGES = {
	'<p>\n<script>\na.at(0);\n</script>': ['3 .at()'],
	'\n<script>a.at(0);</script>': ['2 .at()'],
	'<script>a.at(0);</script>\n<SCRIPT>\nb.toSorted();</script>': ['1 .at()', '3 .toSorted()'],
	'<script type="module">a.at(0);</script>': ['1 .at()'],
	'<script type="text/javascript">a.at(0);</script>': ['1 .at()'],
	'<script nonce="n">a.at(0);</script>': ['1 .at()'],
	'<script src="a.js">a.at(0);</script>': [],
	'<script defer src="a.js"></script><script>a.at(0);</script>': ['1 .at()'],
	'<script type="application/json">{ "a": 1 }</script>': [],
	'<script id="x" type="text/template"><p></script>': [],
	'<!--\n<script>a.at(0);</script>\n-->\n<script>b.at(0);</script>': ['4 .at()'],
	'<!-- a --><script>a.at(0);</script><!-- b -->': ['1 .at()'],
	'<scripts>a.at(0);</scripts>': [],
	'<p>a.at(0);</p>': []
};
for (const [html, expected] of Object.entries(PAGES))
	assert.deepEqual(onPage(html), expected, html);
assert.deepEqual(scanPage('<script>a.at(0);</script>'), scanEngineFloor('a.at(0);'));

// ===========================
// ======= 3/ Stylesheets =======
// ===========================

assert.deepEqual(
	scanSheet('@layer a;\n@media print {\n\t@layer b { c { d: e } }\n}\n@layers x;').map((late) => [
		late.line,
		late.name
	]),
	[
		[1, '@layer'],
		[3, '@layer']
	]
);
assert.deepEqual(scanSheet('@layer a;')[0].since, 'Chromium 99, Safari 15.4');
assert.deepEqual(scanSheet('a { b: c }'), []);

// ===============================
// ======= 4/ Which files =======
// ===============================

const SHARED_PAGES = repoPaths.rel('ergoptia.shared', 'ui');
assert.equal(isAppWindowFile(SHARED_PAGES), true);
assert.equal(isAppWindowFile(`${SHARED_PAGES}/deep/page.html`), true);
assert.equal(isAppWindowFile(`${SHARED_PAGES}x/page.html`), false);
assert.equal(isAppWindowFile(repoPaths.rel('ergoptia.shared', 'core/a.js')), false);
assert.equal(isAppWindowFile('README.md'), false);
const mounts = mountList();
const mounted = mounts.filter(({ to }) => `${to}/`.startsWith(`${SHARED_PAGES}/`));
const elsewhere = mounts.filter(({ to }) => !`${to}/`.startsWith(`${SHARED_PAGES}/`));
assert.ok(mounted.length > 0 && elsewhere.length > 0, 'the mounts were not read');
const pageSources = mounted.flatMap(({ from }) => from);
for (const from of pageSources) assert.equal(isAppWindowFile(`${from}/a.js`), true, from);
for (const from of elsewhere.flatMap((mount) => mount.from))
	if (!pageSources.some((page) => `${from}/`.startsWith(`${page}/`)))
		assert.equal(isAppWindowFile(from), false, `${from} is no page of the app`);

console.log('engine floor: ok');
