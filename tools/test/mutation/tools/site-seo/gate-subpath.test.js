// tools/test/mutation/tools/site-seo/gate-subpath.test.js

/**
 * ==============================================================================
 * MODULE: Post-Build SEO Gate Sub-Path Mutation Suite
 * DESCRIPTION:
 * A build served below a base path links its own files under the base and
 * production URLs without it; the gate finds both. Also a skipped heading
 * level right after the first heading.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { runGate } from '../../../../site-seo/lib/gate.js';
import { generate } from '../../../../site-seo/lib/generate.js';
import { readSite } from '../../../../site-seo/lib/site-pages.js';
import { config, folder, ORIGIN } from './lib/fixtures.js';

const C = config();
const LD = JSON.stringify({ '@context': 'https://schema.org', '@type': 'WebPage', name: 'n' });

/** A sound page of a build below `base`, sharing the image at `image`. */
function html(sitePath, { base = '', image = `${ORIGIN}/i.png`, headings = '<h1>One</h1>' } = {}) {
	const url = `${ORIGIN}${sitePath}`;
	const word = sitePath === '/' ? 'home' : 'other';
	return [
		`<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Title of ${word}</title>`,
		`<meta name="description" content="A description of the page ${word}">`,
		`<link rel="canonical" href="${url}"><meta property="og:url" content="${url}">`,
		'<meta property="og:title" content="t"><meta property="og:description" content="d">',
		'<meta name="twitter:card" content="summary">',
		`<meta property="og:image" content="${image}">`,
		`<script type="application/ld+json">${LD}</script></head>`,
		`<body>${headings}<a href="${base}/">h</a> <a href="${base}/a">a</a></body></html>`
	].join('');
}

/** Generates and gates a build, returning its findings. */
async function gate(t, files, base = '') {
	const root = folder(t, files);
	await generate(C, root, { base });
	return runGate(C, readSite(C, root, { base }), root).map(({ page, rule, message }) => [
		page,
		rule,
		message
	]);
}

test('a sub-path build finds a production URL that has no base', async (t) => {
	// "/devices.png" starts with the letters of the base without being below it
	for (const name of ['i.png', 'devices.png']) {
		const image = `${ORIGIN}/${name}`;
		const files = {
			'index.html': html('/', { base: '/dev', image }),
			'a.html': html('/a', { base: '/dev', image }),
			[name]: 'png'
		};
		assert.deepEqual(await gate(t, files, '/dev'), [], name);
	}
});

test('a sub-path build finds a URL below its base', async (t) => {
	const image = `${ORIGIN}/dev/i.png`;
	const files = {
		'index.html': html('/', { base: '/dev', image }),
		'a.html': html('/a', { base: '/dev', image }),
		'i.png': 'png'
	};
	assert.deepEqual(await gate(t, files, '/dev'), []);
});

test('the second heading may not skip a level either', async (t) => {
	const files = {
		'index.html': html('/'),
		'a.html': html('/a', { headings: '<h1>One</h1><h3>Three</h3>' }),
		'i.png': 'png'
	};
	assert.deepEqual(await gate(t, files), [
		['/a', 'outline', '<h3> "Three" skips a level after <h1>']
	]);
});
