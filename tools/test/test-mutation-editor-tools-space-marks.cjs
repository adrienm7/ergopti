// tools/test/test-mutation-editor-tools-space-marks.cjs

/**
 * ==============================================================================
 * MODULE: Editor — Visible Non-Breaking Spaces
 * DESCRIPTION:
 * Runs the real editor page: a non-breaking space and a narrow one are marked
 * with their glyph and name in the list and in the replacement field, and the
 * saved text keeps the exact character.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const NBSP = '\u00A0';
const NARROW = '\u202F';
const output = `Oui${NBSP}: «${NARROW}non${NARROW}» & <b>${NBSP}`;

const page = openEditor(
	payload([section('one', [entry('q', output), entry('t', `x${NBSP}{date}`, { template: true })])])
);
const nbsp = page.t('editor.hotstrings.space_nbsp');
const narrow = page.t('editor.hotstrings.space_narrow_nbsp');
const read = (marks) =>
	marks.map((mark) => [mark.textContent, mark.dataset.glyph, mark.getAttribute('title')]);

// The list marks each space and shows the text escaped around it.
const [plain, template] = Array.from(page.all('.entry-row .e-out'));
assert.deepEqual(read(Array.from(plain.querySelectorAll('mark.ws'))), [
	[NBSP, '␣', nbsp],
	[NARROW, '˽', narrow],
	[NARROW, '˽', narrow],
	[NBSP, '␣', nbsp]
]);
assert.equal(plain.textContent, output, 'the list keeps the exact characters');
assert.equal(plain.querySelectorAll('b').length, 0);
assert.deepEqual(read(Array.from(template.querySelectorAll('mark.ws'))), [[NBSP, '␣', nbsp]]);

// The field marks them as units one cannot type into.
page.click('.trig-lbl');
page.wait(1000);
const field = page.$('#e-out');
const marks = Array.from(field.querySelectorAll('mark'));
assert.deepEqual(read(marks), [
	[NBSP, '␣', nbsp],
	[NARROW, '˽', narrow],
	[NARROW, '˽', narrow],
	[NBSP, '␣', nbsp]
]);
for (const mark of marks) {
	assert.equal(mark.className, 'ws');
	assert.equal(mark.contentEditable, 'false');
}
assert.equal(field.textContent, output);

// Saving writes the same characters back.
page.run('saveEntry(false)');
assert.equal(page.messages('save').at(-1).sections.one.entries[0].output, output);

// A text is split into its words and marks, in order, with no empty part.
const split = (text) =>
	page.run(`SPACE_MARKS.nodes(${JSON.stringify(text)}).map((n) => [n.nodeType, n.textContent])`);
const pairs = (text) => JSON.parse(JSON.stringify(split(text)));
assert.deepEqual(pairs(`a${NBSP}b`), [
	[3, 'a'],
	[1, NBSP],
	[3, 'b']
]);
assert.deepEqual(pairs(`${NBSP}${NARROW}`), [
	[1, NBSP],
	[1, NARROW]
]);
assert.deepEqual(pairs('plain'), [[3, 'plain']]);
assert.deepEqual(pairs(''), []);

// A plain space is not marked, and the name is escaped in the list.
assert.equal(page.run("SPACE_MARKS.html('a b')"), 'a b');
page.context._i18n_strings['editor.hotstrings.space_nbsp'] = 'a"b';
assert.equal(
	page.run(`SPACE_MARKS.html(${JSON.stringify(NBSP)})`),
	`<mark class="ws" data-glyph="␣" title="a&quot;b">${NBSP}</mark>`
);

console.log('[OK] non-breaking spaces are marked and kept.');
