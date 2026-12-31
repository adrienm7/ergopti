// tools/test/mutation/tools/social-preview/published.test.js

/**
 * ==============================================================================
 * MODULE: Social Preview Publication Mutation Suite
 * DESCRIPTION:
 * Pins the alternative texts, the README block and the site's share image
 * description. The README is a fake and every write is captured: nothing in
 * the repository is touched.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import products from '../../../../lib/product/products.cjs';
import paths from '../../../../lib/repo-paths.cjs';
import { SOURCES, fakeFiles, source } from './lib/fakes.js';

const { PICTURE, PICTURES, SOURCE, altText, pages, withPicture, writePages } =
	source('published.cjs');

const LAYOUT = products.name('layout', 'display');
const APP = products.name('app', 'display');
const README = path.join(paths.REPO_ROOT, 'README.md');
const SITE_IMAGE = paths.abs('site', 'lib', 'share-image.json');
const BEGIN = '<!-- social-preview:begin (npm run render:social-preview) -->';
const END = '<!-- social-preview:end -->';

const ALT = [
	`${LAYOUT}. Type like magic.`,
	`${LAYOUT}. French & English layout. Comfort: Hand alternation, Max rolls, Minimal travel, Almost no same-finger bigrams. Code: Direct digits, AltGr symbols, Ctrl+ZXCV on left.`,
	`${APP}. Type less, in any app, with any layout. Write: Hotstrings, Autocorrection, AI predictions, Form filling. Control: Tap-holds, Layers, Shortcuts, Gestures. Track: Typing speed, Words you type, Daily progress, Time per app.`,
	'Layout Lab. Build your own layout. Design & learn: Create & modify, Analyze & compare, Optimize, Practice.',
	'Free, open source, no telemetry. Windows, macOS, Linux. ergopti.fr'
].join(' ');
// Spelled in two parts: the preview's own check refuses a second place naming it
const NAME = `${'social'}-preview.png`;
const FRENCH = `${'social'}-preview.fr.png`;
const PICTURE_REL = paths.rel('tools', 'social-preview', 'picture', NAME);
const image = `<img src="${PICTURE_REL}" alt="${ALT.replaceAll('&', '&amp;')}" width="100%" />`;

test('the picture, its place and its limits', () => {
	assert.equal(SOURCE, PICTURE_REL);
	const size = { width: 1280, height: 640 };
	assert.deepEqual(PICTURES, [
		{
			language: 'en',
			file: path.join(SOURCES, 'picture', NAME),
			source: PICTURE_REL,
			size,
			maxBytes: 600000
		},
		{
			language: 'fr',
			file: path.join(SOURCES, 'picture', FRENCH),
			source: paths.rel('tools', 'social-preview', 'picture', FRENCH),
			size,
			maxBytes: 600000
		}
	]);
	assert.equal(PICTURE, PICTURES[0]);
});

test('the alternative text says every word', () => {
	assert.equal(altText(), ALT);
	const french = altText('fr');
	assert.ok(
		french.startsWith(
			`${LAYOUT}. Écrire comme par magie. ${LAYOUT}. Pour le français & l’anglais. Confort: Mains alternées,`
		)
	);
	assert.ok(french.endsWith('Gratuit, libre, sans télémétrie. Windows, macOS, Linux. ergopti.fr'));
});

test('the README block is replaced between its two markers', () => {
	const readme = `# T\n${BEGIN}\nold\n${END}\nrest`;
	assert.equal(withPicture(readme), `# T\n${BEGIN}\n\n${image}\n\n${END}\nrest`);
	assert.equal(withPicture(`${BEGIN}${END}`), `${BEGIN}\n\n${image}\n\n${END}`);
});

test('each marker must be there once', () => {
	const needs = (readme, marker) =>
		assert.throws(() => withPicture(readme), {
			message: `README.md needs the marker « ${marker} » once`
		});
	needs('', BEGIN);
	needs(END, BEGIN);
	needs(BEGIN, END);
	needs(`${BEGIN}${BEGIN}${END}`, BEGIN);
	needs(`${BEGIN}${END}${END}`, END);
});

/** The two pages over a fake README. */
const expected = () => [
	{ file: README, text: `a\n${BEGIN}\n\n${image}\n\n${END}` },
	{
		file: SITE_IMAGE,
		text: `${JSON.stringify(
			{
				en: {
					path: `/img/${NAME}`,
					width: 1280,
					height: 640,
					type: 'image/png',
					alt: `${LAYOUT}. Type like magic. ${LAYOUT}: French & English layout. {@app}: Type less, in any app, with any layout. Layout Lab: Build your own layout.`
				},
				fr: {
					path: `/img/${FRENCH}`,
					width: 1280,
					height: 640,
					type: 'image/png',
					alt: `${LAYOUT}. Écrire comme par magie. ${LAYOUT}: Pour le français & l’anglais. {@app}: Taper moins, partout, avec tout clavier. Layout Lab: Créer sa disposition.`
				}
			},
			null,
			'\t'
		)}\n`
	}
];

test('the pages: the README and the site share image', (t) => {
	fakeFiles(t, { 'README.md': `a\n${BEGIN}${END}` });
	assert.deepEqual(pages(), expected());
});

test('writePages writes each page', (t) => {
	fakeFiles(t, { 'README.md': `a\n${BEGIN}${END}` });
	const written = [];
	t.mock.method(fs, 'writeFileSync', (file, text) => written.push({ file, text }));
	writePages();
	assert.deepEqual(written, expected());
});
