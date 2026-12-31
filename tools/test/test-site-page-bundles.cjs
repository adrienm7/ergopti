// tools/test/test-site-page-bundles.cjs

/**
 * ==============================================================================
 * TEST: Bundles of the Published Lab Pages
 * DESCRIPTION:
 * On the site a Lab page names a few files that hold its many small ones
 * (site-page-bundles.cjs), and the registry's index holds its layouts
 * (site-registry-index.cjs). A file lost, moved past another or changed by its
 * neighbors would break the published page only, where no page test runs.
 *
 * WHAT IT PROVES:
 * 1. every script of every Lab page is still loaded once and in the same order,
 *    whole, in a bundle or alone, and its style sheets are one;
 * 2. a script that asks for its own address, or that is strict from its first
 *    statement, stays alone; other markup between two scripts parts them;
 * 3. a bundle stops growing at its limit, and a style sheet that names another
 *    file is refused;
 * 4. a page asks for fewer files than the budget leaves it;
 * 5. the index gives each layout the text of its file, and keeps the rest.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path').posix;
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { abs } = require('../lib/repo-paths.cjs');
const { LAB_PAGES } = require('../build/site/site-locale-packs.cjs');
const {
	BUNDLE_MAX_BYTES,
	bundlePage,
	pageBundles
} = require('../build/site/site-page-bundles.cjs');
const { registryIndex, withTexts } = require('../build/site/site-registry-index.cjs');

// The largest page names 59 scripts and 11 sheets in the repository, and the
// limit of a whole page is 60 requests: its frame, strings and data need the rest.
const PAGE_FILES_MAX = 25;

const read = (file) => fs.readFileSync(shared(file), 'utf8');
const named = (html) => Array.from(html.matchAll(/ src="([^"]+)"/g), (match) => match[1]);
const sheets = (html) => Array.from(html.matchAll(/<link [^>]*href="([^"]+)"/g), (m) => m[1]);

/** A page of made-up files, joined. */
function joined(html, texts) {
	const { html: page, files } = bundlePage('p', html, (file) => texts[file]);
	return { page, files, scripts: named(page) };
}
const tag = (file, defer = '') => `<script${defer} src="${file}"></script>\n`;

// 1. and 4. The real pages.
const out = pageBundles(LAB_PAGES, read);
for (const name of LAB_PAGES) {
	const folder = `ui/${name}`;
	const before = read(`${folder}/index.html`);
	const after = out.get(`${folder}/index.html`);
	const text = (file) => out.get(path.join(folder, file)) ?? read(path.join(folder, file));
	let all = named(after).map(text).join('\n;\n');
	for (const file of named(before)) {
		const own = text(file);
		const at = all.indexOf(own);
		assert.ok(at >= 0, `${name}: ${file} is lost, or before the one it followed`);
		all = all.slice(at + own.length);
	}
	assert.equal(sheets(after).length, 1, name);
	assert.equal(text(sheets(after)[0]), sheets(before).map(text).join('\n'), name);
	const asked = named(after).length + sheets(after).length;
	assert.ok(asked <= PAGE_FILES_MAX, `${name} asks for ${asked} files`);
}

// 2. What stays alone, and what parts two bundles.
const texts = {
	'a.js': 'var a = 1',
	'b.js': '(function () { b = a + 1; })()',
	'c.js': 'var c = document.currentScript;',
	'd.js': "// first\n/* then */ 'use strict'; var d;",
	'e.js': 'var e;',
	'f.js': 'var f;'
};
const page = ['a', 'b', 'c', 'd', 'e', 'f'].map((id) => tag(`${id}.js`)).join('');
const first = joined(page, texts);
assert.deepEqual(first.scripts, ['_bundles/p_1.js', 'c.js', 'd.js', '_bundles/p_2.js']);
assert.equal(first.files.get('_bundles/p_1.js'), `${texts['a.js']}\n;\n${texts['b.js']}`);
const context = vm.createContext({});
vm.runInContext(first.files.get('_bundles/p_1.js'), context);
assert.equal(context.b, 2, 'a file that ends without its semicolon does not run into the next');
const parted = `${tag('a.js')}<p></p>${tag('b.js')}${tag('e.js', ' defer')}${tag('f.js', ' defer')}`;
const second = joined(parted, texts);
assert.deepEqual(second.scripts, ['a.js', 'b.js', '_bundles/p_1.js']);
assert.match(second.page, /<script defer src="_bundles\/p_1\.js">/);
assert.ok(second.page.includes('<p></p>'));

// 3. The limit, and the sheets.
const half = `/*${'x'.repeat(BUNDLE_MAX_BYTES / 2 - 4)}*/`;
const large = { 'a.js': half, 'b.js': half, 'e.js': 'var e;' };
assert.deepEqual(
	joined(['a.js', 'b.js', 'e.js'].map((file) => tag(file)).join(''), large).scripts,
	['_bundles/p_1.js', 'e.js']
);
const links = '<link rel="stylesheet" href="a.css" />\n<link rel="stylesheet" href="b.css" />';
const kept = joined(links, { 'a.css': 'a{}', 'b.css': "b{background:url('data:,')}" });
assert.deepEqual(sheets(kept.page), ['_bundles/p.css']);
for (const text of ['@import "x.css";', 'b{background:url(x.png)}'])
	assert.throws(() => joined(links, { 'a.css': 'a{}', 'b.css': text }), /b\.css names another/);

// 5. The registry's index.
const index = JSON.parse(registryIndex().text);
const source = JSON.parse(fs.readFileSync(abs('layouts.registry', 'index.json'), 'utf8'));
assert.equal(index.layouts.length, source.layouts.length);
index.layouts.forEach(({ text, ...entry }, at) => {
	assert.deepEqual(entry, source.layouts[at]);
	assert.equal(text, fs.readFileSync(abs('layouts.registry', entry.file), 'utf8'));
});
assert.throws(() => withTexts({ layouts: [] }, String), /lists no layout/);

console.log(`test-site-page-bundles: ${LAB_PAGES.length} pages, ${index.layouts.length} layouts.`);
