// tools/test/test-mutation-small-dialogs-late-messages.cjs

/**
 * ==============================================================================
 * MODULE: Small Dialogs, Input Ahead Of The Host
 * DESCRIPTION:
 * What happens to input that runs ahead of the host: a click in the anti-sleep
 * library before it landed or before a delete was drawn, and a search typed
 * before the layout picker's catalogue.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { loadPage } = require('./support/small-dialogs-page.cjs');
const fx = require('./support/small-dialogs-keep-awake.cjs');

const { edit, posted } = fx;

test('a click before the library landed names no preset', () => {
	const page = fx.open(null);
	posted(page);
	page.el('btn-add-button').click();
	page.el('btn-activate').click();
	assert.deepEqual(posted(page), [
		{ action: 'add_image', preset: '', source: 'capture' },
		edit('set_active', '')
	]);
});

test('a click after a delete, before the host redrew, no longer names the deleted preset', () => {
	const page = fx.open();
	fx.select(page, 1);
	page.el('btn-delete').click();
	posted(page);
	page.el('btn-import-image').click();
	assert.deepEqual(posted(page), [{ action: 'add_image', preset: '', source: 'import' }]);
});

test('a search typed before the catalogue lands on the layout in force among its matches', () => {
	const page = loadPage('emulation_picker', { bridge: 'emulation_picker_bridge' });
	page.el('search').value = 'o';
	page.el('search').fire('input');
	page.context.receiveEmulationPicker({
		session: 's1',
		choices: [
			{ id: 'alpha', label: 'Alpha' },
			{ id: 'bravo', label: 'Bravo', current: true },
			{ id: 'gold', label: 'Gold' },
			{ id: 'oslo', label: 'Oslo' }
		]
	});
	page.el('btn-choose').click();
	assert.deepEqual(page.messages.at(-1), { action: 'choose', session: 's1', id: 'bravo' });
});
