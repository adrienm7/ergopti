// tools/test/test-mutation-onboarding-host-input.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Host Input Tests
 * DESCRIPTION:
 * What the first-run wizard does with input arriving at an unusual moment or at
 * the edge of what it accepts: a click before the host data, a folder answered
 * after its step was left, and a no-break space resolved as the trigger.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const harness = require('./mutation/lib/onboarding-dom.cjs');

const { load, open, makePage, plain, toPage, answer } = harness;

const magicKey = {
	path: 'trigger.path',
	recommended: '*',
	max_characters: 1,
	label_key: 'magic.label',
	hint_key: 'magic.hint',
	custom_label_key: 'magic.custom',
	options: [{ value: '*', label_key: 'magic.star' }]
};

/** Opens the wizard on a Yes page whose trigger the driver resolved. */
function withTrigger(resolved) {
	const definition = makePage('hotstrings', {
		master: { path: 'hs', default: false },
		magic_key: magicKey
	});
	const page = open({ pages: [definition], data: { magic_key_default: resolved } });
	toPage(page);
	answer(page, true);
	return page;
}

// ===================================
// ===================================
// ======= 1/ Before the data ========
// ===================================
// ===================================

test('Back pressed before the host data does nothing', () => {
	const page = load();
	assert.doesNotThrow(() => page.back());
	assert.deepEqual(plain(page.messages), [{ action: 'ready' }]);
	assert.equal(page.el('config-input').value, '');
	assert.equal(page.text('step-bar'), '');
});

// ==================================
// ==================================
// ======= 2/ Late or edge ==========
// ==================================
// ==================================

test('a folder answered after its step was left is shown exactly on the way back', () => {
	const page = open({ data: { config_dir: '/start' } });
	toPage(page);
	page.window.setConfigDir('/chosen folder ');
	page.back();
	assert.equal(page.hidden('step-config'), false);
	assert.equal(page.el('config-input').value, '/chosen folder ');
});

test('a no-break space resolved by the driver is accepted as the trigger', () => {
	const page = withTrigger('\u00a0');
	page.next();
	assert.equal(page.hidden('step-page'), true);
	assert.equal(page.hidden('step-import'), false);
});

test('a last C1 control resolved by the driver keeps the page', () => {
	const page = withTrigger('\u009f');
	page.next();
	assert.equal(page.hidden('step-page'), false);
	assert.equal(page.hidden('step-import'), true);
	assert.equal(page.text('page-magic-error'), 'onboarding.magic_key.invalid');
});
