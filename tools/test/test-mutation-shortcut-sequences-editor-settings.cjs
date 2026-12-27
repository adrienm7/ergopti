// tools/test/test-mutation-shortcut-sequences-editor-settings.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor, Settings, Groups And The Host
 * DESCRIPTION:
 * The settings and group names of the editor page, the one message each control
 * sends, what the host's answers change, the focus across redraws and the two
 * ways out of the window.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	T,
	STRINGS,
	plain,
	hostState,
	binding,
	loadEditor
} = require('./support/shortcut-sequences-page.cjs');

const key = (name) => STRINGS[`key_name.${name}`];
const CTRL = key('ctrl');
const session = 'session-1';
const show = (changes = {}) => loadEditor(hostState(changes));
const options = (page, id) =>
	page.el(id).children.map((node) => [node.value, node.textContent, node.selected]);

test('each timing offers its presets and the stored value, smallest first', () => {
	const page = show({ settings: { double_tap_window_ms: 250 } });
	assert.deepEqual(
		options(page, 'double_tap_window_ms'),
		[200, 250, 300, 400].map((ms) => [String(ms), T('ui_apps.value_ms', { n: ms }), ms === 250])
	);
	assert.deepEqual(
		options(page, 'next_key_timeout_ms').map(([value, , selected]) => [value, selected]),
		[
			['1000', false],
			['1500', true],
			['2000', false]
		]
	);
	assert.deepEqual(
		options(page, 'hint_delay_ms').map(([value]) => value),
		['0', '500']
	);
});

test('the unknown continuation and the hints show what is stored', () => {
	const page = show({ settings: { unknown_continuation: 'report', show_hints: false } });
	assert.deepEqual(options(page, 'unknown_continuation'), [
		['pass', T('shortcut_sequences.editor.continuation.pass'), false],
		['report', T('shortcut_sequences.editor.continuation.report'), true]
	]);
	assert.equal(page.el('show_hints').checked, false);
	assert.equal(show().el('show_hints').checked, true);
});

test('each setting posts its value as it changes', () => {
	const page = show();
	const sent = (action) => {
		action();
		return page.last();
	};
	const setting = (name, value) => ({ session, action: 'setting', key: name, value });
	for (const name of ['double_tap_window_ms', 'next_key_timeout_ms', 'hint_delay_ms'])
		assert.deepEqual(
			sent(() => page.choose(name, '1000')),
			setting(name, Number(page.el(name).value))
		);
	assert.equal(typeof page.last().value, 'number');
	assert.deepEqual(
		sent(() => page.choose('unknown_continuation', 'report')),
		setting('unknown_continuation', 'report')
	);
	assert.deepEqual(
		sent(() => page.check('show_hints', false)),
		setting('show_hints', false)
	);
});

test('the leader setting draws its controls with the stored leader', () => {
	const unset = show();
	const [legend] = unset.el('leader').children;
	assert.equal(legend.textContent, T('menu.shortcuts.sequences.leader'));
	assert.equal(unset.el('leader-step-key').children[0].textContent, T('common.none'));
	assert.equal(unset.el('leader-step-key').value, '');
	const set = show({ settings: { leader: 'alt_space' } });
	assert.equal(set.el('leader-step-alt').checked, true);
	assert.equal(set.el('leader-step-primary').checked, false);
	assert.equal(set.el('leader-step-key').value, 'space');
	assert.equal(
		set.el('leader-step-key').children[0].textContent,
		T('shortcut_sequences.editor.modifier_alone')
	);
});

test('a leader is sent as it is composed, and a bare key is refused', () => {
	const page = show();
	page.check('leader-step-alt', true);
	assert.deepEqual(page.last(), { session, action: 'setting', key: 'leader', value: 'alt' });
	page.choose('leader-step-key', 'space');
	assert.equal(page.last().value, 'alt_space');
	const before = page.messages.length;
	page.check('leader-step-alt', false);
	assert.equal(page.messages.length, before);
	assert.equal(page.text('status'), T('shortcut_sequences.editor.problem.invalid'));
});

test('clearing the leader sends an empty one', () => {
	const page = show({ settings: { leader: 'alt' } });
	page.check('leader-step-alt', false);
	assert.deepEqual(page.last(), { session, action: 'setting', key: 'leader', value: '' });
});

/** The labels, inputs and values of the group names. */
function groups(page) {
	return page.el('groups').children.map((item) => {
		const [label, input] = item.children;
		return {
			item,
			label: label.textContent,
			for: label.getAttribute('for'),
			id: input.id,
			value: input.value,
			input
		};
	});
}

test('the key groups a sequence passes through can be named, in order', () => {
	const page = show({
		bindings: [
			binding('seq-primary_k-w-v-x'),
			binding('seq-primary_a-b'),
			binding('double-primary_k'),
			binding('seq-primary_z-q-r', { action: 'none' })
		],
		groups: { 'seq-primary_k-w': 'Windows' }
	});
	assert.equal(page.el('groups-section').hidden, false);
	const list = groups(page);
	assert.deepEqual(
		list.map((one) => [one.label, one.for, one.id, one.value]),
		[
			[`${CTRL} + K, W`, 'group-0', 'group-0', 'Windows'],
			[`${CTRL} + K, W, V`, 'group-1', 'group-1', '']
		]
	);
	for (const one of list) {
		assert.equal(one.item.className, 'field');
		assert.equal(one.input.type, 'text');
		assert.equal(one.input.autocomplete, 'off');
	}
});

test('a name is sent trimmed for its group', () => {
	const page = show({ bindings: [binding('seq-primary_k-w-v')] });
	const [one] = groups(page);
	one.input.value = '  Panes  ';
	one.input.fire('change');
	assert.deepEqual(page.last(), {
		session,
		action: 'group',
		prefix: 'seq-primary_k-w',
		label: 'Panes'
	});
});

test('a named group the grammar refuses is shown as written', () => {
	const page = show({ groups: { 'seq-primary_k': 'Old' } });
	assert.deepEqual(
		groups(page).map((one) => [one.label, one.value]),
		[['seq-primary_k', 'Old']]
	);
});

test('the groups are hidden when there are none', () => {
	const page = show({ bindings: [binding('seq-primary_k-w'), binding('double-primary_k')] });
	assert.equal(page.el('groups-section').hidden, true);
	assert.equal(page.items('groups').length, 0);
});

test('a saved change empties the draft and is announced', () => {
	const page = show();
	page.check('step-0-primary', true);
	page.choose('step-0-key', 'k');
	assert.equal(page.el('choose').disabled, false);
	page.send(hostState({ notice: 'saved' }));
	assert.equal(page.text('draft'), '');
	assert.equal(page.el('choose').disabled, true);
	assert.equal(page.text('status'), T('keepawake.library.saved'));
});

test('another notice keeps the draft and says its words', () => {
	const page = show();
	page.check('step-0-primary', true);
	page.choose('step-0-key', 'k');
	page.send(hostState({ notice: 'write_refused' }));
	assert.equal(page.el('choose').disabled, false);
	assert.equal(page.text('status'), T('shortcut_sequences.editor.write_refused'));
	page.send(hostState());
	assert.equal(page.text('status'), T('shortcut_sequences.editor.write_refused'));
});

test('a state of another session is ignored', () => {
	const page = show({ bindings: [binding('double-shift')] });
	page.send(hostState({ session: 'other' }));
	assert.equal(page.items('bindings').length, 1);
});

test('a row without options keeps a redraw working', () => {
	const bindings = [binding('double-shift', { action: 'none', shipped: true })];
	const page = show({ bindings });
	page.send(hostState({ bindings }));
	assert.equal(page.items('bindings').length, 1);
});

test('the focus returns to the control rebuilt by the redraw', () => {
	const bindings = [binding('double-primary_k')];
	const page = show({ bindings });
	page.el('binding-0-change').focus();
	const old = page.document.activeElement;
	page.send(hostState({ bindings }));
	assert.notEqual(page.document.activeElement, old);
	assert.equal(page.document.activeElement, page.el('binding-0-change'));
});

test('the focus of a removed row goes to the record button', () => {
	const page = show({ bindings: [binding('double-primary_k')] });
	page.el('binding-0-toggle').focus();
	page.send(hostState());
	assert.equal(page.document.activeElement, page.el('record'));
});

test('a focused control that stays is not focused again', () => {
	const page = show();
	page.el('close').focus();
	page.send(hostState());
	assert.equal(page.el('close').focused, 1);
	assert.equal(page.document.activeElement, page.el('close'));
});

test('a focused control that vanishes outside the list keeps nothing', () => {
	const page = show({ bindings: [], groups: { 'seq-primary_k-w': 'x' } });
	page.el('group-0').focus();
	const old = page.document.activeElement;
	page.send(hostState());
	assert.equal(page.document.activeElement, old);
	assert.equal(page.el('record').focused, 0);
});

test('close leaves the window, with the session once known', () => {
	const early = loadEditor();
	early.click('close');
	assert.deepEqual(early.last(), { action: 'cancel', session: '' });
	const page = show();
	page.click('close');
	assert.deepEqual(page.last(), { action: 'cancel', session });
});

test('Escape leaves the window, except during a composition', () => {
	const early = loadEditor();
	early.document.fire('keydown', { key: 'Escape' });
	assert.deepEqual(early.last(), { action: 'cancel', session: '' });
	const page = show();
	const count = page.messages.length;
	page.document.fire('keydown', { key: 'Escape', isComposing: true });
	page.document.fire('keydown', { key: 'Escape', keyCode: 229 });
	page.document.fire('keydown', { key: 'Enter' });
	assert.equal(page.messages.length, count);
	page.document.fire('keydown', { key: 'Escape', keyCode: 27 });
	assert.deepEqual(plain(page.last()), { action: 'cancel', session });
});
