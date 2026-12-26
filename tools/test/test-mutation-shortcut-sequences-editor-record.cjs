// tools/test/test-mutation-shortcut-sequences-editor-record.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor, Recording
 * DESCRIPTION:
 * Records triggers on the editor page with the key events of the record button
 * and checks what the host is told, what is shown while the keys are read and
 * what ends the recording.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	T,
	STRINGS,
	hostState,
	binding,
	loadEditor
} = require('./support/shortcut-sequences-page.cjs');

const key = (name) => STRINGS[`key_name.${name}`];
const CTRL = key('ctrl');
const session = 'session-1';
const recording = (on) => ({ session, action: 'recording', on });

const show = (changes = {}) => loadEditor(hostState(changes));
const start = (page) => page.click('record');

/** Fires a key event on the record button and returns it. */
const keyEvent = (page, type, name, extra = {}) =>
	page.el('record').fire(type, {
		key: name,
		code: extra.code || (name.length === 1 ? 'Key' + name.toUpperCase() : name + 'Left'),
		ctrlKey: false,
		shiftKey: false,
		altKey: false,
		metaKey: false,
		repeat: false,
		timeStamp: 0,
		...extra
	});
const down = (page, name, extra) => keyEvent(page, 'keydown', name, extra);
const up = (page, name, extra) => keyEvent(page, 'keyup', name, extra);
/** Presses Ctrl+letter at a time. */
const chord = (page, letter, at) => down(page, letter, { ctrlKey: true, timeStamp: at });

test('the record button does nothing before the host has answered', () => {
	const page = loadEditor();
	page.click('record');
	assert.deepEqual(page.messages, ['ready']);
});

test('recording lets the host know and shows it listens', () => {
	const page = show();
	start(page);
	assert.deepEqual(page.last(), recording(true));
	assert.equal(page.el('record').getAttribute('aria-pressed'), 'true');
	assert.equal(page.text('record'), T('shortcut_sequences.editor.recording'));
});

test('a second click stops it and the button is as before', () => {
	const page = show();
	start(page);
	start(page);
	assert.deepEqual(page.last(), recording(false));
	assert.equal(page.el('record').getAttribute('aria-pressed'), 'false');
	assert.equal(page.text('record'), T('shortcut_sequences.editor.record'));
	start(page);
	assert.deepEqual(page.last(), recording(true));
});

test('starting empties the draft', () => {
	const page = show();
	page.check('step-0-primary', true);
	page.choose('step-0-key', 'k');
	assert.notEqual(page.text('draft'), '');
	start(page);
	assert.equal(page.text('draft'), '');
	assert.equal(page.el('choose').disabled, true);
});

test('each key is shown as it is read, and time ends the recording', () => {
	const page = show({ settings: { next_key_timeout_ms: 2000 } });
	start(page);
	const event = chord(page, 'k', 0);
	assert.equal(event.prevented, true);
	assert.equal(event.stopped, true);
	assert.equal(page.text('draft'), `${CTRL} + K`);
	assert.deepEqual(
		[...page.timers.values()].map((timer) => timer.ms),
		[2000]
	);
	down(page, 'w', { timeStamp: 100 });
	assert.equal(page.text('draft'), `${CTRL} + K, W`);
	assert.equal(page.timers.size, 1, 'the earlier timer is stopped');
	page.elapse();
	assert.deepEqual(page.last(), recording(false));
	assert.equal(page.text('draft'), `${CTRL} + K, W`);
	page.click('choose');
	assert.deepEqual(page.last(), { session, action: 'assign', trigger: 'seq-primary_k-w' });
});

test('the double tap window stored decides between a double tap and two keys', () => {
	const press = (gap) => {
		const page = show({ settings: { double_tap_window_ms: 200 } });
		start(page);
		chord(page, 'k', 1000);
		chord(page, 'k', 1000 + gap);
		page.elapse();
		page.click('choose');
		return page.last().trigger;
	};
	assert.equal(press(200), 'double-primary_k');
	assert.equal(press(201), 'seq-primary_k-primary_k');
});

test('the stored leader is written as its token', () => {
	const page = show({ settings: { leader: 'alt_space' } });
	start(page);
	down(page, ' ', { code: 'Space', altKey: true });
	down(page, 'w', { timeStamp: 100 });
	page.elapse();
	page.click('choose');
	assert.equal(page.last().trigger, 'seq-leader-w');
});

test('Escape ends the recording with nothing read', () => {
	const page = show();
	start(page);
	chord(page, 'k', 0);
	down(page, 'Escape');
	assert.deepEqual(page.last(), recording(false));
	assert.equal(page.text('draft'), '');
	assert.deepEqual(page.items('draft-problems'), []);
	assert.equal(page.el('choose').disabled, true);
	assert.equal(page.timers.size, 0);
});

test('two modifiers let go together end the recording at once', () => {
	const page = show();
	start(page);
	down(page, 'Control', { code: 'ControlLeft', ctrlKey: true });
	down(page, 'Shift', { code: 'ShiftRight', ctrlKey: true, shiftKey: true });
	up(page, 'Shift', { code: 'ShiftRight', ctrlKey: true });
	assert.deepEqual(page.last(), recording(true));
	up(page, 'Control', { code: 'ControlLeft' });
	assert.deepEqual(page.last(), recording(false));
	assert.equal(
		page.text('draft'),
		T('shortcut_sequences.editor.released', {
			keys: `${key('left_ctrl')} + ${key('right_shift')}`
		})
	);
});

test('a modifier going down reads no step yet', () => {
	const page = show();
	start(page);
	const event = down(page, 'Control', { code: 'ControlLeft', ctrlKey: true });
	assert.equal(event.prevented, true);
	assert.equal(page.text('draft'), '');
	assert.equal(page.timers.size, 0);
});

test('an incomplete recording says why nothing can be chosen', () => {
	const page = show();
	start(page);
	chord(page, 'k', 0);
	page.elapse();
	assert.deepEqual(page.items('draft-problems'), [T('shortcut_sequences.editor.problem.one_step')]);
	assert.equal(page.el('choose').disabled, true);
});

test('a recording with no key says nothing', () => {
	const page = show();
	start(page);
	start(page);
	assert.deepEqual(page.items('draft-problems'), []);
});

test('keys the grammar refuses are said', () => {
	const page = show();
	start(page);
	down(page, 'a');
	down(page, 'b', { timeStamp: 10 });
	page.elapse();
	assert.deepEqual(page.items('draft-problems'), [T('shortcut_sequences.editor.problem.invalid')]);
});

test('Tab is left to the browser: the focus is never trapped', () => {
	const page = show();
	start(page);
	const event = down(page, 'Tab');
	assert.equal(event.prevented, false);
	assert.equal(event.stopped, false);
	assert.equal(page.text('draft'), '');
});

test('keys pass through when nothing is recorded', () => {
	const page = show();
	assert.equal(down(page, 'a').prevented, false);
	assert.equal(up(page, 'a').prevented, false);
});

test('leaving the button ends the recording, once', () => {
	const page = show();
	start(page);
	page.el('record').fire('blur');
	assert.deepEqual(page.last(), recording(false));
	const count = page.messages.length;
	page.el('record').fire('blur');
	assert.equal(page.messages.length, count);
});

test('Escape while recording does not close the window', () => {
	const page = show();
	start(page);
	const count = page.messages.length;
	page.document.fire('keydown', { key: 'Escape' });
	assert.equal(page.messages.length, count);
	start(page);
	page.document.fire('keydown', { key: 'Escape' });
	assert.equal(page.last().action, 'cancel');
});

test('a new state of the host keeps the keys being recorded', () => {
	const page = show();
	start(page);
	chord(page, 'k', 0);
	page.send(hostState({ bindings: [binding('double-shift')] }));
	down(page, 'w', { timeStamp: 100 });
	page.elapse();
	page.click('choose');
	assert.equal(page.last().trigger, 'seq-primary_k-w');
});
