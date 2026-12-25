// tools/test/ui-pages/pages/prompt-editor-host.test.cjs

/**
 * ==============================================================================
 * MODULE: Prompt Editor Host Contract Behaviour
 * DESCRIPTION:
 * Runs the real editor script: the messages it posts, the initialization it
 * accepts or refuses, and what Save and Cancel send.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage } = require('../support/mutation-prompt-editor-page.cjs');

const REQUIRED = 'Name and prompt are required';

let passed = 0;
/** Runs one case on a fresh page. */
function test(name, run) {
	try {
		const page = loadPage();
		page.context._i18n_strings = { 'prompt_editor.required_fields': REQUIRED };
		assert.deepEqual(page.messages.splice(0), [{ action: 'ready' }]);
		run(page);
	} catch (error) {
		console.error('FAILED: ' + name);
		throw error;
	}
	passed++;
}

/** An initialization payload. */
function payload(epoch, over = {}) {
	return {
		edit_id: 'edit-' + epoch,
		epoch,
		title: 'Title ' + epoch,
		name: 'Name ' + epoch,
		mode: 'batch',
		prompt: 'Prompt {n}\n' + epoch,
		...over
	};
}

/** The context Cancel echoes, which is the one the page adopted. */
function echoed(page) {
	page.context.doCancel();
	const [message] = page.messages.splice(0);
	assert.equal(message.action, 'cancel');
	return [message.edit_id, message.epoch];
}

const shown = (page) => page.byId('title').textContent;

test('before any init, Cancel sends the empty context', (page) => {
	page.context.doCancel();
	assert.deepEqual(page.messages, [{ action: 'cancel', edit_id: '', epoch: 0 }]);
});

test('a context is read only from a string id and a positive safe epoch', (page) => {
	const read = (data) => {
		const context = page.context.readPromptContext(data);
		assert.equal(Object.isFrozen(context), true);
		return [context.edit_id, context.epoch, Object.keys(context).length];
	};
	assert.deepEqual(read({ edit_id: 'a', epoch: 1 }), ['a', 1, 2]);
	for (const data of [
		null,
		undefined,
		{},
		{ edit_id: 5, epoch: 1 },
		{ edit_id: 'a', epoch: 0 },
		{ edit_id: 'a', epoch: -1 },
		{ edit_id: 'a', epoch: 1.5 },
		{ edit_id: 'a', epoch: '1' },
		{ edit_id: 'a', epoch: 2 ** 53 }
	]) {
		assert.deepEqual(read(data), ['', 0, 2], JSON.stringify(data));
	}
});

test('init paints the profile and focuses the name after a short delay', (page) => {
	page.fill(page.text('left over'));
	page.placeholder.style.display = 'stale';
	page.context.init(payload(1));
	assert.equal(shown(page), 'Title 1');
	assert.equal(page.document.title, 'Title 1');
	assert.equal(page.byId('p-name').value, 'Name 1');
	assert.equal(page.byId('p-mode').value, 'batch');
	assert.deepEqual(page.contents(), ['Prompt ', '[n]', '<br>', '1']);
	assert.equal(page.placeholder.style.display, 'none');
	assert.equal(page.byId('p-name').focusCount, 0);
	assert.deepEqual(
		page.timers.map((timer) => timer.delay),
		[100]
	);
	page.timers[0].run();
	assert.equal(page.byId('p-name').focusCount, 1);
	assert.deepEqual(echoed(page), ['edit-1', 1]);
});

test('an empty prompt shows the placeholder', (page) => {
	page.context.init(payload(1, { prompt: '' }));
	assert.equal(page.placeholder.style.display, 'block');
	assert.deepEqual(page.contents(), ['']);
});

test('only a newer epoch repaints', (page) => {
	page.context.init(payload(2));
	for (const [epoch, over] of [
		[2, { title: 'duplicate' }],
		[1, { title: 'older' }],
		[0, { title: 'legacy after epochs' }]
	]) {
		page.context.init(payload(epoch, over));
		assert.equal(shown(page), 'Title 2');
		assert.deepEqual(echoed(page), ['edit-2', 2]);
	}
	page.context.init(payload(3));
	assert.equal(shown(page), 'Title 3');
	assert.deepEqual(echoed(page), ['edit-3', 3]);
});

test('a legacy host initializes once, then an epoch takes over', (page) => {
	const legacy = { title: 'Legacy', name: 'n', mode: 'parallel', prompt: 'p' };
	page.context.init(legacy);
	assert.equal(shown(page), 'Legacy');
	page.context.init({ ...legacy, title: 'again' });
	assert.equal(shown(page), 'Legacy');
	assert.deepEqual(echoed(page), ['', 0]);
	page.context.init(payload(1));
	assert.equal(shown(page), 'Title 1');
});

test('Save sends the trimmed name, the mode and the untrimmed prompt', (page) => {
	page.context.init(payload(4));
	page.byId('p-name').value = '  Mine  ';
	page.fill(page.text(' keep '), page.context.makeChip('n'), page.element('br'));
	page.context.doSave();
	page.byId('p-mode').value = 'parallel';
	page.context.doSave();
	const saved = {
		action: 'save',
		edit_id: 'edit-4',
		epoch: 4,
		name: 'Mine',
		batch: true,
		prompt: ' keep {n}\n'
	};
	assert.deepEqual(page.messages, [saved, { ...saved, batch: false }]);
	assert.deepEqual(page.alerts, []);
});

test('Save refuses a blank name or a blank prompt', (page) => {
	for (const [name, prompt] of [
		['   ', 'text'],
		['name', ' \n\t '],
		['', '']
	]) {
		page.byId('p-name').value = name;
		page.fill(page.text(prompt));
		page.context.doSave();
	}
	assert.deepEqual(page.alerts, [REQUIRED, REQUIRED, REQUIRED]);
	assert.deepEqual(page.messages, []);
});

test('Escape anywhere on the page cancels, other keys do not', (page) => {
	page.fire(page.byId('p-name'), 'keydown', { key: 'a' });
	assert.deepEqual(page.messages, []);
	page.fire(page.byId('p-name'), 'keydown', { key: 'Escape' });
	page.fire(page.editor, 'keydown', { key: 'Escape' });
	assert.equal(page.messages.length, 2);
	assert.equal(page.messages[0].action, 'cancel');
});

test('Escape that ends a composition does not cancel', (page) => {
	const escape = (init) => page.fire(page.byId('p-name'), 'keydown', { key: 'Escape', ...init });
	escape({ isComposing: true });
	escape({ keyCode: 229 });
	page.fire(page.document, 'compositionstart');
	escape();
	assert.deepEqual(page.messages, []);
	page.fire(page.document, 'compositionend');
	escape();
	assert.equal(page.messages.length, 1);
});

console.log(`Prompt editor host contract: ${passed} cases passed.`);
assert.equal(passed, 10);
