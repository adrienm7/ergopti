// tools/test/ui-pages/fixes/model-browser-remote-delete-key.test.cjs

/**
 * ==============================================================================
 * MODULE: Model Selector Remote Custom Row Keys
 * DESCRIPTION:
 * Delete and Backspace do only what the row's buttons offer: a custom model of
 * a remote backend has no Remove button, so the keys post nothing for it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadPage, event } = require('../support/mutation-model-browser-page.cjs');

test('Delete and Backspace on a remote custom row post nothing', () => {
	const page = loadPage();
	page.inject({
		backend: 'ollama',
		models: [{ name: 'far', backend: 'api', custom: true }],
		backends: [{ id: 'api', brand: 'API', emoji: '☁', kind: 'remote', available: true }]
	});
	page.take();
	page.toggle('api').onclick();
	const row = () => page.row('far');
	assert.equal(
		row()
			.querySelectorAll('button')
			.some((button) => button.getAttribute('data-act') === 'remove'),
		false
	);
	for (const key of ['Delete', 'Backspace']) row().onkeydown(event({ key, target: row() }));
	page.context.runAction({ name: 'far', backend: 'api', custom: true }, 'remove');
	assert.deepEqual(page.take(), []);
});
