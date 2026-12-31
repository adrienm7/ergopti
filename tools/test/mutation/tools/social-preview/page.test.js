// tools/test/mutation/tools/social-preview/page.test.js

/**
 * ==============================================================================
 * MODULE: Social Preview Page Mutation Suite
 * DESCRIPTION:
 * Builds the page over fake layout, fonts, logo and style, and pins it: its
 * parts spelled out, the whole by digest.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import path from 'node:path';
import test from 'node:test';

import products from '../../../../lib/product/products.cjs';
import paths from '../../../../lib/repo-paths.cjs';
import { SOURCES, digest, everyKey, fakeFiles, fakeKeyviz, source } from './lib/fakes.js';

fakeKeyviz();
const { SIZE, pageHtml, sourceDigest } = source('page.cjs');
const content = source('content.cjs');

const FILES = {
	'InterVariable.woff2': 'upright',
	'InterVariable-Italic.woff2': 'italic',
	'logo_simple.svg': 'logo',
	'preview.css': 'body{}',
	'.keylayout': '<layout/>'
};
const base64 = (text) => Buffer.from(text).toString('base64');

/** The page over the fake files. */
async function build(t) {
	const seen = fakeFiles(t, FILES);
	globalThis.fakeKeys = everyKey;
	t.after(() => delete globalThis.fakeKeys);
	return { html: await pageHtml(), seen };
}

test('the size and the digest of a page', () => {
	assert.deepEqual(SIZE, { width: 1280, height: 640 });
	assert.equal(sourceDigest('é'), createHash('sha256').update('é').digest('hex'));
});

test('the page holds its fonts, logo, style and variables', async (t) => {
	const { html, seen } = await build(t);
	assert.ok(seen.includes(path.join(SOURCES, 'preview.css')));
	assert.ok(seen.includes(paths.abs('site.assets', 'img', 'logo', 'logo_simple.svg')));
	const face = (style, data) =>
		`@font-face{font-family:'Inter Variable';font-style:${style};font-weight:100 900;src:url(data:font/woff2;base64,${base64(data)}) format('woff2')}`;
	assert.ok(
		html.startsWith(
			`<!doctype html><html lang="en"><head><meta charset="utf-8"><title>${content.BRAND}</title><style>${face('normal', 'upright')}${face('italic', 'italic')}:root{--night:#07060f;--panel:#0a0912;`
		)
	);
	assert.ok(
		html.includes(
			'--other-bar:#8d91a8;--glow:linear-gradient(90deg,#ff1f3d 10%,#ff2c6e 40%,#ff6fae 52%,#4fb4ff 58%,#2f9bff 100%);--magic-glow:linear-gradient(90deg,transparent 55%,#1e9bff 59%)}\nbody{}</style></head><body><main class="preview"><div class="stage">'
		)
	);
	assert.ok(
		html.includes(`<img class="logo" src="data:image/svg+xml;base64,${base64('logo')}" alt="">`)
	);
	assert.ok(html.endsWith('</div></main></body></html>'));
});

test('the title, the footer, the cards and their examples', async (t) => {
	const { html } = await build(t);
	const words = 'Type like <span class="magic">magic</span><span class="dot">.</span>';
	const glows = ['far', 'near', 'magic', 'dot-far', 'dot-near']
		.map((name) => `<div class="glow glow-${name}" aria-hidden="true">${words}</div>`)
		.join('');
	assert.ok(html.includes(`<div class="title">${glows}<h1>${words}</h1></div>`));
	assert.ok(
		html.includes(
			'<p class="footer"><span><b>Free, open source, no telemetry</b></span><i></i><span>Windows</span><i></i><span>macOS</span><i></i><span>Linux</span><i></i><span><b class="address">ergopti.fr</b></span></p>'
		)
	);
	assert.ok(html.includes('<p class="promise">French <em>&amp;</em> English layout</p>'));
	assert.ok(html.includes('<h3>Design &amp; learn</h3>'));
	assert.ok(html.includes('<span>Create <em>&amp;</em> modify</span>'));
	assert.ok(html.includes(`<span>${products.name('app', 'display')}</span></h2>`));
	// The wrong letters of « recieve » are the fourth and the fifth
	assert.ok(
		html.includes(
			'<span class="typed"><b>r</b><b>e</b><b>c</b><b class="wrong">i</b><b class="wrong">e</b><b>v</b><b>e</b></span>'
		)
	);
	assert.ok(html.includes('<b>w</b><b class="star">★</b></span>'));
	assert.ok(html.includes('<svg class="right" viewBox="0 0 24 24">'));
	assert.equal(html.split('<svg class="sparkle"').length - 1, 7);
	assert.ok(
		html.includes(
			'<svg class="sparkle" viewBox="0 0 24 24" style="left:57.53125em;top:7.65625em;width:1.6875em;height:1.6875em;color:#bfe6ff">'
		)
	);
	assert.equal(html.split('<div class="curve">').length - 1, 1);
});

test('the whole page', async (t) => {
	const { html } = await build(t);
	const named = html
		.replaceAll(products.name('app', 'display'), '{app}')
		.replaceAll(products.name('layout', 'display'), '{layout}');
	assert.equal(digest(named), 'd272c565b15de9ee');
});

test('another language changes the words, the place of the sparkles and nothing of the board', async (t) => {
	const { html } = await build(t);
	const french = await pageHtml('fr');
	assert.ok(french.startsWith('<!doctype html><html lang="fr">'));
	assert.ok(
		french.includes(
			'<h1>Écrire comme par <span class="magic">magie</span><span class="dot">.</span></h1>'
		)
	);
	assert.ok(french.includes('body{}.title{font-size:6rem;top:0.3125rem}</style>'));
	assert.ok(french.includes('left:65.03125em;top:7.65625em'));
	assert.ok(french.includes('<span>Créer <em>&amp;</em> modifier</span>'));
	const board = (page) =>
		page.slice(page.indexOf('<div class="stage">'), page.indexOf('<div class="text">'));
	assert.ok(board(html).length > 0);
	assert.equal(board(french), board(html));
});

test('a card naming an unknown icon is refused', async (t) => {
	const entry = content.CARDS[0];
	const saved = entry.icon;
	t.after(() => (entry.icon = saved));
	entry.icon = 'nope';
	await assert.rejects(build(t), { message: 'social preview: no icon is named « nope »' });
});
