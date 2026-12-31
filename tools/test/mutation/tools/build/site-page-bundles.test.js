// tools/test/mutation/tools/build/site-page-bundles.test.js

/**
 * ==============================================================================
 * MODULE: Published Page Bundles Tests
 * DESCRIPTION:
 * The files a Lab page of the site names in place of its many small ones, on
 * pages of the test's own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadBuildTool } from './lib/load-build-tool.cjs';

const { BUNDLE_MAX_BYTES, bundlePage, pageBundles } = loadBuildTool(
	'site/site-page-bundles.cjs',
	{}
).exports;
const script = (file, defer = '') => `<script${defer} src="${file}"></script>`;
const sheet = (file) => `<link rel="stylesheet" href="${file}" />`;
/** A page joined, on the text of its files. */
const join = (html, texts) => {
	const { html: page, files } = bundlePage('p', html, (file) => texts[file]);
	return [page, Object.fromEntries(files)];
};

test('scripts that follow one another become one, whole and in order', () => {
	const html = `<p></p>\n${script('a.js')}\n\t${script('b.js')}\n<b></b>`;
	assert.deepEqual(join(html, { 'a.js': 'a = $&', 'b.js': '(b)' }), [
		`<p></p>\n${script('_bundles/p_1.js')}\n<b></b>`,
		{ '_bundles/p_1.js': 'a = $&\n;\n(b)' }
	]);
});

test('a page of one script and one sheet stays as it is', () => {
	const html = `${sheet('a.css')}${script('a.js')}`;
	assert.deepEqual(join(html, { 'a.js': 'a', 'a.css': 'a' }), [html, {}]);
});

test('a script alone by its text parts those around it', () => {
	const alone = [
		'x(document.currentScript)',
		"'use strict'; x",
		'"use strict"; x',
		"// one\n/* two\n */ // three\n'use strict'"
	];
	for (const text of alone) {
		const html = ['a', 'b', 'c', 'd', 'e'].map((id) => script(`${id}.js`)).join('');
		const [page] = join(html, { 'a.js': 'a', 'b.js': 'b', 'c.js': text, 'd.js': 'd', 'e.js': 'e' });
		const kept = [script('_bundles/p_1.js'), script('c.js'), script('_bundles/p_2.js')];
		assert.equal(page, kept.join(''), text);
	}
	for (const text of ["f(); 'use strict'", "(function () { 'use strict'; })()", 'currentScripts'])
		assert.equal(
			join(script('a.js') + script('b.js'), { 'a.js': 'a', 'b.js': text })[0],
			script('_bundles/p_1.js'),
			text
		);
});

test('markup or another way to load between two scripts keeps them apart', () => {
	const texts = { 'a.js': 'a', 'b.js': 'b' };
	for (const html of [
		`${script('a.js')}<i></i>${script('b.js')}`,
		`${script('a.js')}${script('b.js', ' defer')}`
	])
		assert.deepEqual(join(html, texts), [html, {}]);
	const late = script('a.js', ' defer') + script('b.js', ' defer');
	assert.equal(join(late, texts)[0], script('_bundles/p_1.js', ' defer'));
});

test('a bundle holds its limit and no more', () => {
	const html = ['a', 'b', 'c', 'd'].map((id) => script(`${id}.js`)).join('');
	const texts = {
		'a.js': 'a',
		'b.js': 'b'.repeat(BUNDLE_MAX_BYTES - 1),
		'c.js': 'c',
		'd.js': 'd'.repeat(BUNDLE_MAX_BYTES - 1)
	};
	assert.equal(join(html, texts)[0], script('_bundles/p_1.js') + script('_bundles/p_2.js'));
	texts['b.js'] += 'b';
	assert.equal(
		join(html, texts)[0],
		`${script('a.js')}${script('b.js')}${script('_bundles/p_1.js')}`
	);
	assert.equal(BUNDLE_MAX_BYTES, 400_000);
});

test('the sheets become one at the place of the first', () => {
	const html = `<head>${sheet('a.css')}<i></i>${sheet('b.css')}</head>`;
	const inline = "b{background:url( 'data:,x')}c{fill:url(#d)}";
	assert.deepEqual(join(html, { 'a.css': 'a{}', 'b.css': inline }), [
		`<head>${sheet('_bundles/p.css')}<i></i></head>`,
		{ '_bundles/p.css': `a{}\n${inline}` }
	]);
	for (const text of ['@import "x";', 'b{background:url(x.png)}', "b{background:url('x.png')}"])
		assert.throws(() => join(html, { 'a.css': 'a{}', 'b.css': text }), {
			message: 'site-page-bundles: p: b.css names another file'
		});
});

test('each page is read and written in the shared tree', () => {
	const tree = {
		'ui/p/index.html': script('a.js') + script('../lib/b.js'),
		'ui/p/a.js': 'a',
		'ui/lib/b.js': 'b',
		'ui/q/index.html': '<p></p>'
	};
	assert.deepEqual(Object.fromEntries(pageBundles(['p', 'q'], (file) => tree[file])), {
		'ui/p/index.html': script('_bundles/p_1.js'),
		'ui/p/_bundles/p_1.js': 'a\n;\nb',
		'ui/q/index.html': '<p></p>'
	});
});
