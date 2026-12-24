// tools/test/test-mutation-edit-history-controls.cjs

/**
 * ==============================================================================
 * MODULE: Studio Edit History Controls
 * DESCRIPTION:
 * Exact behaviour of the chords, the text field exemption, the button names, the
 * controls and the shortcuts of _shared/ui/edit_history.js.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { A, B, H, exactly } = require('./support/mutation-edit-history.cjs');
const { createSuite } = require('./support/mutation-suite.cjs');

const { test, run } = createSuite('test-mutation-edit-history-controls');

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

run();
