// tools/test/test-mutation-editor-tools-template.cjs

/**
 * ==============================================================================
 * MODULE: Editor — The Template Tools of the Form
 * DESCRIPTION:
 * Runs the real editor page: a « Transform text » function goes into the
 * variable at the caret, its sample line follows the caret, other results make
 * the entry a template, and the shortcut the user presses becomes a {key:...}.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

/** A page with the form of a new hotstring and its variables panel built. */
function opened(more = {}) {
	const page = openEditor(payload([section('one', [entry('abc', 'hello')])], more));
	page.click('.btn-add');
	page.wait(1000);
	return page;
}

/** Writes a template in the replacement field. */
function template(page, text) {
	page.tick('#cb-template', true);
	page.type('#e-out', text);
}

const field = (page) => page.run("serializeEditor(document.getElementById('e-out'), true)");
const count = (page) => page.text('#tpl-count');
const needs = (page) => page.t('hotstring_template.transform_needs');

/** Puts the caret in the first text of the field, or in another node. */
function caret(page, offset, node = page.$('#e-out').firstChild) {
	const range = page.document.createRange();
	range.setStart(node, offset);
	range.setEnd(node, offset);
	const selection = page.context.getSelection();
	selection.removeAllRanges();
	selection.addRange(range);
	page.document.dispatchEvent(new page.context.Event('selectionchange'));
}

const selected = (page) => page.context.getSelection().toString();
const transform = (page, id) => page.click(`[data-item="filter:${id}"]`);
const sample = (page, id) => page.$(`[data-transform="${id}"]`);
const openPanel = (page) => (page.$('#tpl-panel').open = true);

// A function goes into the variable the caret is in or right after, and the
// caret ends after the tag.
for (const offset of [5, 14]) {
	const page = opened();
	template(page, 'Hi {clipboard} you');
	caret(page, offset + 0);
	transform(page, 'upper');
	assert.equal(field(page), 'Hi {clipboard|upper} you', `offset ${offset}`);
}

// A function with a value to fill selects that value.
{
	const page = opened();
	template(page, '{clipboard}');
	caret(page, 11);
	transform(page, 'line');
	assert.equal(field(page), '{clipboard|line:2}');
	assert.equal(selected(page), '2');
}

// Without a variable at the caret, or outside a template, it says one is needed.
for (const [name, prepare] of [
	['no caret yet', (page) => template(page, '{clipboard}')],
	[
		'plain text',
		(page) => {
			template(page, 'words');
			caret(page, 2);
		}
	],
	[
		'template box cleared',
		(page) => {
			page.type('#e-out', '{clipboard}');
			caret(page, 3);
		}
	],
	[
		'field rewritten since',
		(page) => {
			template(page, '{clipboard}');
			caret(page, 3);
			page.type('#e-out', '{date}');
		}
	],
	[
		'caret on an element',
		(page) => {
			template(page, '{clipboard}');
			caret(page, 1, page.$('#e-out'));
		}
	]
]) {
	const page = opened();
	prepare(page);
	const before = page.$('#e-out').textContent;
	transform(page, 'upper');
	assert.equal(page.$('#e-out').textContent, before, name);
	assert.equal(count(page), needs(page), name);
}

// A caret outside the field, or a lost selection, keeps the last one.
{
	const page = opened();
	template(page, '{clipboard}');
	caret(page, 3);
	page.type('#e-trig', 'abc');
	caret(page, 1, page.$('#e-trig').firstChild);
	page.context.getSelection().removeAllRanges();
	page.document.dispatchEvent(new page.context.Event('selectionchange'));
	transform(page, 'upper');
	assert.equal(field(page), '{clipboard|upper}');
}

// With the panel open, each function shows what it gives on that variable, and
// its own example again elsewhere.
{
	const page = opened();
	const line = sample(page, 'upper');
	const example = line.textContent;
	template(page, '{clipboard} x');
	caret(page, 3);
	assert.equal(line.textContent, example, 'a closed panel is left alone');
	openPanel(page);
	caret(page, 3);
	const shown = line.textContent;
	assert.ok(shown.startsWith(`${page.t('hotstring_template.preview_label')} `), shown);
	const label = page.t('hotstring_template.preview_label');
	const [before, after] = shown.slice(label.length + 1).split(' → ');
	assert.equal(after, before.toUpperCase());
	assert.notEqual(after, before);
	caret(page, 13);
	assert.equal(line.textContent, example);
}

/** Adds a result and writes it. */
function addResult(page, text) {
	page.click('#results-add');
	if (text !== undefined) {
		const area = page.$(`#result-${page.all('.result-row').length - 1}`);
		area.value = text;
		page.input(area);
	}
}
const box = (page) => page.$('#cb-template');
const under = (page, index) => page.text(`#result-err-${index}`);

// Several results are a template: the box is ticked for the user and stays so.
{
	const page = opened();
	page.run("setEditorContent(document.getElementById('e-out'), 'first{Enter}line', false)");
	assert.equal(box(page).checked, false);
	addResult(page);
	assert.equal(box(page).checked, true);
	assert.equal(box(page).disabled, true);
	assert.equal(field(page), 'first{enter}line', 'the field is read as a template');
	assert.equal(page.text('#desc-template'), page.t('editor.hotstrings.results.needs_template'));
	assert.equal(page.$('#result-up-0').title, page.t('editor.hotstrings.results.up', { '{n}': 2 }));
	page.click('#result-remove-0');
	assert.equal(box(page).disabled, false);
	assert.equal(box(page).checked, true);
	assert.equal(page.text('#desc-template'), page.t('editor.hotstrings.desc_template_on'));
}

// A box already ticked is not toggled again, and twenty results is the most.
{
	const page = opened();
	template(page, 'one');
	for (let i = 0; i < 19; i += 1) addResult(page, `r${i}`);
	assert.equal(page.$('#results-add').disabled, true);
	assert.equal(page.all('.result-row').length, 19);
	assert.equal(box(page).checked, true);
	assert.equal(field(page), 'one');
}

// « Up » on the second result swaps it with the replacement field.
{
	const page = opened();
	template(page, 'one');
	addResult(page, 'two{enter}lines');
	page.click('#result-up-0');
	assert.equal(field(page), 'two{enter}lines');
	assert.equal(page.$('#result-0').value, 'one');
	assert.equal(page.$('#tpl-preview-text').textContent.includes('two'), true, 'preview follows');
}

// A text that cannot be one of several results says why in plain words.
{
	const page = opened();
	template(page, 'one');
	addResult(page, '{nope}');
	const refusal = (code) =>
		page.run(
			`templateModel().describeRefusal(templateModel().validate(${JSON.stringify(code)}, 'linux'), _t)`
		);
	assert.equal(under(page, 0), refusal('{nope}'));
	assert.notEqual(under(page, 0), '');
	const draw = page.$('#result-0');
	draw.value = '{random:#greetings}';
	page.input(draw);
	assert.equal(
		under(page, 0),
		page.run(
			"templateModel().describeRefusal({ reason: 'not_whole_output', pos: 1, name: 'random' }, _t)"
		)
	);
	assert.notEqual(under(page, 0), '');
	draw.value = 'fine';
	page.input(draw);
	assert.equal(under(page, 0), '');
}

// On a host that cannot run templates yet, the box stays off.
{
	const page = opened();
	page.run("HOTSTRING_TEMPLATE_REGISTRY.pending_executors = { linux: 'linux_pending' }");
	page.run('resultsForm().fill({})');
	assert.equal(box(page).disabled, true);
}

const capture = (page) => page.$('#tpl-chord-capture');
const out = (page) => page.text('#tpl-chord-out');
const insert = (page, which) => page.$(`#tpl-chord-${which}`);
const idle = (page) => page.t('hotstring_template.chord_capture');
const waiting = (page) => page.t('hotstring_template.chord_waiting');
const press = (page, key, code, mods = {}) => page.key(key, { code, ...mods }, '#e-out');

// The shortcut pressed while waiting is written for this system and for all.
{
	const page = opened();
	assert.equal(insert(page, 'specific').disabled, true);
	page.click('#tpl-chord-capture');
	assert.equal(capture(page).textContent, waiting(page));
	for (const name of ['Control', 'Shift', 'Alt', 'Meta', 'AltGraph'])
		assert.equal(press(page, name, `${name}Left`, { ctrlKey: true }).defaultPrevented, false, name);
	assert.equal(out(page), '');
	const event = press(page, 'a', 'KeyA', { ctrlKey: true });
	assert.equal(event.defaultPrevented, true);
	assert.equal(out(page), 'ctrl+a (mod+a)');
	assert.equal(insert(page, 'specific').disabled, false);
	assert.equal(insert(page, 'portable').disabled, false);
	assert.equal(capture(page).textContent, idle(page), 'it stops after one shortcut');
	assert.equal(press(page, 'b', 'KeyB', { ctrlKey: true }).defaultPrevented, false);
	assert.equal(out(page), 'ctrl+a (mod+a)');

	page.click('#tpl-chord-specific');
	assert.equal(field(page), '{key:ctrl+a}');
	page.click('#tpl-chord-portable');
	assert.equal(field(page), '{key:ctrl+a}{key:mod+a}');
	assert.equal(box(page).checked, true);
}

// A shortcut that reads the same everywhere offers only one spelling.
{
	const page = opened();
	page.click('#tpl-chord-capture');
	press(page, 'a', 'KeyA', { altKey: true });
	assert.equal(out(page), 'alt+a');
	assert.equal(insert(page, 'specific').disabled, false);
	assert.equal(insert(page, 'portable').disabled, true);
}

// A key the language does not name keeps waiting; Escape alone gives up, and the
// dialog does not close on it.
{
	const page = opened();
	page.click('#tpl-chord-capture');
	press(page, '?', 'Unknown', { ctrlKey: true });
	assert.equal(out(page), page.t('hotstring_template.chord_unknown'));
	assert.equal(capture(page).textContent, waiting(page));
	const escape = press(page, 'Escape', 'Escape');
	assert.equal(escape.defaultPrevented, true);
	assert.equal(capture(page).textContent, idle(page));
	assert.equal(page.$('#entry-modal').classList.contains('on'), true);
	assert.equal(press(page, 'a', 'KeyA', { ctrlKey: true }).defaultPrevented, false);
}

// Escape with a modifier is a shortcut like another.
for (const mod of ['ctrlKey', 'altKey', 'shiftKey', 'metaKey']) {
	const page = opened();
	page.click('#tpl-chord-capture');
	press(page, 'Escape', 'Escape', { [mod]: true });
	assert.match(out(page), /escape/, mod);
}

// A second click, or leaving the button, gives up.
{
	const page = opened();
	page.click('#tpl-chord-capture');
	page.click('#tpl-chord-capture');
	assert.equal(capture(page).textContent, idle(page));
	assert.equal(press(page, 'a', 'KeyA').defaultPrevented, false);
	page.click('#tpl-chord-capture');
	capture(page).focus();
	capture(page).blur();
	assert.equal(capture(page).textContent, idle(page));
	assert.equal(press(page, 'a', 'KeyA').defaultPrevented, false);
	capture(page).textContent = 'untouched';
	capture(page).focus();
	capture(page).blur();
	assert.equal(capture(page).textContent, 'untouched', 'leaving an idle button changes nothing');
	// Nothing to insert before a shortcut was read.
	insert(page, 'specific').disabled = false;
	insert(page, 'portable').disabled = false;
	page.click('#tpl-chord-specific');
	page.click('#tpl-chord-portable');
	assert.equal(field(page), '');
}

console.log('[OK] the template tools transform, repeat and read shortcuts.');
