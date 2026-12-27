// tools/test/test-mutation-onboarding-second-look.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Own Steps Tests
 * DESCRIPTION:
 * The language and folder steps are the wizard's own: no configuration page of
 * a catalogue may be drawn over them, whatever id the catalogue gives it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { open, makePage } = require('./mutation/lib/onboarding-dom.cjs');

test('a page with an empty id is drawn on its own step, over neither of the first two', () => {
	const page = open({ pages: [makePage('')] });
	assert.equal(page.hidden('step-language'), false);
	assert.equal(page.hidden('step-page'), true);
	page.next();
	assert.equal(page.hidden('step-config'), false);
	assert.equal(page.hidden('step-page'), true);
	page.next();
	assert.equal(page.hidden('step-page'), false);
	assert.equal(page.text('page-title'), '.title');
});
