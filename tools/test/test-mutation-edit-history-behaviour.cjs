// tools/test/test-mutation-edit-history-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Studio Edit History Behaviour
 * DESCRIPTION:
 * Exact behaviour of _shared/ui/edit_history.js: the stack, the tracked page,
 * the key chords, the buttons and the shortcut listener, run in a VM with a
 * recording DOM.
 *
 * FEATURES & RATIONALE:
 * 1. Every boundary is checked on both sides and every message exactly, so a
 *    changed operator or literal cannot pass.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../lib/paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'edit_history.js');

const tests = [];
const test = (name, fn) => tests.push([name, fn]);

/** A DOM element recording what the controls do to it. */
function element(tag) {
	const attributes = {};
	const listeners = {};
	return {
		tag,
		attributes,
		listeners,
		children: [],
		setAttribute(name, value) {
			attributes[name] = value;
		},
		addEventListener(type, listener) {
			listeners[type] = listener;
		},
		append(...nodes) {
			this.children.push(...nodes);
		}
	};
}

/** Loads the module in a fresh VM. */
function load() {
	const context = vm.createContext(withMutant({ document: { createElement: element } }));
	vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), context, { filename: SOURCE });
	return context.ERGOPTI_EDIT_HISTORY;
}

const H = load();
/** A copy in this realm, for deep comparisons of VM objects. */
const plain = (value) => JSON.parse(JSON.stringify(value));
const A = { key: 'edit_history.step.a' };
const B = { key: 'edit_history.step.b', values: { name: 'x' } };
const exactly = (message) => ({ message });

test('the constants and the exported names are exact', () => {
	assert.equal(H.HISTORY_LIMIT, 200);
	assert.deepEqual(plain(H.SHORTCUTS), {
		undo: 'Control+Z Meta+Z',
		redo: 'Control+Y Meta+Y Control+Shift+Z Meta+Shift+Z'
	});
	assert.equal(Object.isFrozen(H.SHORTCUTS), true);
	assert.equal(Object.isFrozen(H), true);
	assert.deepEqual(Object.keys(H).sort(), [
		'HISTORY_LIMIT',
		'SHORTCUTS',
		'action',
		'bindKeys',
		'buttonName',
		'controls',
		'create',
		'inTextField',
		'track'
	]);
});

test('a step name is a dotted locale key with optional object values', () => {
	const history = H.create(0);
	const nameless = exactly('edit history: a step needs a locale key as its name');
	for (const label of [
		undefined,
		null,
		{},
		{ key: 5 },
		{ key: ['a.b'] },
		{ key: 'ab' },
		{ key: '' },
		{ key: 'a.' },
		{ key: '.a' },
		{ key: 'A.a.b' },
		{ key: '-a.b' },
		{ key: 'a.b-' },
		{ key: 'a.b c' }
	])
		assert.throws(() => history.push(1, label), nameless, JSON.stringify(label));
	const values = exactly('edit history: the values of a step name are an object');
	for (const bad of [null, 'x', 0, false])
		assert.throws(() => history.push(1, { key: 'a.b', values: bad }), values, String(bad));
	assert.equal(history.size(), 0);
	for (const key of ['a.b', 'ab.c', 'a.bc', 'a.b.c', 'a_1.b_2.c_3']) history.push(1, { key });
	history.push(1, { key: 'a.b', values: {} });
	history.push(1, { key: 'a.b', values: undefined });
	assert.equal(history.size(), 7);
});

test('the limit is a positive integer', () => {
	for (const bad of [0, -1, 1.5, '3', NaN, Infinity, null])
		assert.throws(
			() => H.create(0, { limit: bad }),
			exactly(`edit history: the limit is a positive integer, not ${bad}`)
		);
	const one = H.create(0, { limit: 1 });
	one.push(1, A);
	one.push(2, A);
	assert.equal(one.size(), 1);
	assert.equal(one.undo(), 1);
	assert.equal(one.canUndo(), false);
});

test('without a limit the history keeps HISTORY_LIMIT steps', () => {
	for (const options of [undefined, {}, { limit: undefined }]) {
		const history = H.create(0, options);
		for (let i = 1; i <= 200; i += 1) history.push(i, A);
		assert.equal(history.size(), 200);
		history.push(201, A);
		assert.equal(history.size(), 200);
		assert.equal(history.current(), 201);
		for (let i = 0; i < 200; i += 1) history.undo();
		assert.equal(history.current(), 1);
		assert.equal(history.canUndo(), false);
	}
});

test('push, undo and redo return states and name the steps', () => {
	const history = H.create('s0');
	assert.equal(history.current(), 's0');
	assert.equal(history.size(), 0);
	assert.equal(history.canUndo(), false);
	assert.equal(history.canRedo(), false);
	assert.equal(history.undoLabel(), null);
	assert.equal(history.redoLabel(), null);
	assert.throws(() => history.undo(), exactly('edit history: nothing to undo'));
	assert.throws(() => history.redo(), exactly('edit history: nothing to redo'));
	assert.equal(history.push('s1', A), 's1');
	assert.equal(history.push('s2', B), 's2');
	assert.equal(history.current(), 's2');
	assert.equal(history.size(), 2);
	assert.equal(history.canRedo(), false);
	assert.equal(history.undoLabel(), B);
	assert.equal(history.undo(), 's1');
	assert.equal(history.canUndo(), true);
	assert.equal(history.canRedo(), true);
	assert.equal(history.undoLabel(), A);
	assert.equal(history.redoLabel(), B);
	assert.equal(history.undo(), 's0');
	assert.equal(history.redoLabel(), A);
	assert.equal(history.redo(), 's1');
	assert.equal(history.redo(), 's2');
	history.undo();
	history.undo();
	history.push('n', A);
	assert.equal(history.size(), 1);
	assert.equal(history.canRedo(), false);
});

test('reset makes the given state a new start', () => {
	const history = H.create('s0');
	history.push('s1', A);
	history.push('s2', A);
	history.undo();
	assert.equal(history.reset('r'), 'r');
	assert.equal(history.current(), 'r');
	assert.equal(history.size(), 0);
	assert.equal(history.canUndo(), false);
	assert.equal(history.canRedo(), false);
	history.push('r1', A);
	assert.equal(history.undo(), 'r');
});

test('a side effect needs both directions and runs with its own step', () => {
	const history = H.create(0);
	const both = exactly('edit history: a side effect needs undo and redo');
	for (const effect of [{}, { undo() {} }, { redo() {} }, { undo: 1, redo() {} }])
		assert.throws(() => history.push(1, A, effect), both);
	assert.equal(history.size(), 0);
	const log = [];
	const effect = (n) => ({ undo: () => log.push(`u${n}`), redo: () => log.push(`r${n}`) });
	history.push(1, A, effect(1));
	history.push(2, A);
	history.push(3, A, effect(3));
	history.undo();
	history.undo();
	history.undo();
	history.redo();
	history.redo();
	history.redo();
	assert.deepEqual(log, ['u3', 'u1', 'r1', 'r3']);
});

test('nothing changes the history while a step is taken back or replayed', () => {
	for (const direction of ['undo', 'redo']) {
		const history = H.create(0);
		const seen = [];
		const probe = () => {
			for (const call of [
				() => history.push(9, A),
				() => history.reset(9),
				() => history.undo(),
				() => history.redo()
			]) {
				try {
					call();
					seen.push('allowed');
				} catch (error) {
					seen.push(error.message);
				}
			}
		};
		const idle = { undo() {}, redo() {} };
		history.push(1, A, { ...idle, [direction]: probe });
		history.undo();
		if (direction === 'redo') history.redo();
		assert.deepEqual(
			seen,
			['an edit was recorded', 'the history was reset', 'undo was asked', 'redo was asked'].map(
				(what) => `edit history: ${what} while a step is being taken back`
			)
		);
	}
});

test('a throwing side effect leaves the history usable', () => {
	const boom = () => {
		throw new Error('boom');
	};
	for (const direction of ['undo', 'redo']) {
		const history = H.create(0);
		history.push(1, A, { undo() {}, redo() {}, [direction]: boom });
		if (direction === 'redo') history.undo();
		assert.throws(() => history[direction](), /boom/);
		history.push(2, A);
		assert.equal(history.current(), 2);
	}
});

/** A tracked page over one value, logging its calls. */
function trackedPage(extra = {}) {
	const state = { value: 1 };
	const calls = { apply: [], describe: [], changes: 0 };
	const page = {
		capture: () => ({ value: state.value }),
		apply: (next) => {
			calls.apply.push(plain(next));
			state.value = next.value;
		},
		describe: (before, after) => {
			calls.describe.push(plain([before, after]));
			return A;
		},
		onChange: () => (calls.changes += 1),
		...extra
	};
	return { state, calls, tracker: H.track(page) };
}

test('a tracked page needs capture, apply and describe', () => {
	const whole = { capture() {}, apply() {}, describe() {} };
	assert.throws(() => H.track(null), exactly('edit history: a tracked page needs capture()'));
	assert.throws(() => H.track(), exactly('edit history: a tracked page needs capture()'));
	for (const name of ['capture', 'apply', 'describe'])
		assert.throws(
			() => H.track({ ...whole, [name]: 'no' }),
			exactly(`edit history: a tracked page needs ${name}()`)
		);
});

test('every tracker method but label needs start', () => {
	const { tracker } = trackedPage();
	for (const name of [
		'record',
		'undo',
		'redo',
		'canUndo',
		'canRedo',
		'undoLabel',
		'redoLabel',
		'size'
	])
		assert.throws(
			() => tracker[name](),
			exactly('edit history: the tracked page has not started'),
			name
		);
});

test('record makes a step only for a change, and tells the page', () => {
	const { state, calls, tracker } = trackedPage();
	tracker.start();
	assert.equal(calls.changes, 1);
	assert.throws(
		() => tracker.start(),
		exactly('edit history: the tracked page has already started')
	);
	assert.equal(tracker.record(), false);
	assert.equal(calls.changes, 1);
	assert.equal(tracker.size(), 0);
	state.value = 2;
	assert.equal(tracker.record(), true);
	assert.equal(calls.changes, 2);
	assert.deepEqual(calls.describe, [[{ value: 1 }, { value: 2 }]]);
	assert.equal(tracker.size(), 1);
	assert.equal(tracker.canUndo(), true);
	assert.equal(tracker.canRedo(), false);
	assert.equal(tracker.undoLabel(), A);
	assert.equal(tracker.redoLabel(), null);
});

test('undo and redo put the captured states back', () => {
	const { state, calls, tracker } = trackedPage();
	tracker.start();
	state.value = 2;
	tracker.record();
	tracker.undo();
	assert.equal(state.value, 1);
	assert.equal(tracker.redoLabel(), A);
	assert.equal(tracker.canUndo(), false);
	assert.equal(tracker.canRedo(), true);
	assert.equal(calls.changes, 3);
	tracker.redo();
	assert.equal(state.value, 2);
	assert.equal(calls.changes, 4);
	assert.deepEqual(calls.apply, [{ value: 1 }, { value: 2 }]);
});

test('a label names the next recorded step only', () => {
	const { state, calls, tracker } = trackedPage();
	tracker.start();
	assert.throws(() => tracker.label({ key: 'no' }), /locale key/);
	tracker.label(B);
	state.value = 2;
	tracker.record();
	assert.equal(tracker.undoLabel(), B);
	assert.equal(calls.describe.length, 0);
	state.value = 3;
	tracker.record();
	assert.equal(tracker.undoLabel(), A);
	// A restore that changed nothing names no later step.
	tracker.label(B);
	assert.equal(tracker.record(), false);
	state.value = 4;
	tracker.record();
	assert.equal(tracker.undoLabel(), A);
	// Neither does a label set before an undo.
	tracker.label(B);
	tracker.undo();
	state.value = 5;
	tracker.record();
	assert.equal(tracker.undoLabel(), A);
});

test('the tracker limit is the page limit, else HISTORY_LIMIT', () => {
	for (const [limit, kept] of [
		[undefined, 200],
		[2, 2]
	]) {
		const { state, tracker } = trackedPage({ limit });
		tracker.start();
		for (let i = 0; i < 201; i += 1) {
			state.value += 1;
			tracker.record();
		}
		assert.equal(tracker.size(), kept);
	}
	assert.throws(() => trackedPage({ limit: null }).tracker.start(), /positive integer, not null/);
});

test('onChange is optional', () => {
	for (const onChange of [undefined, 5]) {
		const { state, tracker } = trackedPage({ onChange });
		tracker.start();
		state.value = 2;
		assert.equal(tracker.record(), true);
		tracker.undo();
		assert.equal(state.value, 1);
	}
});

test('while a state is put back, saves are ignored and moves refused', () => {
	for (const direction of ['undo', 'redo']) {
		const seen = [];
		let armed = false;
		const made = trackedPage({
			apply: (next) => {
				made.state.value = next.value;
				if (!armed) return;
				made.state.value = 77;
				seen.push(made.tracker.record());
				for (const move of ['undo', 'redo'])
					assert.throws(
						() => made.tracker[move](),
						exactly(`edit history: ${move} while a state is being put back`)
					);
				made.state.value = next.value;
				seen.push('done');
			}
		});
		made.tracker.start();
		made.state.value = 2;
		made.tracker.record();
		if (direction === 'redo') made.tracker.undo();
		armed = true;
		made.tracker[direction]();
		assert.deepEqual(seen, [false, 'done']);
		assert.equal(made.tracker.size(), 1);
	}
});

test('a page that does not take back its state, or throws, is reported', () => {
	let fail = false;
	const made = trackedPage({
		apply: () => {
			if (fail) throw new Error('boom');
		}
	});
	made.tracker.start();
	made.state.value = 2;
	made.tracker.record();
	const changes = made.calls.changes;
	for (const direction of ['undo', 'redo']) {
		// Neither the state before the step nor the one it made.
		made.state.value = 9;
		assert.throws(
			() => made.tracker[direction](),
			exactly(`edit history: the page did not take back the state of this ${direction}`)
		);
	}
	assert.equal(made.calls.changes, changes);
	fail = true;
	assert.throws(() => made.tracker.undo(), /boom/);
	made.state.value = 3;
	assert.equal(made.tracker.record(), true);
});

const press = (key, mods = {}) => ({
	key,
	ctrlKey: false,
	metaKey: false,
	shiftKey: false,
	altKey: false,
	...mods
});

test('the chords are Ctrl or Cmd with Z, Y or Shift+Z', () => {
	for (const mod of ['ctrlKey', 'metaKey']) {
		const on = { [mod]: true };
		assert.equal(H.action(press('z', on)), 'undo');
		assert.equal(H.action(press('Z', on)), 'undo');
		assert.equal(H.action(press('z', { ...on, shiftKey: true })), 'redo');
		assert.equal(H.action(press('y', on)), 'redo');
		assert.equal(H.action(press('Y', on)), 'redo');
		assert.equal(H.action(press('y', { ...on, shiftKey: true })), null);
		assert.equal(H.action(press('x', on)), null);
		assert.equal(H.action(press('x', { ...on, shiftKey: true })), null);
		assert.equal(H.action(press('z', { ...on, altKey: true })), null);
	}
	assert.equal(H.action(press('z')), null);
	assert.equal(H.action(press('y', { shiftKey: true })), null);
});

const field = (tagName, type, extra) => ({ nodeType: 1, tagName, type, ...extra });

test('a text field keeps its own shortcuts', () => {
	for (const type of ['text', 'search', 'url', 'tel', 'email', 'password', 'number'])
		assert.equal(H.inTextField(field('INPUT', type)), true, type);
	for (const type of ['checkbox', 'radio', 'button', 'range', '', undefined])
		assert.equal(H.inTextField(field('INPUT', type)), false, String(type));
	assert.equal(H.inTextField(field('TEXTAREA')), true);
	assert.equal(H.inTextField(field('DIV', 'text')), false);
	assert.equal(H.inTextField(field('DIV', undefined, { isContentEditable: true })), true);
	assert.equal(H.inTextField({ ...field('TEXTAREA'), nodeType: 3 }), false);
	assert.equal(H.inTextField(null), false);
	assert.equal(H.inTextField(undefined), false);
});

const t = (key, values) => (values ? `${key}${JSON.stringify(values)}` : key);

test('a button is named after the step it would take back or replay', () => {
	assert.equal(H.buttonName(t, 'undo', null), 'edit_history.undo');
	assert.equal(H.buttonName(t, 'redo', null), 'edit_history.redo');
	const step = 'edit_history.step.b{"name":"x"}';
	assert.equal(H.buttonName(t, 'undo', B), t('edit_history.undo_step', { step }));
	assert.equal(H.buttonName(t, 'redo', B), t('edit_history.redo_step', { step }));
	for (const which of ['again', '', undefined])
		assert.throws(() => H.buttonName(t, which, null), exactly(`edit history: no ${which} button`));
});

test('the controls need a prefix', () => {
	for (const prefix of [undefined, '', 5])
		assert.throws(() => H.controls({}, t, prefix), exactly('edit history: controls need a prefix'));
});

test('the controls build a group of two buttons and a status line', () => {
	const history = H.create(0);
	const { node, refresh, run } = H.controls(history, t, 'la');
	assert.equal(node.tag, 'div');
	assert.equal(node.className, 'la-history');
	assert.deepEqual(node.attributes, { role: 'group' });
	const [undo, redo, status] = node.children;
	assert.equal(node.children.length, 3);
	assert.equal(status.tag, 'p');
	assert.equal(status.className, 'la-history-status theme-sr-only');
	assert.deepEqual(status.attributes, { role: 'status' });
	for (const [button, which] of [
		[undo, 'undo'],
		[redo, 'redo']
	]) {
		assert.equal(button.tag, 'button');
		assert.equal(button.type, 'button');
		assert.equal(button.id, `la-${which}`);
		assert.equal(button.className, 'la-history-button');
		assert.deepEqual(button.attributes, { 'aria-keyshortcuts': H.SHORTCUTS[which] });
	}

	const check = (button, which, name, disabled) => {
		assert.equal(button.textContent, `edit_history.${which}`);
		assert.equal(button.attributes['aria-label'], name);
		assert.equal(button.title, name);
		assert.equal(button.attributes['aria-disabled'], disabled);
	};
	const stepA = { step: 'edit_history.step.a' };

	refresh();
	assert.equal(node.attributes['aria-label'], 'edit_history.group');
	check(undo, 'undo', 'edit_history.undo', 'true');
	check(redo, 'redo', 'edit_history.redo', 'true');
	assert.equal(status.textContent, '');

	// Nothing to take back does nothing, not even a refresh.
	delete node.attributes['aria-label'];
	run('undo');
	run('redo');
	assert.equal(node.attributes['aria-label'], undefined);

	history.push(1, A);
	refresh();
	check(undo, 'undo', t('edit_history.undo_step', stepA), 'false');
	check(redo, 'redo', 'edit_history.redo', 'true');

	undo.listeners.click();
	assert.equal(history.current(), 0);
	assert.equal(status.textContent, t('edit_history.undone', stepA));
	check(undo, 'undo', 'edit_history.undo', 'true');
	check(redo, 'redo', t('edit_history.redo_step', stepA), 'false');

	redo.listeners.click();
	assert.equal(history.current(), 1);
	assert.equal(status.textContent, t('edit_history.redone', stepA));

	history.push(2, B);
	run('undo');
	assert.equal(
		status.textContent,
		t('edit_history.undone', { step: 'edit_history.step.b{"name":"x"}' })
	);
});

/** A key-press target and what its listener did. */
function keys(enabled) {
	const ran = [];
	const listeners = {};
	H.bindKeys(
		{ addEventListener: (type, listener) => (listeners[type] = listener) },
		(which) => ran.push(which),
		enabled
	);
	const send = (event) => {
		let prevented = 0;
		listeners.keydown({ preventDefault: () => (prevented += 1), target: null, ...event });
		return prevented;
	};
	return { ran, send };
}

test('the shortcuts need a target and a run function', () => {
	const refused = exactly('edit history: shortcuts need a target and a run function');
	for (const target of [null, undefined, {}, { addEventListener: 1 }])
		assert.throws(() => H.bindKeys(target, () => {}), refused);
	assert.throws(() => H.bindKeys({ addEventListener() {} }, 'run'), refused);
});

test('a chord runs its action outside fields, while the page is shown', () => {
	const { ran, send } = keys();
	assert.equal(send(press('z', { ctrlKey: true })), 1);
	assert.equal(send(press('y', { ctrlKey: true })), 1);
	assert.equal(send(press('z')), 0);
	assert.equal(send(press('z', { ctrlKey: true, defaultPrevented: true })), 0);
	assert.equal(send(press('z', { ctrlKey: true, target: field('TEXTAREA') })), 0);
	assert.deepEqual(ran, ['undo', 'redo']);
	let shown = false;
	const hidden = keys(() => shown);
	assert.equal(hidden.send(press('z', { ctrlKey: true })), 0);
	assert.deepEqual(hidden.ran, []);
	shown = true;
	assert.equal(hidden.send(press('z', { ctrlKey: true })), 1);
	assert.deepEqual(hidden.ran, ['undo']);
});

let failed = 0;
for (const [name, fn] of tests) {
	try {
		fn();
		console.log(`ok - ${name}`);
	} catch (error) {
		failed += 1;
		console.error(`not ok - ${name}\n${error.stack}`);
	}
}
if (failed) {
	console.error(`FAIL test-mutation-edit-history-behaviour (${failed} of ${tests.length})`);
	process.exit(1);
}
console.log(`PASS test-mutation-edit-history-behaviour (${tests.length} tests)`);
