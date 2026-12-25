// tools/test/mutation/tools/fixes/gate-base.test.js

/**
 * ==============================================================================
 * MODULE: SEO Gate Base Path Removal
 * DESCRIPTION:
 * Under a base path, a URL of our origin outside the base keeps its path: the
 * base's length was cut from it, and another folder's file or page answered.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import loader from '../lib/load.cjs';
import { config, folder } from '../site-seo/lib/fixtures.js';

const library = (name) =>
	import(pathToFileURL(path.join(loader.TOOLS, 'site-seo', 'lib', `${name}.js`)).href);
const { runGate } = await library('gate');
const { generate } = await library('generate');
const { readSite } = await library('site-pages');
const O = 'https://seo.test';

test('an image or a page outside the base is not one of the build', async (t) => {
	const head = [
		`<meta property="og:image" content="${O}/abc/i.png">`,
		`<link rel="alternate" hreflang="fr" href="${O}/abc/a">`
	].join('');
	const root = folder(t, {
		'a.html': `<head>${head}</head>`,
		'i.png': 'png'
	});
	const made = config();
	await generate(made, root, { base: '/dev' });
	const findings = runGate(made, readSite(made, root, { base: '/dev' }), root);
	const messages = findings.map((finding) => finding.message);
	assert.ok(messages.includes(`og:image ${O}/abc/i.png is not in the build`));
	assert.ok(
		messages.includes(`hreflang fr points at ${O}/abc/a, which is not a page of the build`)
	);
});
