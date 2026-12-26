// tools/test/test-mutation-editor-form-fields.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Entry Form Fields And Order
 * DESCRIPTION:
 * The form of one hotstring (hotstring_editor/entry_form.js): what an entry puts
 * in each field, what is read back from them, where the focus goes, what a
 * screen reader is told, and the order the entries are kept in.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openForm, plain } = require('./lib/mutation-editor-form-page.cjs');

const BOXES = ['cb-word', 'cb-auto', 'cb-case', 'cb-final', 'cb-template'];
const checks = (page) => BOXES.map((id) => page.el(id).checked);

// Every field shows what the entry holds.
{
	const page = openForm();
	const entry = {
		trigger: 'btw',
		output: 'by the way',
		is_word: true,
		auto_expand: 1,
		is_case_sensitive: true,
		final_result: 'yes',
		template: true,
		priority: 0,
		action: 'lock'
	};
	page.sandbox.fillEntryForm(entry, { trigger: true });
	assert.equal(page.el('e-trig').value, 'btw');
	assert.equal(page.el('e-out').value, 'by the way');
	assert.deepEqual(page.calls('setTrig'), [['#e-trig', 'btw']]);
	assert.deepEqual(page.calls('setEditor'), [['#e-out', 'by the way', true]]);
	assert.deepEqual(checks(page), [true, true, true, true, true]);
	assert.equal(page.el('cb-enabled').checked, true);
	assert.equal(page.el('cb-erase').checked, true);
	assert.strictEqual(page.el('e-prio').value, 0, 'a priority of zero is shown');
	assert.equal(page.el('e-action').value, 'a:lock');
	assert.deepEqual(page.calls('resultsFill'), [[entry]]);
	for (const step of [
		'updateActionFields',
		'clearEntryErrors',
		'updateHints',
		'updateCbDescs',
		'checkPh',
		'refreshTemplateState',
		'showVerdict',
		'testZoneReset'
	])
		assert.equal(page.calls(step).length, 1, step);
}

// An empty entry leaves the boxes clear; « off » and « keep the trigger » hold.
{
	const page = openForm();
	for (const id of [...BOXES, 'cb-enabled', 'cb-erase']) page.el(id).checked = true;
	page.el('e-prio').value = '7';
	page.sandbox.fillEntryForm({ template: 'x', priority: '5' }, { trigger: true });
	assert.deepEqual(page.calls('setTrig'), [['#e-trig', '']]);
	assert.deepEqual(page.calls('setEditor'), [['#e-out', '', false]]);
	assert.deepEqual(checks(page), [false, false, false, false, false]);
	assert.equal(page.el('cb-enabled').checked, true);
	assert.equal(page.el('cb-erase').checked, true);
	assert.strictEqual(page.el('e-prio').value, '', 'a priority that is not a number is blank');
}
{
	const page = openForm();
	page.sandbox.fillEntryForm(
		{ trigger: 'x', enabled: false, erase_trigger: false },
		{ trigger: false }
	);
	assert.deepEqual(page.calls('setTrig'), [], 'the trigger the form has is kept');
	assert.equal(page.el('cb-enabled').checked, false);
	assert.equal(page.el('cb-erase').checked, false);
}

// What is read back.
{
	const page = openForm();
	Object.assign(page.el('e-trig'), { value: 'tk' });
	page.el('e-out').value = 'thanks';
	page.el('cb-word').checked = true;
	page.el('cb-enabled').checked = true;
	assert.deepEqual(plain(page.sandbox.readEntryForm()), {
		trigger: 'tk',
		output: 'thanks',
		is_word: true,
		auto_expand: false,
		is_case_sensitive: false,
		final_result: false,
		is_case_sensitive_strict: false
	});
	assert.deepEqual(page.calls('serialize'), [['#e-out', false]]);
	assert.deepEqual(page.calls('resultsRead'), [], 'a plain entry has no other results');

	page.world.template = true;
	page.world.results = { alternatives: ['b'], pick: 'random' };
	for (const id of ['cb-auto', 'cb-case', 'cb-final']) page.el(id).checked = true;
	page.el('cb-word').checked = false;
	page.el('cb-enabled').checked = false;
	page.el('e-prio').value = '0';
	page.el('e-action').value = 'a:lock';
	assert.deepEqual(plain(page.sandbox.readEntryForm()), {
		trigger: 'tk',
		output: 'thanks',
		is_word: false,
		auto_expand: true,
		is_case_sensitive: true,
		final_result: true,
		is_case_sensitive_strict: true,
		template: true,
		alternatives: ['b'],
		pick: 'random',
		enabled: false,
		priority: 0,
		action: 'lock'
	});
	assert.deepEqual(page.calls('serialize').at(-1), ['#e-out', true]);
}

// The focus goes to the part of the row that was clicked, the caret after its text.
{
	const page = openForm();
	const selected = [];
	page.sandbox.document.createRange = () => ({
		selectNodeContents(node) {
			selected.push(['select', node.id]);
		},
		collapse(toStart) {
			selected.push(['collapse', toStart]);
		}
	});
	page.sandbox.getSelection = () => ({
		removeAllRanges: () => selected.push(['removeAll']),
		addRange: (range) => selected.push(['add', typeof range.collapse])
	});
	const focused = (field) => {
		selected.length = 0;
		page.sandbox.focusEntryField(field);
		return page.found.focused.id;
	};
	const caret = (id) => [['select', id], ['collapse', false], ['removeAll'], ['add', 'function']];
	assert.equal(focused('out'), 'e-out');
	assert.deepEqual(selected, caret('e-out'));
	assert.equal(focused('prio'), 'e-prio');
	assert.deepEqual(selected, [], 'a number box keeps its own caret');
	assert.equal(focused('cb-word'), 'cb-word');
	assert.equal(focused('cb-enabled'), 'cb-enabled');
	for (const other of [undefined, '', 'trig', 'e-action', 'xcb-word']) {
		assert.equal(focused(other), 'e-trig', String(other));
		assert.deepEqual(selected, caret('e-trig'));
	}
}

// What is said comes a moment after the region is emptied; the last text wins.
{
	const page = openForm();
	const status = page.el('form-status');
	status.textContent = 'old';
	page.sandbox.sayInForm('first');
	assert.equal(status.textContent, '', 'emptied at once');
	assert.deepEqual(page.timers.delays(), [300]);
	page.sandbox.sayInForm('second');
	assert.deepEqual(page.timers.delays(), [300], 'the text not yet said is dropped');
	page.timers.run();
	assert.equal(status.textContent, 'second');
	page.sandbox.sayInForm('third');
	page.sandbox.sayInForm('');
	assert.equal(status.textContent, '');
	assert.deepEqual(page.timers.delays(), [], 'nothing to say cancels what was waiting');
}

// The order: French collation of the letters, digits and _ only.
{
	const { compareTriggers } = openForm().sandbox;
	const order = (a, b) => compareTriggers({ trigger: a }, { trigger: b });
	const sign = (a, b) => [Math.sign(order(a, b)), Math.sign(order(b, a))];
	assert.deepEqual(sign('a', 'b'), [-1, 1]);
	assert.deepEqual(sign('été', 'zou'), [-1, 1], 'é sorts with e, not after z');
	assert.deepEqual(sign('cœur', 'cof'), [-1, 1]);
	assert.strictEqual(order('e', 'é'), -1, 'equal at base level: code units decide');
	assert.strictEqual(order('é', 'e'), 1);
	assert.strictEqual(order('Ab', 'ab'), 0, 'case does not order');
	assert.strictEqual(order('é', 'e\u0301'), 0, 'both spellings of é are one');
	assert.strictEqual(order('a-b', 'ab'), 0, 'punctuation does not order');
	assert.strictEqual(order('a\u030a★', 'å'), 0);
	assert.deepEqual(sign('a_', 'a'), [1, -1], 'the underscore counts');
	assert.deepEqual(sign('a1', 'a2'), [-1, 1], 'digits count');
	assert.strictEqual(compareTriggers({}, { trigger: '' }), 0, 'a missing trigger is empty');
	assert.strictEqual(compareTriggers({ trigger: '' }, {}), 0);
}

console.log('editor entry form: fields, focus, speech and order hold');
