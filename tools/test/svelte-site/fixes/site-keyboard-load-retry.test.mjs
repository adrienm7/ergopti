// tools/test/svelte-site/fixes/site-keyboard-load-retry.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Load Retry
 * DESCRIPTION:
 * A file of the site's keyboards is read once, but a read that failed is not
 * kept: the next question asks again instead of repeating the old failure
 * until the page is reloaded (site-keyboard-load-retry).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadKeyboard } from '../support/site-keyboard-loader.mjs';

const models = (keyboard) => keyboard.loadLayoutModels('2.2', 'ergopti');

/** Each file the module keeps, by the end of its address, and what asks for it. */
const LOADS = {
	'locales/fr.json': (keyboard) => keyboard.loadKeyboardLocale(),
	'registry/index.json': models,
	'tap_hold/data/defaults.toml': models,
	'/manifest.toml': models,
	'.keylayout': models,
	'layers.recommended.toml': async (keyboard) =>
		keyboard.loadNavOverlay('ergodox', (await models(keyboard)).plus)
};

for (const [end, ask] of Object.entries(LOADS))
	test(`${end} is asked for again after a failure, then kept`, async () => {
		const { keyboard, requests, failing } = await loadKeyboard();
		const asked = () => requests.filter((address) => address.endsWith(end)).length;
		for (const failure of [503, new Error('cut')]) {
			failing.set(end, failure);
			await assert.rejects(ask(keyboard), /HTTP 503|cut/);
			assert.ok(asked() > 0);
		}
		failing.clear();
		const first = await ask(keyboard);
		const count = asked();
		assert.deepEqual(await ask(keyboard), first);
		assert.equal(asked(), count, 'a file that came is read once');
	});

test('two questions at once share one request, and its failure', async () => {
	const { keyboard, requests, failing } = await loadKeyboard();
	failing.set('fr.json', 503);
	const both = await Promise.allSettled([
		keyboard.loadKeyboardLocale(),
		keyboard.loadKeyboardLocale()
	]);
	assert.deepEqual(
		both.map(({ status }) => status),
		['rejected', 'rejected']
	);
	assert.equal(requests.length, 1);
});

test('the character names are loaded again after a failure, then kept', async (t) => {
	const { keyboard } = await loadKeyboard();
	const scripts = [];
	let blocked = true;
	globalThis.window = { UnicodeNames: { ensure: async () => {}, nameOf: (code) => `U+${code}` } };
	globalThis.document = {
		createElement: () => ({}),
		head: {
			append(script) {
				scripts.push(script);
				queueMicrotask(() => (blocked ? script.onerror() : script.onload()));
			}
		}
	};
	t.after(() => {
		delete globalThis.window;
		delete globalThis.document;
	});
	await assert.rejects(keyboard.characterName('a'), /Unicode names did not load/);
	blocked = false;
	assert.equal(await keyboard.characterName('a'), 'U+97');
	assert.equal(await keyboard.characterName('b'), 'U+98');
	assert.equal(scripts.length, 2);
});
