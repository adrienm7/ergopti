// tools/test/mutation/tools/site-seo/llms-root-links.test.js

/**
 * ==============================================================================
 * MODULE: Links Of The Full Text, From The Root
 * DESCRIPTION:
 * Each of the two thousand links between the pages repeated the address of the site,
 * and the French full text went over its size ceiling when the feature pages came.
 * The full text writes them from the root and says once where they lead; a link to
 * another site, and the address each page comes from, stay whole.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { parseHtml } from '../../../../site-seo/lib/html.js';
import { buildLlmsFullTxt } from '../../../../site-seo/lib/llms.js';
import { rawConfig } from './lib/fixtures.js';

const CONFIG = rawConfig();
const full = (html) =>
	buildLlmsFullTxt(
		CONFIG,
		[
			{
				path: '/a',
				url: `${CONFIG.origin}/a`,
				base: '',
				title: 'A',
				indexable: true,
				scope: parseHtml(html)
			}
		],
		CONFIG.locales[0]
	);
const SAID = `A link that starts with / is on ${CONFIG.origin}.`;

test('a link to a page of the site starts at the root, and the text says so once', () => {
	const text = full('<p><a href="/b#c">B</a> and <a href="/d">D</a></p>');
	assert.ok(text.includes('\n[B](/b#c) and [D](/d)\n'), text);
	assert.ok(text.includes(`> ${CONFIG.summary}\n\n${SAID}\n\n---\n`), text);
	assert.equal(text.split(SAID).length, 2);
	assert.ok(text.includes(`\nSource: ${CONFIG.origin}/a\n`), 'the address of the page stays whole');
});

test('a link to another site stays whole, and nothing is explained', () => {
	const text = full('<p><a href="https://b.test/c">C</a></p>');
	assert.ok(text.includes('[C](https://b.test/c)'), text);
	assert.ok(!text.includes(SAID), text);
});
