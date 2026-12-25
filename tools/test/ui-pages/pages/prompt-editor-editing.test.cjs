// tools/test/ui-pages/pages/prompt-editor-editing.test.cjs

/**
 * ==============================================================================
 * MODULE: Prompt Editor Editing Behaviour
 * DESCRIPTION:
 * Runs the real editor script: token parsing, serialization, the placeholder,
 * line breaks, chips, typed tokens, deletion, paste and the caret ejector.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage } = require('../support/mutation-prompt-editor-page.cjs');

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

/** The nodes parseToNodes returns, described. */
function parsed(page, value) {
	return Array.from(page.context.parseToNodes(value), (node) =>
		node.nodeType === 3 ? node.textContent : node.tagName === 'BR' ? '<br>' : node.textContent + '!'
	);
}

test('a chip is a non-editable var naming its token', (page) => {
	const chip = page.context.makeChip('Context');
	assert.equal(chip.tagName, 'VAR');
	assert.equal(chip.className, 'token-chip');
	assert.equal(chip.contentEditable, 'false');
	assert.equal(chip.dataset.token, 'Context');
	assert.equal(chip.textContent, '{Context}');
});

test('empty input gives one empty text node', (page) => {
	for (const value of ['', null, undefined]) assert.deepEqual(parsed(page, value), ['']);
});

test('every template token becomes a chip, whatever its case', (page) => {
	for (const token of ['context', 'n', 'min_words', 'max_words', 'language']) {
		assert.deepEqual(parsed(page, `{${token}}`), [`{${token}}!`]);
		const upper = token.toUpperCase();
		assert.deepEqual(parsed(page, `{${upper}}`), [`{${upper}}!`]);
	}
});

test('text, breaks and tokens split into exact nodes without empty leftovers', (page) => {
	assert.deepEqual(parsed(page, 'plain'), ['plain']);
	assert.deepEqual(parsed(page, '{n}{n}'), ['{n}!', '{n}!']);
	assert.deepEqual(parsed(page, '\n\n'), ['<br>', '<br>']);
	assert.deepEqual(parsed(page, 'a\n{context} b'), ['a', '<br>', '{context}!', ' b']);
	assert.deepEqual(parsed(page, 'x {other} y'), ['x ', '{other}', ' y']);
	assert.deepEqual(parsed(page, '{}'), ['{}']);
	assert.deepEqual(parsed(page, '{a\nb}'), ['{a', '<br>', 'b}']);
	assert.deepEqual(parsed(page, '{n} tail'), ['{n}!', ' tail']);
});

test('serialization reads text, chips, breaks and foreign nodes', (page) => {
	const chip = page.context.makeChip('n');
	chip.textContent = 'shown differently';
	const nodes = [
		page.text('a'),
		chip,
		page.element('br'),
		page.element('div', page.text('b')),
		{ nodeType: 8, textContent: 'c' },
		{ nodeType: 10, textContent: null }
	];
	assert.equal(page.context.serializeEditor({ childNodes: nodes }), 'a{n}\nbc');
	assert.equal(page.context.serializeEditor({ childNodes: [] }), '');
});

test('the placeholder shows only for an editor with no text and no chip', (page) => {
	const check = (...children) => {
		page.fill(...children);
		page.placeholder.style.display = 'unset';
		page.context.checkPlaceholder();
		return page.placeholder.style.display;
	};
	assert.equal(check(), 'block');
	assert.equal(check(page.text('')), 'block');
	assert.equal(check(page.element('br')), 'block');
	assert.equal(check(page.text('a')), 'none');
	assert.equal(check(page.element('var')), 'none');
	assert.equal(check(page.context.makeChip('n')), 'none');
});

/** Marks the placeholder so that a later check is visible. */
function stale(page) {
	page.placeholder.style.display = 'stale';
}

test('a break splits the text at the caret and leaves the caret after it', (page) => {
	const [node] = page.fill(page.text('abcd'));
	page.select(node, 2);
	stale(page);
	page.context.insertBrAtCursor();
	assert.deepEqual(page.contents(), ['ab', '<br>', 'cd']);
	assert.deepEqual(page.caret(), [page.editor, 2]);
	assert.equal(page.editor.focusCount, 1);
	assert.equal(page.placeholder.style.display, 'none');
});

test('a break replaces the selected text', (page) => {
	const [node] = page.fill(page.text('abcd'));
	page.select(node, 1, 3);
	page.context.insertBrAtCursor();
	assert.deepEqual(page.contents(), ['a', '<br>', 'd']);
});

test('a break at the end of an element gets an empty text node for the caret', (page) => {
	const inner = page.element('div', page.element('br'));
	page.fill(inner);
	page.select(inner, 1);
	page.context.insertBrAtCursor();
	assert.deepEqual(page.contents(inner), ['<br>', '<br>', '']);
	assert.deepEqual(page.caret(), [inner, 2]);
	assert.deepEqual(page.contents(), ['<div>']);
});

/** Selections that do not sit in the editor. */
const OUTSIDE = {
	'no selection object': (page) => (page.context.getSelection = () => null),
	'an empty selection': () => {},
	'a caret elsewhere': (page) => page.select(page.byId('title'), 0)
};

for (const [name, arrange] of Object.entries(OUTSIDE)) {
	test(`a break is appended with ${name}`, (page) => {
		page.fill(page.text('ab'));
		arrange(page);
		stale(page);
		page.context.insertBrAtCursor();
		assert.deepEqual(page.contents(), ['ab', '<br>', '']);
		assert.deepEqual(page.byId('title').childNodes, []);
		assert.equal(page.placeholder.style.display, 'none');
	});

	test(`a chip is appended with ${name}`, (page) => {
		arrange(page);
		stale(page);
		page.context.insertChipAtCursor('n');
		assert.deepEqual(page.contents(), ['[n]']);
		assert.deepEqual(page.byId('title').childNodes, []);
		assert.equal(page.editor.focusCount, 1);
		assert.equal(page.placeholder.style.display, 'none');
		if (name !== 'no selection object') assert.deepEqual(page.caret(), [page.editor, 1]);
	});
}

test('a chip replaces the selected text and takes the caret after it', (page) => {
	const [node] = page.fill(page.text('abcd'));
	page.select(node, 1, 3);
	stale(page);
	page.context.insertChipAtCursor('language');
	assert.deepEqual(page.contents(), ['a', '[language]', 'd']);
	assert.deepEqual(page.caret(), [page.editor, 2]);
	assert.equal(page.placeholder.style.display, 'none');
});

test('a typed token becomes a chip where it was typed', (page) => {
	for (const token of ['context', 'n', 'MIN_words', 'max_words', 'language']) {
		const [node] = page.fill(page.text(`ab{${token}}cd`));
		page.select(node, token.length + 4);
		stale(page);
		page.context.tryConvertToken(page.editor);
		assert.deepEqual(page.contents(), ['ab', `[${token}]`, 'cd']);
		assert.deepEqual(page.caret(), [page.editor, 2]);
		assert.equal(page.placeholder.style.display, 'none');
	}
});

test('nothing converts without a caret right after a known token', (page) => {
	const run = () => page.context.tryConvertToken(page.editor);
	page.context.getSelection = () => null;
	run();
	page.context.getSelection = () => page.document.selection;
	run();
	const [node] = page.fill(page.text('{n}x'));
	for (const arrange of [() => page.select(node, 4), () => page.select(node, 3, 4)]) {
		arrange();
		run();
		assert.deepEqual(page.contents(), ['{n}x']);
	}
	page.type('{other}');
	run();
	assert.deepEqual(page.contents(), ['{other}']);
	page.fill(page.text('{n}'), page.element('br'), page.element('br'));
	page.select(page.editor, 3);
	run();
	assert.deepEqual(page.contents(), ['{n}', '<br>', '<br>']);
});

/** Presses Backspace at a caret and returns the event. */
function backspace(page, node, offset, endOffset) {
	page.select(node, offset, endOffset);
	stale(page);
	return page.fire(page.editor, 'keydown', { key: 'Backspace' });
}

/** A Backspace that left the content alone. */
function untouched(page, event, expected) {
	assert.equal(event.defaultPrevented, false);
	assert.deepEqual(page.contents(), expected);
	assert.equal(page.placeholder.style.display, 'stale');
}

test('another key leaves the chip before the caret', (page) => {
	page.fill(page.context.makeChip('n'));
	page.select(page.editor, 1);
	stale(page);
	untouched(page, page.fire(page.editor, 'keydown', { key: 'a' }), ['[n]']);
});

test('Backspace after a chip in the editor removes the whole chip', (page) => {
	page.fill(page.context.makeChip('n'));
	const event = backspace(page, page.editor, 1);
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(page.contents(), []);
	assert.equal(page.placeholder.style.display, 'block');
});

test('Backspace at the start of the text after a chip removes the chip', (page) => {
	const [, node] = page.fill(page.context.makeChip('n'), page.text('ab'));
	const event = backspace(page, node, 0);
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(page.contents(), ['ab']);
	assert.equal(page.placeholder.style.display, 'none');
});

test('Backspace leaves anything that is not a chip to the browser', (page) => {
	page.fill(page.text('a'), page.element('br'));
	untouched(page, backspace(page, page.editor, 1), ['a', '<br>']);
	untouched(page, backspace(page, page.editor, 2), ['a', '<br>']);
	untouched(page, backspace(page, page.editor, 0), ['a', '<br>']);
	for (const before of [page.element('br'), page.text('x')]) {
		const node = page.text('ab');
		page.fill(before, node);
		const expected = page.contents();
		untouched(page, backspace(page, node, 0), expected);
	}
	const [first] = page.fill(page.text('ab'));
	untouched(page, backspace(page, first, 0), ['ab']);
});

test('Backspace inside text or over a selection keeps the chip', (page) => {
	const [, node] = page.fill(page.context.makeChip('n'), page.text('ab'));
	untouched(page, backspace(page, node, 1), ['[n]', 'ab']);
	untouched(page, backspace(page, node, 0, 1), ['[n]', 'ab']);
	untouched(page, backspace(page, page.editor, 1, 2), ['[n]', 'ab']);
});

test('Backspace at the start of a nested element keeps the chip before it', (page) => {
	const inner = page.element('div', page.text('a'));
	page.fill(page.context.makeChip('n'), inner);
	untouched(page, backspace(page, inner, 0), ['[n]', '<div>']);
});

test('Backspace without a selection does nothing', (page) => {
	page.fill(page.context.makeChip('n'));
	for (const selection of [null, page.document.selection]) {
		page.context.getSelection = () => selection;
		stale(page);
		untouched(page, page.fire(page.editor, 'keydown', { key: 'Backspace' }), ['[n]']);
	}
});

/** Pastes plain text through the event's clipboard. */
function paste(page, value) {
	const clipboardData = { getData: (kind) => (kind === 'text/plain' ? value : '<b>rich</b>') };
	stale(page);
	return page.fire(page.editor, 'paste', { clipboardData });
}

test('paste replaces the selection with parsed nodes and ends the caret after them', (page) => {
	const [node] = page.fill(page.text('abcd'));
	page.select(node, 1, 3);
	const event = paste(page, 'x {n}\ny');
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(page.contents(), ['a', 'x ', '[n]', '<br>', 'y', 'd']);
	assert.deepEqual(page.caret(), [page.editor, 5]);
	assert.equal(page.placeholder.style.display, 'none');
});

test('paste falls back to the window clipboard', (page) => {
	page.context.clipboardData = { getData: (kind) => (kind === 'text/plain' ? 'old' : '') };
	stale(page);
	page.fire(page.editor, 'paste');
	assert.deepEqual(page.contents(), ['old']);
	assert.equal(page.placeholder.style.display, 'none');
});

test('paste without a selection appends the raw text', (page) => {
	for (const selection of [null, page.document.selection]) {
		page.context.getSelection = () => selection;
		page.fill(page.text('a'));
		paste(page, '{n}');
		assert.deepEqual(page.contents(), ['a', '{n}']);
		assert.equal(page.placeholder.style.display, 'none');
	}
});

test('an empty clipboard keeps the selected text', (page) => {
	const [node] = page.fill(page.text('abcd'));
	page.select(node, 1, 3);
	const event = paste(page, '');
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(page.contents(), ['abcd']);
	assert.equal(page.placeholder.style.display, 'stale');
});

/** A chip in the editor, its inner text node, and a selectionchange. */
function chipped(page) {
	const chip = page.context.makeChip('n');
	page.fill(page.text('a'), chip, page.text('b'));
	return chip;
}
const moved = (page) => page.fire(page.document, 'selectionchange');

test('a caret inside a chip is ejected after it', (page) => {
	const chip = chipped(page);
	for (const [node, offset] of [
		[chip.childNodes[0], 1],
		[chip, 0]
	]) {
		page.select(node, offset);
		moved(page);
		assert.deepEqual(page.caret(), [page.editor, 2]);
	}
});

test('the caret ejector leaves every other selection alone', (page) => {
	const chip = chipped(page);
	const inner = chip.childNodes[0];
	const stays = (node, offset, endOffset = offset) => {
		const range = page.select(node, offset, endOffset);
		moved(page);
		assert.equal(page.document.selection.range, range);
		assert.equal(range.startContainer, node);
		assert.equal(range.startOffset, offset);
	};
	stays(inner, 0, 2);
	stays(page.editor.childNodes[0], 1);
	stays(page.editor, 1);
	stays(page.text('detached'), 0);
	stays(page.document, 0);
	page.select(inner, 1);
	page.fire(page.document, 'compositionstart');
	moved(page);
	assert.deepEqual(page.caret(), [inner, 1]);
	page.fire(page.document, 'compositionend');
	moved(page);
	assert.deepEqual(page.caret(), [page.editor, 2]);
});

test('the caret ejector tolerates a missing selection', (page) => {
	moved(page);
	page.context.getSelection = () => null;
	moved(page);
	assert.equal(page.document.selection.range, null);
});

console.log(`Prompt editor editing: ${passed} cases passed.`);
assert.equal(passed, 32);
