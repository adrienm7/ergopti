// tools/test/mutation/onboarding-wizard-page.back.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Back Tests
 * DESCRIPTION:
 * Going back from the configuration folder admits the typed folder the same way
 * going forward does.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import harness from './lib/onboarding-dom.cjs';

const { open } = harness;

test('Back admits the typed folder as Next does', () => {
	const page = open();
	page.next();
	page.el('config-input').value = '  /typed  ';
	page.el('config-input').fire('input');
	page.el('btn-back').fire('click');
	page.next();
	assert.equal(page.el('config-input').value, '/typed');
});
