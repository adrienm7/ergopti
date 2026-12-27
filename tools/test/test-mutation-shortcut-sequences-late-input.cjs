// tools/test/test-mutation-shortcut-sequences-late-input.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequences, Late And Out-Of-Order Input
 * DESCRIPTION:
 * A press stamped before the timer that ended its run, a list of trigger kinds
 * first drawn in a select that, as in a browser, takes no option for a value it
 * does not hold, and a save for everywhere with nothing typed.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	CORE_FILES,
	ENGINE_FILE,
	sandboxOf,
	hostState,
	binding,
	loadEditor
} = require('./support/shortcut-sequences-page.cjs');

const { Engine } = sandboxOf([...CORE_FILES, ENGINE_FILE]).ShortcutSequenceEngine;

test('a run the timer has fired never counts a press stamped before that timer', () => {
	const engine = new Engine({
		double_window_ms: 300,
		step_wait_ms: 1000,
		unknown: 'pass',
		bindings: [
			{ trigger: 'double-primary_c', action: 'two' },
			{ trigger: 'tap3-primary_c', action: 'three' }
		]
	});
	engine.press('primary_c', 0);
	engine.press('primary_c', 100);
	assert.equal(engine.tick(500).fire.action, 'two');
	// The key event is older than the timer that was served first.
	const late = engine.press('primary_c', 300);
	assert.equal(late.fire, undefined, 'the fired double is not counted on to a triple');
	assert.equal(late.consume, undefined);
});

/** Gives a select the browser's value: nothing for a value none of its options holds. */
function asBrowserSelect(select) {
	let chosen = null;
	let known = [];
	const current = () => {
		if (known !== select.children) {
			known = select.children;
			chosen = known[0] || null;
		}
		return chosen;
	};
	Object.defineProperty(select, 'value', {
		get: () => (current() ? current().ownValue : ''),
		set(next) {
			current();
			chosen = known.find((child) => child.ownValue === String(next)) || null;
		}
	});
}

test('the first list of kinds starts on the double tap, with its single step', () => {
	const page = loadEditor();
	asBrowserSelect(page.el('kind'));
	page.send(hostState());
	assert.equal(page.el('kind').value, '2');
	assert.equal(page.el('steps').children.length, 1);
});

test('a shortcut that works everywhere is saved with no application typed', () => {
	const page = loadEditor(hostState({ bindings: [binding('double-primary_k')] }));
	page.el('binding-0-apps').value = '';
	page.click('binding-0-save');
	assert.equal(page.last().action, 'options');
	assert.equal(page.last().scope, 'all');
});
