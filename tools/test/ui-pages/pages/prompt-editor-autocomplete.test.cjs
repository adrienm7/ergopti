// tools/test/ui-pages/pages/prompt-editor-autocomplete.test.cjs

/**
 * ==============================================================================
 * MODULE: Prompt Editor Autocomplete Behaviour
 * DESCRIPTION:
 * Runs the real editor script: the suggestion list, its keyboard and pointer
 * use, the composition guards and the events that open or close it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage } = require('../support/mutation-prompt-editor-page.cjs');

const ALL = ['context', 'n', 'min_words', 'max_words', 'language'];

let passed = 0;
/** Runs one case on a fresh page. */
function test(name, run) {
	try {
		run(loadPage());
	} catch (error) {
		console.error('FAILED: ' + name);
		throw error;
	}
	passed++;
}

const input = (page, init) => page.fire(page.editor, 'input', init);
const down = (page, key, init) => page.fire(page.editor, 'keydown', { key, ...init });
const up = (page, key, init) => page.fire(page.editor, 'keyup', { key, ...init });

/** Types text and lets the editor react. */
function typed(page, value) {
	const node = page.type(value);
	input(page);
	return node;
}

/** The list is closed and takes no key. */
function closed(page) {
	assert.equal(page.open(), false);
	assert.equal(page.editor.getAttribute('aria-activedescendant'), null);
	const before = page.contents();
	assert.equal(down(page, 'Tab').defaultPrevented, false);
	assert.deepEqual(page.contents(), before);
}

test('nothing is suggested before anything is typed', (page) => closed(page));

test('an opening brace lists every token as an accessible listbox', (page) => {
	const node = page.type('a {');
	page.select(node, 3).rect = { left: 7, bottom: 10 };
	input(page);
	assert.equal(page.open(), true);
	assert.deepEqual(page.options(), ALL);
	page.popup.childNodes.forEach((option, index) => {
		assert.equal(option.tagName, 'LI');
		assert.equal(option.id, 'ac-option-' + index);
		assert.equal(option.className, index === 0 ? 'ac-item active' : 'ac-item');
		assert.equal(option.getAttribute('role'), 'option');
		assert.equal(option.getAttribute('aria-selected'), index === 0 ? 'true' : 'false');
	});
	assert.equal(page.popup.style.left, '7px');
	assert.equal(page.popup.style.top, '14px');
	assert.equal(page.editor.getAttribute('aria-activedescendant'), 'ac-option-0');
});

test('the list keeps only the tokens starting with what was typed', (page) => {
	typed(page, '{');
	typed(page, '{M');
	assert.deepEqual(page.options(), ['min_words', 'max_words']);
	typed(page, '{lang');
	assert.deepEqual(page.options(), ['language']);
	typed(page, '{a');
	closed(page);
});

test('no token matching closes an open list', (page) => {
	typed(page, '{');
	typed(page, '{words');
	closed(page);
});

test('only a caret in text right after a brace suggests', (page) => {
	for (const arrange of [
		() => page.type('{n x'),
		() => page.type('{n} '),
		() => page.type('n'),
		() => page.select(page.type('{'), 0, 1),
		() => page.select(page.type('{x'), 1, 2),
		() => {
			page.fill(page.text('{'));
			page.select(page.editor, 1);
		},
		() => (page.document.selection.range = null),
		() => (page.context.getSelection = () => null)
	]) {
		page.context.getSelection = () => page.document.selection;
		typed(page, '{');
		arrange();
		page.context.checkAc();
		assert.equal(page.open(), false);
		assert.equal(page.editor.getAttribute('aria-activedescendant'), null);
	}
});

test('showing without a selection hides instead', (page) => {
	for (const selection of [null, page.document.selection]) {
		page.context.getSelection = () => page.document.selection;
		typed(page, '{');
		page.document.selection.range = null;
		page.context.getSelection = () => selection;
		page.context.showAc(['n']);
		assert.equal(page.open(), false);
		assert.deepEqual(page.options(), []);
		assert.equal(down(page, 'Tab').defaultPrevented, false);
	}
});

test('hiding works on a page whose popup is gone', (page) => {
	page.popup.parentNode.removeChild(page.popup);
	page.editor.setAttribute('aria-activedescendant', 'x');
	page.context.hideAc();
	assert.equal(page.editor.getAttribute('aria-activedescendant'), null);
	page.fire(page.editor, 'click');
});

test('the arrows move the highlighted suggestion and wrap around', (page) => {
	typed(page, '{');
	const expect = (key, index) => {
		assert.equal(down(page, key).defaultPrevented, true);
		assert.equal(page.active(), index);
		assert.equal(page.editor.getAttribute('aria-activedescendant'), 'ac-option-' + index);
		page.popup.childNodes.forEach((option, i) => {
			assert.equal(option.classList.contains('active'), i === index);
			assert.equal(option.getAttribute('aria-selected'), i === index ? 'true' : 'false');
		});
	};
	expect('ArrowUp', 4);
	expect('ArrowDown', 0);
	expect('ArrowRight', 1);
	expect('ArrowDown', 2);
	expect('ArrowLeft', 1);
	expect('ArrowUp', 0);
	expect('ArrowLeft', 4);
	expect('ArrowRight', 0);
});

for (const key of ['Tab', 'Enter']) {
	test(`${key} applies the highlighted suggestion`, (page) => {
		const node = page.type('a {Mrest');
		page.select(node, 4);
		input(page);
		down(page, 'ArrowDown');
		page.placeholder.style.display = 'stale';
		const event = down(page, key);
		assert.equal(event.defaultPrevented, true);
		assert.deepEqual(page.contents(), ['a ', '[max_words]', 'rest']);
		assert.deepEqual(page.caret(), [page.editor, 2]);
		assert.equal(page.placeholder.style.display, 'none');
		assert.equal(page.open(), false);
		assert.deepEqual(page.messages.slice(1), []);
	});
}

test('a click on a suggestion applies it without taking the focus', (page) => {
	typed(page, '{con');
	const event = page.fire(page.popup.childNodes[0], 'mousedown');
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(page.contents(), ['', '[context]', '']);
	assert.equal(page.open(), false);
});

test('applying without a brace inserts the chip at the caret', (page) => {
	page.type('ab');
	page.context.applyAc('n');
	assert.deepEqual(page.contents(), ['ab', '[n]', '']);
});

test('Escape closes the list without cancelling the editor', (page) => {
	typed(page, '{');
	const event = down(page, 'Escape');
	assert.equal(event.defaultPrevented, true);
	assert.equal(event.stopped, true);
	closed(page);
	assert.deepEqual(page.messages, [{ action: 'ready' }]);
});

test('other keys pass through an open list', (page) => {
	typed(page, '{');
	assert.equal(down(page, 'a').defaultPrevented, false);
	assert.equal(page.open(), true);
	assert.equal(page.active(), 0);
});

for (const modifier of ['metaKey', 'ctrlKey']) {
	test(`${modifier}+Enter saves, even with the list open`, (page) => {
		page.byId('p-name').value = 'P';
		typed(page, '{');
		const event = down(page, 'Enter', { [modifier]: true });
		assert.equal(event.defaultPrevented, true);
		assert.equal(page.messages[1].action, 'save');
		assert.equal(page.messages[1].prompt, '{');
		assert.deepEqual(page.contents(), ['{']);
	});

	test(`${modifier} with another key neither saves nor breaks the line`, (page) => {
		page.byId('p-name').value = 'P';
		page.type('a');
		assert.equal(down(page, 's', { [modifier]: true }).defaultPrevented, false);
		assert.deepEqual(page.messages, [{ action: 'ready' }]);
		assert.deepEqual(page.contents(), ['a']);
	});
}

test('Enter breaks the line', (page) => {
	page.type('a');
	const event = down(page, 'Enter');
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(page.contents(), ['a', '<br>', '']);
	assert.equal(page.messages.length, 1);
});

test('arrows are left to the browser when nothing is suggested', (page) => {
	page.type('ab');
	for (const key of ['ArrowDown', 'ArrowUp', 'ArrowLeft', 'ArrowRight', 'Escape']) {
		assert.equal(down(page, key).defaultPrevented, false);
	}
});

test('input converts a finished token and refreshes the placeholder', (page) => {
	page.placeholder.style.display = 'stale';
	typed(page, '{n}');
	assert.deepEqual(page.contents(), ['', '[n]', '']);
	assert.equal(page.placeholder.style.display, 'none');
	page.fill();
	input(page);
	assert.equal(page.placeholder.style.display, 'block');
});

test('keyup refreshes the list and the placeholder', (page) => {
	page.type('{');
	page.placeholder.style.display = 'stale';
	up(page, 'x');
	assert.equal(page.open(), true);
	assert.equal(page.placeholder.style.display, 'none');
});

test('keyup converts a token only when it closes the brace', (page) => {
	page.type('{n}');
	up(page, 'x');
	assert.deepEqual(page.contents(), ['{n}']);
	up(page, '}');
	assert.deepEqual(page.contents(), ['', '[n]', '']);
});

test('keyup of a navigation key keeps the highlighted suggestion', (page) => {
	typed(page, '{');
	for (const key of ['Tab', 'ArrowDown', 'ArrowUp', 'ArrowLeft', 'ArrowRight', 'Escape', 'Enter']) {
		down(page, 'ArrowDown');
		const index = page.active();
		assert.notEqual(index, 0, key);
		page.placeholder.style.display = 'stale';
		up(page, key);
		assert.equal(page.active(), index, key);
		assert.equal(page.placeholder.style.display, 'stale', key);
		down(page, 'ArrowUp');
	}
	down(page, 'ArrowDown');
	up(page, 'a');
	assert.equal(page.active(), 0, 'another key rebuilds the list');
});

test('a navigation keyup opens the list when nothing is shown yet', (page) => {
	page.type('{');
	up(page, 'ArrowLeft');
	assert.equal(page.open(), true);
});

test('leaving the editor closes the list', (page) => {
	typed(page, '{');
	page.fire(page.editor, 'blur');
	closed(page);
});

test('a click outside closes the list, a click inside keeps it', (page) => {
	typed(page, '{');
	page.fire(page.popup.childNodes[1], 'click');
	assert.equal(page.open(), true);
	page.fire(page.popup, 'click');
	assert.equal(page.open(), true);
	page.fire(page.byId('title'), 'click');
	closed(page);
});

/** The three ways a key or input event says an input method owns the text. */
const COMPOSING = {
	'a composition in progress': (page) => {
		page.fire(page.document, 'compositionstart');
		return {};
	},
	'an event flagged isComposing': () => ({ isComposing: true }),
	'the keyCode 229': () => ({ keyCode: 229 })
};

for (const [name, arrange] of Object.entries(COMPOSING)) {
	test(`${name} is left alone by every key handler`, (page) => {
		page.type('{n}');
		const init = arrange(page);
		if (!('keyCode' in init)) input(page, init);
		up(page, '}', init);
		assert.deepEqual(page.contents(), ['{n}']);
		assert.equal(down(page, 'Enter', init).defaultPrevented, false);
		down(page, 'Escape', init);
		assert.deepEqual(page.contents(), ['{n}']);
		assert.deepEqual(page.messages, [{ action: 'ready' }]);
		page.fire(page.document, 'compositionend');
		up(page, '}');
		assert.deepEqual(page.contents(), ['', '[n]', '']);
	});
}

console.log(`Prompt editor autocomplete: ${passed} cases passed.`);
assert.equal(passed, 30);
