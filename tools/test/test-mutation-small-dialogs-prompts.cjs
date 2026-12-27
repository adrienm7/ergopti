// tools/test/test-mutation-small-dialogs-prompts.cjs

/**
 * ==============================================================================
 * MODULE: Number And Token Prompt Behavior Tests
 * DESCRIPTION:
 * What the number prompt and the token prompt show and post: the request drawn,
 * the text sent as typed with its request number, the host's refusal, the keys
 * that answer, and where the keyboard goes.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { loadPage } = require('./support/small-dialogs-page.cjs');

const REQUEST = {
	title: 'How many?',
	hint: 'Per minute',
	value: 12,
	range: '1 to 20',
	request_epoch: 7
};

/** The number prompt after its window loaded. */
function numeric(options) {
	const page = loadPage('numeric_prompt', { bridge: 'numeric_prompt_bridge', ...options });
	page.windowFire('load');
	return page;
}

/** What the user reads in the number prompt. */
function shown(page) {
	return {
		title: page.el('prompt-title').textContent,
		hint: page.el('prompt-hint').textContent,
		value: page.el('value-input').value,
		range: page.el('range-hint').textContent,
		error: page.el('error').textContent,
		errorHidden: page.el('error').hidden,
		invalid: page.el('value-input').getAttribute('aria-invalid')
	};
}

test('the number prompt announces itself ready once loaded, not before', () => {
	const page = loadPage('numeric_prompt', { bridge: 'numeric_prompt_bridge' });
	assert.deepEqual(page.messages, []);
	page.windowFire('load');
	assert.deepEqual(page.messages, ['ready']);
});

test('a request fills the prompt and selects the current value', () => {
	const page = numeric();
	page.context.receive_prompt(REQUEST);
	assert.deepEqual(shown(page), {
		title: 'How many?',
		hint: 'Per minute',
		value: '12',
		range: '1 to 20',
		error: '',
		errorHidden: true,
		invalid: 'false'
	});
	assert.equal(page.document.activeElement, page.el('value-input'));
	assert.equal(page.el('value-input').selections, 1);
});

test('a request without texts clears them, and a zero value is still shown', () => {
	const page = numeric();
	page.context.receive_prompt(REQUEST);
	page.context.receive_prompt({ value: 0, range: 5 });
	assert.deepEqual(shown(page), {
		title: '',
		hint: '',
		value: '0',
		range: '',
		error: '',
		errorHidden: true,
		invalid: 'false'
	});
	page.context.receive_prompt({ title: 'Again' });
	assert.equal(page.el('value-input').value, '');
});

test('a request that is not an object changes nothing', () => {
	for (const bad of [undefined, null, 'text', 3]) {
		const page = numeric();
		page.context.receive_prompt(REQUEST);
		page.context.show_refusal('No');
		page.context.receive_prompt(bad);
		assert.equal(page.el('prompt-title').textContent, 'How many?');
		assert.equal(page.el('value-input').value, '12');
		assert.equal(page.el('error').textContent, 'No', String(bad));
	}
});

test('a refusal is shown, marks the field and brings the keyboard back to it', () => {
	const page = numeric();
	page.context.receive_prompt(REQUEST);
	page.document.activeElement = page.document.body;
	page.context.show_refusal('Between 1 and 20');
	assert.equal(page.el('error').textContent, 'Between 1 and 20');
	assert.equal(page.el('error').hidden, false);
	assert.equal(page.el('value-input').getAttribute('aria-invalid'), 'true');
	assert.equal(page.document.activeElement, page.el('value-input'));
	page.context.receive_prompt(REQUEST);
	assert.equal(page.el('error').hidden, true);
	assert.equal(page.el('value-input').getAttribute('aria-invalid'), 'false');
});

test('a refusal that is not text clears the message', () => {
	const page = numeric();
	page.context.show_refusal('No');
	page.context.show_refusal(4);
	assert.equal(page.el('error').textContent, '');
	assert.equal(page.el('error').hidden, true);
	assert.equal(page.el('value-input').getAttribute('aria-invalid'), 'false');
});

test('save posts the text as typed with the request number, cancel only the number', () => {
	const page = numeric();
	page.messages.length = 0;
	page.context.doSave();
	page.context.receive_prompt(REQUEST);
	page.el('value-input').value = '0,7';
	page.context.doSave();
	page.context.doCancel();
	page.context.receive_prompt({ request_epoch: '8' });
	page.context.doCancel();
	assert.deepEqual(page.messages, [
		{ action: 'save', text: '', request_epoch: null },
		{ action: 'save', text: '0,7', request_epoch: 7 },
		{ action: 'cancel', request_epoch: 7 },
		{ action: 'cancel', request_epoch: null }
	]);
});

test('Enter saves and Escape cancels, but not during a composition or on other keys', () => {
	const page = numeric();
	page.context.receive_prompt(REQUEST);
	page.messages.length = 0;
	const input = page.el('value-input');
	input.fire('keydown', { key: 'a' });
	input.fire('keydown', { key: 'Enter', isComposing: true });
	input.fire('keydown', { key: 'Escape', isComposing: true });
	assert.deepEqual(page.messages, []);
	input.fire('keydown', { key: 'Enter' });
	assert.deepEqual(page.messages.splice(0), [{ action: 'save', text: '12', request_epoch: 7 }]);
	input.fire('keydown', { key: 'Escape' });
	assert.deepEqual(page.messages, [{ action: 'cancel', request_epoch: 7 }]);
});

test('a host page missing an element still draws the others and answers', () => {
	for (const id of ['error', 'value-input', 'prompt-title', 'prompt-hint', 'range-hint']) {
		const page = numeric({ missing: [id] });
		page.context.receive_prompt(REQUEST);
		page.context.show_refusal('No');
		page.context.doSave();
		const text = id === 'value-input' ? '' : '12';
		assert.deepEqual(page.messages.at(-1), { action: 'save', text, request_epoch: 7 }, id);
		if (id !== 'range-hint') assert.equal(page.el('range-hint').textContent, '1 to 20', id);
	}
});

/** The token prompt. */
function token(options) {
	return loadPage('token_prompt', { bridge: 'token_bridge', ...options });
}

test('the token link, cancel and validate each post once to the token host', () => {
	const page = token();
	page.context.doOpenLink();
	page.context.doCancel();
	page.context.doValidate();
	page.el('token-input').value = 'hf_abc';
	page.context.doValidate();
	assert.deepEqual(page.messages, [
		'open_link',
		'cancel',
		{ type: 'validate', token: '' },
		{ type: 'validate', token: 'hf_abc' }
	]);
});

test('the token field takes the keyboard on load and retries after the two delays', () => {
	const page = token();
	const input = page.el('token-input');
	page.windowFire('load');
	assert.equal(page.document.activeElement, input);
	assert.deepEqual(
		page.timers.map((timer) => timer.ms),
		[50, 150]
	);
	for (const timer of page.timers) {
		page.document.activeElement = page.document.body;
		timer.fn();
		assert.equal(page.document.activeElement, input);
	}
});

test('the token field takes the keyboard as soon as the document is parsed, if unclaimed', () => {
	const page = token();
	page.document.fire('DOMContentLoaded');
	assert.equal(page.document.activeElement, page.el('token-input'));
	const claimed = token();
	const button = claimed.el('btn-cancel');
	claimed.document.activeElement = button;
	claimed.document.fire('DOMContentLoaded');
	assert.equal(claimed.document.activeElement, button);
});

test('a token page without its field loads without error', () => {
	const page = token({ missing: ['token-input'] });
	page.document.fire('DOMContentLoaded');
	page.windowFire('load');
	assert.equal(page.document.activeElement, page.document.body);
	assert.deepEqual(page.timers, []);
});

test('Enter in the token field validates and is consumed; other keys are left alone', () => {
	const page = token();
	page.windowFire('load');
	const input = page.el('token-input');
	input.value = 'hf_x';
	assert.equal(input.fire('keydown', { key: 'a' }).defaultPrevented, false);
	assert.equal(input.fire('keydown', { key: 'Enter' }).defaultPrevented, true);
	assert.deepEqual(page.messages, [{ type: 'validate', token: 'hf_x' }]);
});

test('Escape cancels once, unless composing, already handled or another key', () => {
	const page = token();
	for (const fields of [
		{ key: 'a' },
		{ key: 'Escape', isComposing: true },
		{ key: 'Escape', keyCode: 229 },
		{ key: 'Escape', defaultPrevented: true }
	])
		page.document.fire('keydown', fields);
	assert.deepEqual(page.messages, []);
	assert.equal(page.document.fire('keydown', { key: 'Escape' }).defaultPrevented, true);
	assert.deepEqual(page.messages, ['cancel']);
});
