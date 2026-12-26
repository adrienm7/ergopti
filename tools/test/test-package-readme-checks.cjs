// tools/test/test-package-readme-checks.cjs

/**
 * ==============================================================================
 * MODULE: Checks Of A Published README
 * DESCRIPTION:
 * The example a published README holds and the links it gives, on planted
 * packages: every form of dead link, and the live ones beside them. The gate
 * that packs the real packages only ever sees good READMEs, so a refusal that
 * stopped firing would show here alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { MARKER, readExample } = require('../lib/modules/package-example.cjs');
const Links = require('../lib/modules/package-links.cjs');

// ==============================
// ======= 1/ The example =======
// ==============================

const CODE = '```js\nrun();\nagain();\n```\n';
const OUTPUT = '```text\n1\n2\n```\n';
assert.deepEqual(readExample(`# A\n${MARKER}\n\n${CODE}\nIt prints:\n\n${OUTPUT}\nMore.`), {
	code: 'run();\nagain();\n',
	output: '1\n2\n'
});
assert.deepEqual(
	readExample(`${MARKER}${CODE}${OUTPUT}${CODE}${'```text\nother\n```'}`),
	{ code: 'run();\nagain();\n', output: '1\n2\n' },
	'the first two blocks are the example'
);
for (const [count, readme] of [
	[0, `${CODE}${OUTPUT}`],
	[2, `${MARKER}\n${CODE}${OUTPUT}${MARKER}`]
])
	assert.throws(() => readExample(readme), {
		message: `a published README has one ${MARKER} marker, found ${count}`
	});
for (const after of [CODE, OUTPUT, `Text first.\n${CODE}${OUTPUT}`, `${OUTPUT}${CODE}`])
	assert.throws(() => readExample(`${MARKER}\n${after}`), {
		message: `${MARKER} is followed by a js block, then by a text block with its output`
	});

// ==============================
// ======= 2/ The links =======
// ==============================

const { REPOSITORY_PAGE: REPO, SITE } = Links;
assert.match(REPO, /^https:\/\/github\.com\/[^/]+\/[^/]+$/);
assert.match(SITE, /^https:\/\/[a-z.]+$/);
const SLUG = new URL(REPO).pathname;
const RAW = `https://raw.githubusercontent.com${SLUG}`;

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-readme-links-'));
const dir = path.join(root, 'modules', 'one');
/** The dead links of a planted package. */
function dead(
	readme,
	pkg = {},
	isPage = (address) => ['/', '/learn', '/learn/deep'].includes(address)
) {
	fs.writeFileSync(path.join(dir, 'README.md'), readme);
	fs.writeFileSync(path.join(dir, 'package.json'), JSON.stringify(pkg));
	return Links.deadLinks(dir, { isPage, root });
}
try {
	fs.mkdirSync(path.join(dir, 'guide'), { recursive: true });
	fs.writeFileSync(path.join(dir, 'guide', 'a b.md'), '');
	const LIVE = [
		'guide',
		'guide/a%20b.md',
		'guide/a%20b.md#part',
		'#part',
		'mailto:a@example.org',
		'https://example.org/nothing',
		SITE,
		`${SITE}/`,
		`${SITE}/learn`,
		`${SITE}/learn/`,
		`${SITE}/learn/deep/`,
		`https://example.org${SLUG}/main/none`,
		`${SITE}/learn#part`,
		REPO,
		`${REPO}/`,
		`${REPO}/issues`,
		`${REPO}/tree/main/modules/one`,
		`${REPO}/blob/main/modules/one/guide/a%20b.md`,
		`${REPO}-other/blob/main/none`,
		'https://github.com/other/project/blob/main/none',
		`${RAW}/main/modules/one/README.md`,
		'https://raw.githubusercontent.com/other/project/main/none'
	];
	for (const link of LIVE) assert.deepEqual(dead(`[a](${link})`), [], `${link} is live`);
	const DEAD = {
		'guide/none.md': 'no such file',
		'none.md#part': 'no such file',
		'guide/a:b.md': 'no such file',
		[`${REPO}/x/blob/main/modules/one`]: 'no such file of the repository on main',
		[`${RAW}/x/main/modules/one`]: 'no such file of the repository on main',
		[`${SITE}/none`]: 'no such page of the site',
		[`${SITE}/learn/none/`]: 'no such page of the site',
		[`${REPO}/wiki`]: 'no such file of the repository on main',
		[`${REPO}/blob/main/none.md`]: 'no such file of the repository on main',
		[`${REPO}/blob/dev/modules/one`]: 'no such file of the repository on main',
		[`${REPO}/raw/main/modules/one`]: 'no such file of the repository on main',
		[`${RAW}/main/none.md`]: 'no such file of the repository on main',
		[`${RAW}/dev/modules/one`]: 'no such file of the repository on main',
		[RAW]: 'no such file of the repository on main',
		[`${RAW}/issues`]: 'no such file of the repository on main'
	};
	for (const [link, reason] of Object.entries(DEAD))
		assert.deepEqual(dead(`[a](${link})`), [`${link}: ${reason}`]);

	assert.deepEqual(
		dead(
			'[a](one) ![b](two)\n\n```js\n[c](three)\n```\n`[d](four)` [e](five)\n```\nx\n```\n[f](six) [g]: seven'
		),
		['one', 'two', 'five', 'six'].map((link) => `${link}: no such file`),
		'every link outside code, in order'
	);
	for (const [readme, links] of [
		['```\na ``` b\n[x](one)\n```\n[y](two)', ['two']],
		['```\na ```\n[x](one)\n```\n[y](two)', ['two']],
		['a ```\n[x](one)\n```\n[y](two)\n```', ['one']],
		['```\n[x](one)\n```b\n[y](two)\n```', []]
	])
		assert.deepEqual(
			dead(readme),
			links.map((link) => `${link}: no such file`),
			'only whole lines open and close a block'
		);
	assert.deepEqual(dead('[a]`b`(none)'), [], 'code between two parts joins no link');
	assert.deepEqual(dead('No link.', { homepage: `${SITE}/none`, bugs: `${REPO}/none` }), [
		`${SITE}/none: no such page of the site`,
		`${REPO}/none: no such file of the repository on main`
	]);
	assert.deepEqual(dead('No link.', { homepage: `${SITE}/learn`, bugs: `${REPO}/issues` }), []);

	// Without a context, the real site and the real checkout answer.
	fs.writeFileSync(
		path.join(dir, 'README.md'),
		`[a](${SITE}/) [b](${SITE}/no-such-page) [c](${REPO}/blob/main/README.md) [d](${REPO}/blob/main/none)`
	);
	fs.writeFileSync(path.join(dir, 'package.json'), '{}');
	assert.deepEqual(Links.deadLinks(dir), [
		`${SITE}/no-such-page: no such page of the site`,
		`${REPO}/blob/main/none: no such file of the repository on main`
	]);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
assert.equal(Links.isSitePage('/'), true);
assert.equal(Links.isSitePage('/404'), true, 'a page without a language');
assert.equal(
	Links.isSitePage(`/${require('#products').name('app', 'slug')}/text-expansion/entries.json`),
	false,
	'a folder that serves data is no page'
);
assert.equal(Links.isSitePage('/no-such-page'), false);

console.log('published README checks: ok');
