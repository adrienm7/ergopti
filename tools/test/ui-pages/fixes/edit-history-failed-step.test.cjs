// tools/test/ui-pages/fixes/edit-history-failed-step.test.cjs

/**
 * ==============================================================================
 * MODULE: Edit History After A Failed Step
 * DESCRIPTION:
 * An undo or a redo whose effect throws has not happened: the history stays on
 * the state the page still shows, and the same step can be asked again
 * (edit-history-failed-effect).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'edit_history.js');
const context = vm.createContext(withMutant({}));
vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), context, { filename: SOURCE });
const H = context.ERGOPTI_EDIT_HISTORY;

const FIRST = { key: 'edit_history.step.first' };
const LAST = { key: 'edit_history.step.last' };
const other = { undo: 'redo', redo: 'undo' };

/** Where a history stands. */
const position = (history) => ({
	undo: history.undoLabel(),
	redo: history.redoLabel(),
	size: history.size()
});

for (const direction of ['undo', 'redo'])
	test(`a ${direction} whose side effect throws leaves the history where it was`, () => {
		const done = [];
		let failing = true;
		const effect = (name) => () => {
			if (failing && name === direction) throw new Error('boom');
			done.push(name);
		};
		const history = H.create('start');
		history.push('first', FIRST);
		history.push('last', LAST, { undo: effect('undo'), redo: effect('redo') });
		if (direction === 'redo') history.undo();
		done.length = 0;
		const before = { state: history.current(), ...position(history) };

		assert.throws(() => history[direction](), /^Error: boom$/);
		assert.deepEqual({ state: history.current(), ...position(history) }, before);

		// The same step again, once its effect works.
		failing = false;
		const reached = direction === 'undo' ? 'first' : 'last';
		assert.equal(history[direction](), reached);
		assert.equal(history.current(), reached);
		assert.deepEqual(done, [direction]);
	});

for (const direction of ['undo', 'redo'])
	test(`a page that throws on ${direction} keeps its step`, () => {
		const page = { value: 1 };
		let failing = false;
		let changes = 0;
		const history = H.track({
			capture: () => ({ value: page.value }),
			apply(state) {
				if (failing) throw new Error('boom');
				page.value = state.value;
			},
			describe: () => FIRST,
			onChange: () => (changes += 1)
		});
		history.start();
		page.value = 2;
		history.record();
		if (direction === 'redo') history.undo();
		const shown = page.value;
		const before = position(history);
		changes = 0;

		failing = true;
		assert.throws(() => history[direction](), /^Error: boom$/);
		assert.deepEqual(position(history), before);
		assert.equal(changes, 0);
		assert.equal(history.record(), false, 'the page is still on the state of the history');

		failing = false;
		history[direction]();
		assert.equal(page.value, 3 - shown);
		history[other[direction]]();
		assert.equal(page.value, shown);
	});
