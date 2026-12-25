// tools/test/svelte-site/server/site-server-keyboard-words.test.mjs

/**
 * ==============================================================================
 * MODULE: Live Keyboard Words Behaviour
 * DESCRIPTION:
 * Runs lib/server/keyboard-words.server.js: which words of the live board come
 * from the app's catalogue, and which board names from the site's.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const BOARDS = [
	'iso_laptop',
	'ansi_laptop',
	'apple_iso_keypad',
	'apple_ansi_keypad',
	'ortho_4x12',
	'ortho_5x12',
	'split_3x6_3',
	'split_4x6_5',
	'ergo'
];
const geometries = (ids) =>
	Object.fromEntries([...ids, 'plain'].map((id) => [id, { name: `${id} 75 %` }]));

const load = (boards = BOARDS) =>
	loadServerModule('keyboard-words.server.js', {
		'@ergopti/keyviz': {
			DEFAULT_LABELS: { shift: 'Shift', space: 'Space' },
			GEOMETRIES: geometries(boards)
		},
		'../i18n/index.js': { translator: (language) => ({ t: (key) => `${language}:${key}` }) },
		'../keyboard/keyboardLabels.js': {
			keyboardLabels: (words) => ({ shift: words.shift, unknown: 'x', space: 'Espace' })
		},
		'./driver-files.server.js': { readLocale: (language) => ({ shift: `Maj ${language}` }) }
	});

test('the default language keeps the package’s own words', async () => {
	const { keyboardWords } = await load();
	assert.equal(keyboardWords(), null);
	assert.equal(keyboardWords('en'), null);
});

test('another language takes the labels the board knows and names the boards', async () => {
	const { keyboardWords } = await load();
	const { geometries: boards, ...labels } = keyboardWords('fr');
	assert.deepEqual(labels, { shift: 'Maj fr', space: 'Espace' });
	assert.deepEqual(Object.keys(boards), [...BOARDS, 'plain']);
	for (const id of BOARDS) assert.equal(boards[id], `fr:developers.keyviz.boards.${id}`);
	// A name kept as it is still sets its signs apart as the page does.
	assert.equal(boards.plain, 'plain 75\u00a0%');
});

test('a described board the package no longer has stops the build', async () => {
	const { keyboardWords } = await load(BOARDS.slice(1));
	assert.throws(() => keyboardWords('fr'), new Error('site: the package has no board iso_laptop'));
});
