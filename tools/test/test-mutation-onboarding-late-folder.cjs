// tools/test/test-mutation-onboarding-late-folder.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Late Folder Answer Regression
 * DESCRIPTION:
 * The folder picker can answer after Next left the config step. The page then
 * kept the new folder but the values of the old one, and finishing wrote the
 * old folder's choices into the new one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const harness = require('./mutation/lib/onboarding-dom.cjs');

const { open, plain, toPage } = harness;

test('a folder answered after its step was left is loaded before anything is written', () => {
	const page = open({ data: { config_dir: '/start' } });
	toPage(page);
	page.taken();
	page.window.setConfigDir('/chosen');
	assert.equal(page.hidden('step-config'), false, 'the folder step is shown again');
	assert.deepEqual(plain(page.taken()), []);
	page.next();
	const loading = plain(page.taken()).find((message) => message.action === 'loadExistingConfig');
	assert.equal(loading && loading.config_dir, '/chosen');
});
