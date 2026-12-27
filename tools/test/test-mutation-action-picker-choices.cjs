// tools/test/test-mutation-action-picker-choices.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Prompt and Vision Choices
 * DESCRIPTION:
 * The choice editors of an AI prompt and of a screen action: what each list
 * offers, what it starts on from the current value, the value sent and the
 * values refused.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { loadPage, PARAMETER_STRINGS } = require('./support/action-picker-page.cjs');

const PROMPTS = [
	{ value: 'basic', label: 'Basic' },
	{ value: 'translate', label: 'Translate' },
	{ value: 'rewrite', label: 'Rewrite' }
];
const BACKENDS = [
	{ value: 'local', label: 'Local', defaultModel: 'qwen' },
	{ value: 'cerebras', label: 'Cerebras', defaultModel: '' }
];

/** A page with the choice editor of one parameter kind open. */
function editor(parameter, parameterValue, overrides = {}) {
	const items = [{ type: 'action', id: parameter, label: 'Pick', parameter, parameterValue }];
	const page = loadPage().init({
		items,
		promptChoices: PROMPTS,
		defaultCount: 3,
		visionChoices: BACKENDS,
		...overrides
	});
	page.edit(parameter);
	page.sent();
	return page;
}

const value = (page, id) => page.el(id).value;
const options = (page, id) => page.el(id).children.map((o) => [o.tagName, o.value, o.textContent]);
const save = (page) => page.el('param-save').click();
const sentValue = (page) => {
	save(page);
	return page.sent().map((message) => message.parameter);
};
const refusal = (page) =>
	page.el('param-error').hidden ? null : page.el('param-error').textContent;

// ============================================================
// 1/ Prompt and count
// ============================================================

test('the prompt editor offers the prompts and the menu count bounds', () => {
	const page = editor('llm_prompt', 'rewrite|2');
	assert.strictEqual(page.el('param-choice').hidden, false);
	assert.strictEqual(page.el('param-input').hidden, true);
	assert.strictEqual(page.el('param-vision').hidden, true);
	assert.strictEqual(page.el('param-prompt').textContent, '');
	assert.strictEqual(page.el('param-hint').textContent, '');
	assert.strictEqual(page.document.activeElement, page.el('param-profile'));
	assert.deepStrictEqual(
		options(page, 'param-profile'),
		PROMPTS.map((p) => ['OPTION', p.value, p.label])
	);
	const counts = options(page, 'param-count');
	assert.deepStrictEqual(counts[0], ['OPTION', '', 'Menu (3)']);
	assert.deepStrictEqual(counts[1], ['OPTION', '1', '1']);
	assert.strictEqual(counts.length, 1 + Number(counts.at(-1)[1]));
	assert.strictEqual(value(page, 'param-profile'), 'rewrite');
	assert.strictEqual(value(page, 'param-count'), '2');
	assert.deepStrictEqual(sentValue(page), ['rewrite|2']);
});

test('no value, or a deleted prompt, starts on the first prompt and the menu count', () => {
	for (const stored of [undefined, '', 'gone', 'bad id']) {
		const page = editor('llm_prompt', stored);
		assert.strictEqual(value(page, 'param-profile'), 'basic', String(stored));
		assert.strictEqual(value(page, 'param-count'), '', String(stored));
		assert.strictEqual(options(page, 'param-profile').length, 3, String(stored));
		assert.deepStrictEqual(sentValue(page), ['basic']);
	}
});

test('a count without the menu words still shows the number', () => {
	const parameterStrings = { ...PARAMETER_STRINGS, countDefault: undefined };
	const page = editor('llm_prompt', 'basic', { parameterStrings });
	assert.strictEqual(options(page, 'param-count')[0][2], '3');
});

test('a binding translation keeps its own prompt and target', () => {
	const page = editor('llm_prompt', 'translate|2|German');
	assert.strictEqual(value(page, 'param-profile'), 'translate');
	assert.strictEqual(options(page, 'param-profile').length, 3);
	assert.deepStrictEqual(sentValue(page), ['translate|2|German']);
	page.el('param-count').value = '';
	assert.deepStrictEqual(sentValue(page), []);
	assert.strictEqual(refusal(page), 'Bad prompt');
	page.el('param-profile').value = 'basic';
	assert.deepStrictEqual(sentValue(page), ['basic']);
});

test('a translation not in the catalogue is offered with its target', () => {
	const prompts = [{ value: 'basic', label: 'Basic' }];
	const page = editor('llm_prompt', 'translate|1|German', { promptChoices: prompts });
	assert.deepStrictEqual(options(page, 'param-profile')[1], [
		'OPTION',
		'translate',
		'translate — German'
	]);
	assert.strictEqual(value(page, 'param-profile'), 'translate');
});

test('a translation without target keeps a plain profile and count', () => {
	const page = editor('llm_prompt', 'translate|1');
	assert.deepStrictEqual(sentValue(page), ['translate|1']);
	const other = editor('llm_prompt', 'translate|1|German');
	other.el('param-profile').value = 'rewrite';
	assert.deepStrictEqual(sentValue(other), ['rewrite|1']);
});

test('a prompt value the drivers would refuse is refused', () => {
	const page = editor('llm_prompt');
	const refused = (profile, count = '') => {
		page.el('param-profile').value = profile;
		page.el('param-count').value = count;
		assert.deepStrictEqual(sentValue(page), [], profile + '|' + count);
		assert.strictEqual(refusal(page), 'Bad prompt');
	};
	refused('');
	refused('has space');
	refused('x'.repeat(129));
	refused('basic', 'x');
	refused('basic', '0');
	refused('basic', '999');
	refused('basic|1|German', '1');
	page.el('param-profile').value = 'x'.repeat(128);
	page.el('param-count').value = '';
	assert.deepStrictEqual(sentValue(page), ['x'.repeat(128)]);
});

test('a prompt editor needs prompts and a count, else the host asks', () => {
	for (const overrides of [
		{ promptChoices: undefined },
		{ promptChoices: [] },
		{ promptChoices: 'basic' },
		{ defaultCount: undefined },
		{ defaultCount: '3' }
	]) {
		const page = loadPage().init({
			items: [{ type: 'action', id: 'p', label: 'P', parameter: 'llm_prompt' }],
			promptChoices: PROMPTS,
			defaultCount: 3,
			...overrides
		});
		page.sent();
		page.edit('p');
		assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'p' }]);
	}
});

test('Enter saves a choice and Escape returns to the list', () => {
	for (const parameter of ['llm_prompt', 'llm_vision']) {
		const page = editor(parameter);
		const down = page.press('ArrowDown');
		assert.strictEqual(down.defaultPrevented, false);
		assert.strictEqual(page.press('Enter').defaultPrevented, true);
		assert.strictEqual(page.sent().length, 1, parameter);
		assert.strictEqual(page.press('Escape').defaultPrevented, true);
		assert.strictEqual(page.el('param').hidden, true, parameter);
		assert.deepStrictEqual(page.sent(), []);
	}
});

// ============================================================
// 2/ Vision backend and model
// ============================================================

test('the vision editor offers the backends and starts on the current one', () => {
	const page = editor('llm_vision', 'cerebras|llama');
	assert.strictEqual(page.el('param-vision').hidden, false);
	assert.strictEqual(page.el('param-choice').hidden, true);
	assert.strictEqual(page.el('param-input').hidden, true);
	assert.strictEqual(page.el('param-prompt').textContent, '');
	assert.strictEqual(page.document.activeElement, page.el('param-vision-provider'));
	assert.deepStrictEqual(
		options(page, 'param-vision-provider'),
		BACKENDS.map((b) => ['OPTION', b.value, b.label])
	);
	assert.strictEqual(value(page, 'param-vision-provider'), 'cerebras');
	assert.strictEqual(value(page, 'param-vision-model'), 'llama');
	assert.strictEqual(page.el('param-vision-model').placeholder, 'Model needed');
	assert.deepStrictEqual(sentValue(page), ['cerebras|llama']);
});

test('an unknown or absent backend starts on the first, without a model', () => {
	for (const stored of [undefined, 'gone|llama', 'local', 'bad value|x']) {
		const page = editor('llm_vision', stored);
		assert.strictEqual(value(page, 'param-vision-provider'), 'local', String(stored));
		assert.strictEqual(value(page, 'param-vision-model'), '', String(stored));
		assert.strictEqual(page.el('param-vision-model').placeholder, 'Default: qwen');
		assert.deepStrictEqual(sentValue(page), ['local']);
	}
});

test('a backend without a default needs a model, its spaces trimmed', () => {
	const page = editor('llm_vision', 'cerebras');
	assert.deepStrictEqual(sentValue(page), []);
	assert.strictEqual(refusal(page), 'Bad vision');
	page.el('param-vision-model').value = '  llama  ';
	assert.deepStrictEqual(sentValue(page), ['cerebras|llama']);
});

test('a vision value the drivers would refuse is refused', () => {
	const page = editor('llm_vision', 'local');
	const send = (model) => {
		page.el('param-vision-model').value = model;
		return sentValue(page);
	};
	assert.deepStrictEqual(send('é'.repeat(200)), ['local|' + 'é'.repeat(200)]);
	assert.deepStrictEqual(send('x'.repeat(201)), []);
	assert.deepStrictEqual(send('a|b'), []);
	assert.deepStrictEqual(send('a\u007fb'), []);
	assert.deepStrictEqual(send('\u00a0a'), []);
	page.el('param-vision-provider').value = 'Bad';
	assert.deepStrictEqual(send('a'), []);
});

test('each backend keeps its own unsaved model when switching', () => {
	const page = editor('llm_vision', 'cerebras|llama');
	const provider = page.el('param-vision-provider');
	const model = page.el('param-vision-model');
	const choose = (id) => {
		provider.value = id;
		provider.dispatch('change', {});
	};
	choose('local');
	assert.strictEqual(model.value, '');
	assert.strictEqual(model.placeholder, 'Default: qwen');
	model.value = 'mine';
	choose('cerebras');
	assert.strictEqual(model.value, 'llama');
	assert.strictEqual(model.placeholder, 'Model needed');
	choose('local');
	assert.strictEqual(model.value, 'mine');
});

test('the model hint is empty without its words', () => {
	const parameterStrings = {
		...PARAMETER_STRINGS,
		visionModelDefault: undefined,
		visionModelRequired: undefined
	};
	const page = editor('llm_vision', 'local', { parameterStrings });
	assert.strictEqual(page.el('param-vision-model').placeholder, 'qwen');
	page.el('param-vision-provider').value = 'cerebras';
	page.el('param-vision-provider').dispatch('change', {});
	assert.strictEqual(page.el('param-vision-model').placeholder, '');
});

test('a vision editor needs backends, else the host asks', () => {
	for (const visionChoices of [undefined, [], 'local']) {
		const page = loadPage().init({
			items: [{ type: 'action', id: 'v', label: 'V', parameter: 'llm_vision' }],
			visionChoices
		});
		page.sent();
		page.edit('v');
		assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'v' }]);
	}
});
