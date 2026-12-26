// tools/test/mutation/onboarding-practice-step.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Practice Step Behaviour Tests
 * DESCRIPTION:
 * The wizard's last step: the rehearsed hotstring, when it is offered, what the
 * field and the button do, and every text it draws.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { load, plain } from './lib/onboarding-dom.cjs';

const S = '\u2068';
const E = '\u2069';
const EXERCISE = {
	page: 'keys',
	path: 'keys.a',
	trigger: '★a★',
	marker: '★',
	output: 'total'
};
const TEXTS = {
	'onboarding.practice.title': 'Title',
	'onboarding.practice.description': 'Type {1} for {2}; {1} again',
	'onboarding.practice.field': 'Field',
	'onboarding.practice.insert': 'Insert {1}',
	'onboarding.practice.note': 'Note',
	'onboarding.practice.success': '{1} became {2}'
};
const t = (key) => TEXTS[key] || key;

/** A page with the exercise taken and drawn for one magic key. */
function practise(magicKey = ';', exercise = EXERCISE) {
	const page = load();
	page.step = page.context.OnboardingPracticeStep;
	page.step.reset(exercise);
	page.step.render(t, magicKey);
	page.field = page.el('practice-input');
	page.type = (value) => {
		page.field.value = value;
		page.field.fire('input');
	};
	return page;
}

test('the step names itself and the page its magic key comes from', () => {
	const page = practise();
	assert.equal(page.step.STEP_ID, 'practice');
	assert.equal(page.step.pageId(), 'keys');
});

test('it is offered only when the answer and the practised box are both on', () => {
	const { step } = practise();
	const offered = (state) => step.offered({ keys: state });
	assert.equal(offered({ answer: true, checked: { 'keys.a': true } }), true);
	assert.equal(offered({ answer: false, checked: { 'keys.a': true } }), false);
	assert.equal(offered({ answer: true, checked: { 'keys.a': false } }), false);
	assert.equal(offered({ answer: true, checked: { 'keys.a': 'yes' } }), false);
	assert.equal(offered({ answer: true, checked: { other: true } }), false);
});

test('the texts carry the isolated trigger, result and magic key', () => {
	const page = practise(';');
	const typed = `${S};a;${E}`;
	assert.equal(page.text('practice-title'), 'Title');
	assert.equal(page.text('practice-desc'), `Type ${typed} for ${S}total${E}; ${typed} again`);
	assert.equal(page.text('practice-label'), 'Field');
	assert.equal(page.text('practice-insert'), `Insert ${S};${E}`);
	assert.equal(page.text('practice-note'), 'Note');
	assert.equal(page.text('practice-result'), '');
});

test('typing the trigger at the end of the field expands it and says so', () => {
	const page = practise(';');
	page.type('x ;a');
	assert.equal(page.field.value, 'x ;a');
	assert.equal(page.text('practice-result'), '');
	page.type('x ;a;');
	assert.equal(page.field.value, 'x total');
	assert.equal(page.text('practice-result'), `${S};a;${E} became ${S}total${E}`);
});

test('a trigger that is not at the end is left alone', () => {
	const page = practise(';');
	page.type(';a; no');
	assert.equal(page.field.value, ';a; no');
	assert.equal(page.text('practice-result'), '');
});

test('a field already ending in the text counts, and later typing clears it', () => {
	const page = practise(';');
	page.type('a total');
	assert.equal(page.field.value, 'a total');
	assert.equal(page.text('practice-result'), `${S};a;${E} became ${S}total${E}`);
	page.type('a total.');
	assert.equal(page.text('practice-result'), '');
	page.type('total then');
	assert.equal(page.text('practice-result'), '');
});

test('the button types the magic key, checks the field and keeps the focus', () => {
	const page = practise(';');
	page.field.value = ';a';
	page.click('practice-insert');
	assert.equal(page.field.value, 'total');
	assert.equal(page.text('practice-result'), `${S};a;${E} became ${S}total${E}`);
	assert.equal(page.field.focused, 1);
});

test('drawing again with the same key keeps what was typed and the result', () => {
	const page = practise(';');
	page.type(';a;');
	page.step.render(t, ';');
	assert.equal(page.field.value, 'total');
	assert.equal(page.text('practice-result'), `${S};a;${E} became ${S}total${E}`);
});

test('another magic key starts the exercise over', () => {
	const page = practise(';');
	page.type(';a;');
	page.step.render(t, 'ù');
	assert.equal(page.field.value, '');
	assert.equal(page.text('practice-result'), '');
	assert.equal(page.text('practice-insert'), `Insert ${S}ù${E}`);
	page.type('ùaù');
	assert.equal(page.field.value, 'total');
});

test('a fresh wizard starts from the marker and an empty field', () => {
	const page = practise(';');
	page.type('left over');
	page.step.reset(EXERCISE);
	assert.equal(page.field.value, '');
	page.step.render(t, '★');
	page.type('★a★');
	assert.equal(page.field.value, 'total');
});

test('each placeholder of a text takes its own value', () => {
	const page = load();
	const view = page.context.OnboardingPracticeStepView;
	view.translate = () => '{2}|{1}|{2}';
	view.put('practice-title', 'k', ['one', 'two']);
	assert.equal(page.text('practice-title'), `${S}two${E}|${S}one${E}|${S}two${E}`);
	assert.deepEqual(plain([view.ISOLATE_START, view.ISOLATE_END]), [S, E]);
});

test('a text the step gives no value keeps its braces', () => {
	const page = load();
	const step = page.context.OnboardingPracticeStep;
	step.reset(EXERCISE);
	step.render(() => '{1}', ';');
	for (const id of ['practice-title', 'practice-label', 'practice-note']) {
		assert.equal(page.text(id), '{1}', id);
	}
});
