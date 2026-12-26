// tools/test/ui-pages/pages/prompt-editor-survivors.test.cjs

/**
 * ==============================================================================
 * MODULE: Prompt Editor Claimed Epoch
 * DESCRIPTION:
 * Runs the real editor script: an initialization that fails half-way has still
 * claimed its epoch, so only a later one is applied.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage } = require('../support/mutation-prompt-editor-page.cjs');

const page = loadPage();
const title = () => page.byId('title').textContent;
const payload = (epoch) => ({
	edit_id: 'edit-' + epoch,
	epoch,
	title: 'Title ' + epoch,
	name: 'Name',
	mode: 'batch',
	prompt: 'Prompt'
});

const broken = payload(3);
Object.defineProperty(broken, 'prompt', {
	get() {
		throw new Error('unreadable prompt');
	}
});
assert.throws(() => page.context.init(broken), /unreadable prompt/);

page.context.init({ ...payload(3), title: 'Replayed' });
assert.equal(title(), 'Title 3', 'the claimed epoch is not applied again');
page.context.init(payload(4));
assert.equal(title(), 'Title 4', 'a later epoch is applied');

console.log('[OK] prompt editor claimed epoch');
