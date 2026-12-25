// tools/test/mutation/onboarding-import-step.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Import Step Behaviour Tests
 * DESCRIPTION:
 * The wizard's import offer: which tools it names, the answer it keeps and
 * every text and state it draws.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { load, snap } from './lib/onboarding-dom.cjs';

const TEXTS = {
	'import.onboarding.title': 'Title',
	'import.onboarding.description': 'Description',
	'import.onboarding.detected': 'Detected',
	'import.onboarding.supported': '{count} tools ({count})',
	'import.onboarding.question': 'Question',
	'import.onboarding.yes': 'Yes',
	'import.onboarding.no': 'No',
	'import.onboarding.hotstrings_off': 'Off',
	'import.onboarding.later': 'Later: {row} / {row}',
	'menu.hotstrings.import': 'Import…'
};
const t = (key) => TEXTS[key] || key;
const items = (...names) => names.map((text) => ({ tag: 'li', text }));

/** A page with the import step, and its host's detected tools when given. */
function fresh(detected) {
	const page = load();
	page.step = page.context.OnboardingImportStep;
	if (detected !== undefined) page.step.reset(detected);
	page.draw = (off = false) => page.step.render(t, off);
	page.names = (id) => snap(page.el(id)).kids || [];
	page.answer = (yes) => {
		page.el('import-yes').checked = yes;
		page.el('import-no').checked = !yes;
		page.el(yes ? 'import-yes' : 'import-no').fire('change');
	};
	return page;
}

test('before any host data the answer is No and nothing is detected', () => {
	const page = fresh();
	assert.equal(page.step.STEP_ID, 'import');
	assert.equal(page.step.wanted(), false);
	page.draw();
	assert.equal(page.hidden('import-detected'), true);
	assert.deepEqual(page.names('import-detected-list'), []);
});

test('the step draws every text, the catalogue without this app, and No', () => {
	const page = fresh([]);
	page.draw();
	assert.deepEqual(
		[
			'import-title',
			'import-desc',
			'import-detected-label',
			'import-supported-summary',
			'import-question-label',
			'import-yes-label',
			'import-no-label',
			'import-hotstrings-off',
			'import-later'
		].map((id) => page.text(id)),
		[
			'Title',
			'Description',
			'Detected',
			'3 tools (3)',
			'Question',
			'Yes',
			'No',
			'',
			'Later: Import… / Import…'
		]
	);
	assert.deepEqual(page.names('import-supported-list'), items('Alpha', 'Beta', 'Five'));
	assert.equal(page.el('import-yes').checked, false);
	assert.equal(page.el('import-no').checked, true);
	assert.equal(page.hidden('import-hotstrings-off'), true);
});

test('detected tools are named once, in the catalogue order', () => {
	const page = fresh([
		{ id: 'beta' },
		null,
		'alpha',
		{ id: 5 },
		{ id: 'unknown' },
		{ id: 'alpha', path: '/a' }
	]);
	page.draw();
	page.draw();
	assert.deepEqual(page.names('import-detected-list'), items('Alpha', 'Beta'));
	assert.deepEqual(page.names('import-supported-list'), items('Alpha', 'Beta', 'Five'));
	assert.equal(page.hidden('import-detected'), false);
	assert.equal(page.el('import-detected-list').own, '');
});

test('a host that could not look only loses the detected list', () => {
	for (const detected of [null, 'alpha', { id: 'alpha' }]) {
		const page = fresh([{ id: 'alpha' }]);
		page.step.reset(detected);
		page.draw();
		assert.equal(page.hidden('import-detected'), true);
		assert.deepEqual(page.names('import-detected-list'), []);
	}
});

test('hotstrings left off are said, and unsaid', () => {
	const page = fresh([]);
	page.draw(true);
	assert.equal(page.text('import-hotstrings-off'), 'Off');
	assert.equal(page.hidden('import-hotstrings-off'), false);
	page.draw(false);
	assert.equal(page.text('import-hotstrings-off'), '');
	assert.equal(page.hidden('import-hotstrings-off'), true);
});

test('the answer follows the radios, survives a redraw and resets', () => {
	const page = fresh([]);
	page.draw();
	page.answer(true);
	assert.equal(page.step.wanted(), true);
	page.el('import-yes').checked = false;
	page.draw();
	assert.equal(page.el('import-yes').checked, true);
	assert.equal(page.el('import-no').checked, false);
	page.answer(false);
	assert.equal(page.step.wanted(), false);
	page.answer(true);
	page.step.reset([]);
	assert.equal(page.step.wanted(), false);
});
