// tools/test/tools-codegen/m-s/second-launch.test.cjs

/**
 * ==============================================================================
 * MODULE: Second Launch Generator Behaviour
 * DESCRIPTION:
 * A refused second copy must speak the user's language and recognise every name
 * a running copy may carry, so an incomplete or multi-line translation must stop
 * the build. The generator writes on load, so it runs as a copy in a temp tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { makeTree } = require('../helpers/script-tree-theme.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/app/codegen-second-launch.cjs`;
const LOCALES = repoPaths.rel('i18n', 'data', 'locales');
const ORDER = repoPaths.rel('i18n', 'data', 'locale_order.json');
const OUTPUT = repoPaths.rel('ergoptia.windows', '_generated', 'second_launch.ahk');

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

const PRODUCTS = {
	schema: 1,
	text_placeholders: { app: 'app.display' },
	products: {
		app: {
			current: { display: 'New', slug: 'new', file_stem: 'NewApp' },
			former: [
				{ display: 'Old', file_stem: 'OldApp' },
				{ display: 'FolderName', file_stem: 'FolderStem', folder_only: true },
				{ display: 'New', file_stem: 'Oldest' }
			]
		}
	}
};

const EN = {
	'second_launch.running': '{@app} is "`already; running',
	'second_launch.denied': 'Denied',
	'other.key': 'ignored'
};
const FR = { 'second_launch.denied': 'Refusé', 'second_launch.running': 'En cours' };

function project(t, locales = { en: EN, fr: FR }, order = ['fr', 'en']) {
	const files = { [ORDER]: { order }, 'manifest/products.json': PRODUCTS };
	// The generator writes beside the other generated AHK files, a folder that exists.
	files[`${path.posix.dirname(OUTPUT)}/.keep`] = '';
	for (const [code, strings] of Object.entries(locales)) files[`${LOCALES}/${code}.json`] = strings;
	return makeTree(t, {
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/product/products.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files
	});
}

// =================================
// =================================
// ======= 2/ Output ===============
// =================================
// =================================

test('every locale gets its escaped, placeholder-filled sentences in order', (t) => {
	const tree = project(t);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /\[OK\] .*second_launch\.ahk \(2 locale\(s\)\)/);
	const ahk = tree.read(OUTPUT);
	assert.ok(ahk.startsWith('\ufeff; _generated/second_launch.ahk\n'));
	assert.ok(
		ahk.includes(
			'\tstatic Messages := Map(\n' +
				'\t\t"fr", Map(\n\t\t\t"denied", "Refusé",\n\t\t\t"running", "En cours"),\n' +
				'\t\t"en", Map(\n\t\t\t"denied", "Denied",\n' +
				'\t\t\t"running", "New is `"``already`; running"))\n'
		),
		ahk
	);
	assert.ok(
		ahk.includes(
			'class SecondLaunchText {\n\tstatic REASON_DENIED := "denied"\n' +
				'\tstatic REASON_RUNNING := "running"\n}\n'
		),
		ahk
	);
	assert.ok(ahk.includes('return Messages[Messages.Has(Code) ? Code : "en"][Name]'), ahk);
});

test('product names and entry scripts run newest first, once, without folder aliases', (t) => {
	const tree = project(t);
	assert.equal(tree.run(SCRIPT).status, 0);
	const ahk = tree.read(OUTPUT);
	assert.ok(ahk.includes('SecondLaunchProductNames() {\n\treturn ["New", "Old"]\n}'), ahk);
	assert.ok(
		ahk.includes(
			'SecondLaunchEntryScripts() {\n\treturn ["NewApp.ahk", "OldApp.ahk", "Oldest.ahk"]\n}'
		),
		ahk
	);
});

// =================================
// =================================
// ======= 3/ Refusals =============
// =================================
// =================================

test('an incomplete or malformed translation stops before anything is written', (t) => {
	const bad = (value) => ({ en: EN, fr: { ...FR, 'second_launch.denied': value } });
	const line = /fr\.json second_launch\.denied: expected one non-empty line/;
	const differ = /fr\.json: its second_launch\.\* keys differ from en\.json/;
	const cases = [
		[bad(''), line],
		[bad(3), line],
		[bad('a\nb'), line],
		[bad('a\rb'), line],
		[bad('left {name}'), line],
		[bad('brace }'), line],
		[{ en: EN, fr: { 'second_launch.denied': 'x' } }, differ],
		[{ en: EN, fr: { ...FR, 'second_launch.extra': 'x' } }, differ],
		[{ en: { 'other.key': 'x' }, fr: FR }, /en\.json has no second_launch\. message/]
	];
	for (const [locales, message] of cases) {
		const tree = project(t, locales);
		const run = tree.run(SCRIPT);
		assert.notEqual(run.status, 0, String(message));
		assert.match(run.stderr, message);
		assert.equal(tree.exists(OUTPUT), false);
	}
});
