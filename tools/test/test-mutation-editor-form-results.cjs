// tools/test/test-mutation-editor-form-results.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Other Results Box
 * DESCRIPTION:
 * The « Other results » box (hotstring_editor/results_form.js): what each row
 * shows and names, how results are added, edited, ordered against the
 * replacement field and removed, where the focus goes, what is refused, and
 * what an entry gets back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { miniPage } = require('./lib/mini-page.cjs');

const read = (file) => fs.readFileSync(shared('ui/hotstring_editor', file), 'utf8');
const plain = (value) => JSON.parse(JSON.stringify(value));
const PREFIX = 'editor.hotstrings.results.';

/** The box over a replacement field that holds `first`, filled with `entry`. */
function box(first, entry, { max = 4, refusal } = {}) {
	const { found, sandbox } = miniPage(read('index.html'));
	// Two radios of one group: checking one unchecks the other.
	const radios = {};
	for (const id of ['pick-choose', 'pick-random'])
		Object.defineProperty(
			found[id] || (found[id] = sandbox.document.createElement('input')),
			'checked',
			{
				get: () => radios.on === id,
				set: (on) => on && (radios.on = id)
			}
		);
	vm.createContext(sandbox);
	vm.runInContext(read('results_form.js'), sandbox);
	const state = { first, counts: [], set: [] };
	const form = sandbox.HOTSTRING_RESULTS_FORM.create({
		text: (key, n) => `${key}#${n}`,
		max,
		first: () => state.first,
		setFirst: (text) => {
			state.first = text;
			state.set.push(text);
		},
		refusal: refusal || ((text) => (text.includes('{nope}') ? 'refused ' + text : null)),
		changed: (count) => state.counts.push(count)
	});
	if (entry) form.fill(entry);
	const rows = () => found['results-list'].children;
	const parts = (index) => {
		const [label, field, actions, error] = rows()[index].children;
		const [up, down, remove] = actions.children;
		return { item: rows()[index], label, field, actions, up, down, remove, error };
	};
	const saved = () => {
		const result = {};
		form.read(result);
		return plain(result);
	};
	const click = (index, button) => parts(index)[button].listeners.click();
	const add = () => found['results-add'].listeners.click();
	const write = (index, text) => {
		parts(index).field.value = text;
		parts(index).field.listeners.input();
	};
	const texts = () => saved().alternatives || [];
	const focused = () => found.focused && found.focused.id;
	const problems = () => rows().map((_, i) => parts(i).error.textContent);
	return { found, form, state, parts, rows, saved, click, add, write, texts, focused, problems };
}

// Each row is a labeled text area, its three buttons and its problem.
{
	const it = box('Hello', { alternatives: ['one{enter}two{enter}', 'last'] });
	assert.equal(it.rows().length, 2);
	const row = it.parts(0);
	assert.equal(row.item.tag, 'li');
	assert.equal(row.item.className, 'result-row');
	assert.equal(row.label.tag, 'label');
	assert.equal(row.label.className, 'result-label');
	assert.equal(row.label.htmlFor, 'result-0');
	assert.equal(row.label.textContent, PREFIX + 'item#2', 'the replacement field is result 1');
	assert.equal(row.field.tag, 'textarea');
	assert.equal(row.field.className, 'result-text');
	assert.equal(row.field.id, 'result-0');
	assert.equal(row.field.rows, 2);
	assert.equal(row.field.spellcheck, false);
	assert.equal(row.field.dir, 'auto');
	assert.equal(row.field.value, 'one\ntwo\n');
	assert.equal(row.field.attributes['aria-describedby'], 'result-err-0');
	assert.equal(row.actions.tag, 'p');
	assert.equal(row.actions.className, 'result-actions');
	for (const [name, sign] of [
		['up', '↑'],
		['down', '↓'],
		['remove', '✕']
	]) {
		const button = row[name];
		assert.equal(button.tag, 'button');
		assert.equal(button.className, 'btn btn-s btn-sm');
		assert.equal(button.type, 'button');
		assert.equal(button.id, `result-${name}-0`);
		assert.equal(button.textContent, sign);
		assert.equal(button.title, `${PREFIX}${name}#2`);
		assert.equal(button.attributes['aria-label'], `${PREFIX}${name}#2`);
	}
	assert.equal(row.error.tag, 'output');
	assert.equal(row.error.className, 'field-error-msg');
	assert.equal(row.error.id, 'result-err-0');
	assert.equal(row.error.htmlFor, 'result-0');
	assert.deepEqual(
		[0, 1].map((i) => [
			it.parts(i).up.disabled,
			it.parts(i).down.disabled,
			it.parts(i).remove.disabled
		]),
		[
			[false, false, false],
			[false, true, false]
		],
		'only the last one cannot go down'
	);
	assert.equal(it.parts(1).label.textContent, PREFIX + 'item#3');
	assert.equal(it.focused(), undefined, 'filling the form takes no focus');
}

// The mode shows with other results only, and the add button stops at the limit.
{
	const it = box('A', {});
	assert.equal(it.found['results-pick'].hidden, true);
	assert.equal(it.found['results-add'].disabled, false);
	assert.deepEqual(it.state.counts, [0]);
	assert.equal(it.form.count(), 0);
	it.add();
	assert.equal(it.found['results-pick'].hidden, false);
	assert.equal(it.focused(), 'result-0');
	assert.equal(it.form.count(), 1);
	assert.deepEqual(it.state.counts, [0, 1]);
	assert.deepEqual(it.texts(), ['']);
	assert.equal(it.found['results-add'].disabled, false);
	it.add();
	assert.equal(it.focused(), 'result-1');
	assert.equal(it.found['results-add'].disabled, false);
	it.add();
	assert.equal(it.focused(), 'result-2');
	assert.equal(it.found['results-add'].disabled, true, 'four results, the first included');
	assert.equal(box('A', {}, { max: 1 }).found['results-add'].disabled, true);
}

// Typing stores the text, a line break as {enter}, and tells the page.
{
	const it = box('A', { alternatives: ['B', 'C'] });
	it.state.counts.length = 0;
	it.write(1, 'x\ny\r\nz\n');
	assert.deepEqual(it.texts(), ['B', 'x{enter}y{enter}z{enter}']);
	assert.deepEqual(it.state.counts, [2]);
	it.write(0, '');
	assert.deepEqual(it.problems(), ['', ''], 'a field being emptied is not yet an error');
}

// Moving. The focus stays on the button for the next step, or on the field at the end.
{
	const it = box('A', { alternatives: ['B', 'C', 'D'] });
	it.click(1, 'down');
	assert.deepEqual(it.texts(), ['B', 'D', 'C']);
	assert.equal(it.focused(), 'result-2', 'its down button is now disabled');
	it.click(0, 'down');
	assert.deepEqual(it.texts(), ['D', 'B', 'C']);
	assert.equal(it.focused(), 'result-down-1');
	it.click(2, 'up');
	assert.deepEqual(it.texts(), ['D', 'C', 'B']);
	assert.equal(it.focused(), 'result-up-1');
	it.click(1, 'up');
	assert.equal(it.focused(), 'result-up-0');
	assert.deepEqual(it.texts(), ['C', 'D', 'B']);
	assert.deepEqual(it.state.set, [], 'the replacement field did not move');
	it.click(0, 'up');
	assert.equal(it.state.first, 'C');
	assert.deepEqual(it.state.set, ['C']);
	assert.deepEqual(it.texts(), ['A', 'D', 'B']);
	assert.equal(it.focused(), 'result-up-0');
	assert.equal(it.parts(0).field.value, 'A', 'the rows are drawn again');
}
// With one other result, going down is impossible and up swaps with the field.
{
	const it = box('A', { alternatives: ['B'] });
	assert.equal(it.parts(0).down.disabled, true);
	it.click(0, 'up');
	assert.equal(it.state.first, 'B');
	assert.deepEqual(it.texts(), ['A']);
	assert.equal(it.focused(), 'result-up-0');
}
// Moving up from the end keeps the up button, even when it lands on the last row.
{
	const it = box('A', { alternatives: ['B', 'C'] });
	it.click(1, 'up');
	assert.equal(it.focused(), 'result-up-0');
}

// Removing keeps the focus at the same place, or on the add button.
{
	const it = box('A', { alternatives: ['B', 'C', 'D'] });
	it.click(1, 'remove');
	assert.deepEqual(it.texts(), ['B', 'D']);
	assert.equal(it.focused(), 'result-1');
	it.click(1, 'remove');
	assert.equal(it.focused(), 'result-0', 'the last row removed: the one before');
	it.click(0, 'remove');
	assert.equal(it.focused(), 'results-add');
	assert.deepEqual(it.saved(), {});
	assert.equal(it.found['results-pick'].hidden, true);
	assert.equal(it.state.counts.at(-1), 0);
}

// What is wrong: empty (only on saving), a double, or a template that is refused.
{
	const it = box('A', { alternatives: ['', '  ', 'A', 'B', 'B', 'x {nope}'] }, { max: 9 });
	const flagged = () => it.rows().map((_, i) => it.parts(i).field.attributes['aria-invalid']);
	const marked = () => it.rows().map((_, i) => it.parts(i).error.classList.has('on'));
	const loading = [
		'',
		PREFIX + 'err_empty#3',
		PREFIX + 'err_same#4',
		'',
		PREFIX + 'err_same#6',
		'refused x {nope}'
	];
	assert.deepEqual(it.problems(), loading, 'an empty field is not an error before saving');
	assert.deepEqual(flagged(), ['false', 'true', 'true', 'false', 'true', 'true']);
	assert.deepEqual(marked(), [false, true, true, false, true, true]);
	assert.equal(it.form.check(), false);
	assert.deepEqual(it.problems(), [PREFIX + 'err_empty#2', ...loading.slice(1)]);
	assert.equal(it.focused(), 'result-0', 'the first wrong one takes the focus');
	it.form.refresh();
	assert.deepEqual(it.problems(), loading);
	it.state.first = 'B';
	it.form.refresh();
	assert.equal(it.problems()[3], PREFIX + 'err_same#5', 'judged against the replacement as it is');
	assert.equal(it.problems()[2], '');
}
{
	const it = box('A', { alternatives: ['B', 'A', ''] });
	assert.equal(it.form.check(), false);
	assert.equal(it.focused(), 'result-1');
	it.write(1, 'fine');
	it.write(2, 'too');
	it.found.focused = undefined;
	assert.equal(it.form.check(), true);
	assert.equal(it.focused(), undefined);
	assert.deepEqual(it.problems(), ['', '', '']);
}
assert.equal(box('A', {}).form.check(), true, 'nothing to check');
assert.equal(box('A', { alternatives: ['B'] }, { refusal: () => undefined }).form.check(), true);

// What an entry gets: a copy of the texts and the chosen mode.
{
	const entry = { alternatives: ['B', 7], pick: 'random' };
	const it = box('A', entry);
	assert.deepEqual(it.saved(), { alternatives: ['B', '7'], pick: 'random' });
	const out = {};
	it.form.read(out);
	out.alternatives.push('z');
	assert.equal(it.form.count(), 2, 'the entry holds its own list');
	it.form.fill({ alternatives: ['B'], pick: 'choose' });
	assert.equal(it.saved().pick, 'choose');
	it.form.fill({ alternatives: ['B'], pick: 'random' });
	it.form.fill({ alternatives: ['B'] });
	assert.equal(it.saved().pick, 'choose', 'no mode means « choose »');
	it.form.fill({ alternatives: 'not a list' });
	assert.equal(it.form.count(), 0);
	assert.equal(it.rows().length, 0);
	const untouched = { trigger: 't' };
	it.form.read(untouched);
	assert.deepEqual(untouched, { trigger: 't' });
}
assert.equal(Object.isFrozen(box('A').form), true);

console.log('editor other results: rows, order, focus and refusals hold');
