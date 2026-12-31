// tools/test/svelte-site/server/site-server-learn-files.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Files Behavior
 * DESCRIPTION:
 * Runs lib/server/learn-files.server.js: a file of the repository is printed whole
 * under its name, its text made safe, and stays one block of HTML in Markdown.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { Marked } from 'marked';
import repoPaths from '../../../lib/repo-paths.cjs';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const MENU = '{ergoptia.extensions}/ergopti-demo/shortcuts/menu.lua';
const escape = (text) => text.replace(/[<>&"]/g, (sign) => `&#${sign.codePointAt(0)};`);
const decode = (html) => html.replace(/&#(\d+);/g, (_, code) => String.fromCodePoint(Number(code)));

const load = () =>
	loadServerModule('learn-files.server.js', {
		[`${up(2)}content/learn/files.json`]: { default: { menu: MENU } },
		'./driver-files.server.js': { repoPaths },
		'./learn-keyboards.server.js': { escape }
	});

test('a file is printed whole under its name, as one block', async () => {
	const { learnFile } = await load();
	const html = new Marked().parse(`Before.\n\n${learnFile('menu')}\n\nAfter.\n`);
	const [, name, text] =
		/<figure><figcaption><code>(.*)<\/code><\/figcaption><pre><code>([^<]*)<\/code><\/pre><\/figure>/.exec(
			html
		);
	assert.equal(name, 'ergopti-demo/shortcuts/menu.lua');
	const file = readFileSync(
		repoPaths.abs('ergoptia.extensions', 'ergopti-demo/shortcuts/menu.lua'),
		'utf8'
	);
	assert.equal(`${decode(text)}\n`, file);
	assert.match(html, /<p>After\.<\/p>/);
});

test('a file nobody listed stops the build', async () => {
	const { learnFile } = await load();
	assert.throws(() => learnFile('gone'), /files\.json has no file gone/);
});
