// tools/test/test-mutation-shortcut-sequences-editor-compose.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor, Composing From Lists
 * DESCRIPTION:
 * Composes a trigger with the check boxes and lists of the editor page and
 * reads what it draws: the preview, what is wrong with it, what it would
 * displace, and whether the action can be chosen.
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
const times = (keys, n) => T('shortcut_sequences.editor.times', { keys, n });
const problem = (name, values) => T(`shortcut_sequences.editor.problem.${name}`, values);

const show = (changes = {}) => loadEditor(hostState(changes));

/** Picks the kind of trigger to compose. */
const kind = (page, value) => page.choose('kind', value);
/** Checks or unchecks a modifier of a step. */
const role = (page, step, name, on = true) => page.check(`step-${step}-${name}`, on);
/** Picks the key of a step. */
const press = (page, step, name) => page.choose(`step-${step}-key`, name);

/** The draft as the page shows it. */
function draft(page) {
	return {
		text: page.text('draft'),
		problems: page.items('draft-problems'),
		choosable: !page.el('choose').disabled
	};
}

const EMPTY = { text: '', problems: [], choosable: false };

test('the kinds are listed, a double tap chosen with one step', () => {
	const page = show();
	assert.deepEqual(
		page.el('kind').children.map((node) => [node.value, node.textContent]),
		[
			...[2, 3, 4, 5].map((n) => [String(n), T('shortcut_sequences.editor.kind.taps', { n })]),
			['sequence', T('shortcut_sequences.editor.kind.sequence')],
			['release', T('shortcut_sequences.editor.kind.release')]
		]
	);
	assert.equal(page.el('steps').children.length, 1);
	assert.deepEqual(draft(page), EMPTY);
});

test('one step: a box per modifier of the host and a list of keys', () => {
	const page = show();
	const box = page.el('steps').children[0].children[0];
	assert.equal(box.className, 'step');
	const [legend, modifiers, keys] = box.children;
	assert.equal(legend.textContent, T('shortcut_sequences.editor.step', { n: 1 }));
	assert.equal(modifiers.className, 'row');
	assert.deepEqual(
		modifiers.children.map((item) => item.className),
		['check', 'check', 'check', 'check']
	);
	assert.deepEqual(
		modifiers.children.map((item) => [
			item.children[0].id,
			item.children[0].type,
			item.children[0].checked,
			item.children[1].getAttribute('for'),
			item.children[1].textContent
		]),
		[
			['step-0-primary', 'checkbox', false, 'step-0-primary', CTRL],
			['step-0-alt', 'checkbox', false, 'step-0-alt', key('alt')],
			['step-0-meta', 'checkbox', false, 'step-0-meta', key('super')],
			['step-0-shift', 'checkbox', false, 'step-0-shift', key('shift')]
		]
	);
	assert.equal(keys.className, 'field');
	assert.equal(keys.children[0].textContent, T('keyviz.key'));
	assert.equal(keys.children[0].getAttribute('for'), 'step-0-key');
	const options = keys.children[1].children;
	assert.equal(options[0].textContent, T('shortcut_sequences.editor.modifier_alone'));
	assert.equal(options[0].selected, true);
	assert.equal(options[1].value, 'a');
	assert.equal(options[1].textContent, 'A');
	assert.equal(options[1].selected, false);
	assert.equal(options.length, 1 + 36 + 7);
	assert.equal(page.el('step-0-key').value, '');
});

test('a Mac composes with its own modifiers', () => {
	const page = show({ platform: 'macos' });
	const boxes = page.el('steps').children[0].children[0].children[1].children;
	assert.deepEqual(
		boxes.map((item) => item.children[1].textContent),
		['Cmd', 'Ctrl', 'Option', key('shift')]
	);
});

test('a sequence has four steps, only the first may be a modifier alone', () => {
	const page = show();
	kind(page, 'sequence');
	const steps = page.el('steps').children;
	assert.equal(steps.length, 4);
	assert.deepEqual(
		steps.map((item) => item.children[0].children[0].textContent),
		[1, 2, 3, 4].map((n) => T('shortcut_sequences.editor.step', { n }))
	);
	const first = (index) => page.el(`step-${index}-key`).children[0].textContent;
	assert.equal(first(0), T('shortcut_sequences.editor.modifier_alone'));
	for (const index of [1, 2, 3]) assert.equal(first(index), T('common.none'));
	assert.deepEqual(draft(page), EMPTY);
});

test('a double tap composed is previewed and can be bound', () => {
	const page = show();
	role(page, 0, 'primary');
	press(page, 0, 'k');
	assert.deepEqual(draft(page), {
		text: times(`${CTRL} + K`, 2),
		problems: [],
		choosable: true
	});
	page.click('choose');
	assert.deepEqual(page.last(), { session, action: 'assign', trigger: 'double-primary_k' });
});

test('more presses and a modifier alone make their trigger', () => {
	const page = show();
	kind(page, '3');
	role(page, 0, 'shift');
	assert.equal(draft(page).text, times(key('shift'), 3));
	role(page, 0, 'primary');
	page.click('choose');
	assert.equal(draft(page).choosable, false, 'two modifiers are no step');
	role(page, 0, 'shift', false);
	page.click('choose');
	assert.equal(page.last().trigger, 'tap3-primary');
});

test('a key alone is refused and nothing can be chosen', () => {
	const page = show();
	press(page, 0, 'a');
	assert.deepEqual(draft(page), {
		text: '',
		problems: [problem('invalid')],
		choosable: false
	});
	const before = page.messages.length;
	page.click('choose');
	assert.equal(page.messages.length, before);
});

test('a sequence asks for a second key, then says what is wrong', () => {
	const page = show();
	kind(page, 'sequence');
	role(page, 0, 'primary');
	press(page, 0, 'k');
	assert.deepEqual(draft(page).problems, [problem('one_step')]);
	assert.equal(draft(page).choosable, false);
	press(page, 1, 'w');
	assert.deepEqual(draft(page), { text: `${CTRL} + K, W`, problems: [], choosable: true });
	page.click('choose');
	assert.equal(page.last().trigger, 'seq-primary_k-w');
	role(page, 0, 'primary', false);
	assert.deepEqual(draft(page).problems, [problem('invalid')]);
});

test('empty steps between two keys are skipped', () => {
	const page = show();
	kind(page, 'sequence');
	role(page, 0, 'alt');
	press(page, 2, 'x');
	page.click('choose');
	assert.equal(page.last().trigger, 'seq-alt-x');
});

test('clearing every step empties the draft', () => {
	const page = show();
	press(page, 0, 'a');
	press(page, 0, '');
	assert.deepEqual(draft(page), EMPTY);
});

test('a release is composed from two lists of physical keys', () => {
	const page = show();
	kind(page, 'release');
	const rows = page.el('steps').children;
	assert.deepEqual(
		rows.map((item) => [
			item.className,
			item.children[0].textContent,
			item.children[0].getAttribute('for'),
			item.children[1].value
		]),
		[
			['field', `${T('keyviz.key')} 1`, 'release-0', 'left_ctrl'],
			['field', `${T('keyviz.key')} 2`, 'release-1', 'left_shift']
		]
	);
	assert.deepEqual(
		page.el('release-0').children.map((node) => [node.value, node.textContent]),
		['left_ctrl', 'left_shift', 'right_shift'].map((name) => [name, key(name)])
	);
	const keys = `${key('left_ctrl')} + ${key('left_shift')}`;
	assert.equal(draft(page).text, T('shortcut_sequences.editor.released', { keys }));
	page.choose('release-0', 'right_shift');
	page.click('choose');
	assert.equal(page.last().trigger, 'release-left_shift-right_shift');
	page.choose('release-1', 'right_shift');
	assert.deepEqual(draft(page), EMPTY);
});

/** Composes a double Ctrl+K. */
function composeDoubleK(page) {
	role(page, 0, 'primary');
	press(page, 0, 'k');
}

test('a trigger the user already bound is refused as taken', () => {
	const page = show({ bindings: [binding('double-primary_k')] });
	composeDoubleK(page);
	assert.deepEqual(draft(page), {
		text: times(`${CTRL} + K`, 2),
		problems: [problem('duplicate', { other: times(`${CTRL} + K`, 2) })],
		choosable: false
	});
});

test('a switched off trigger of the user can be bound again', () => {
	const page = show({ bindings: [binding('double-primary_k', { action: 'none' })] });
	composeDoubleK(page);
	assert.deepEqual(draft(page), { text: times(`${CTRL} + K`, 2), problems: [], choosable: true });
});

test('the same trigger as a shipped one replaces it without a word', () => {
	const shipped = binding('double-primary_k', { shipped: true, changed: false });
	const page = show({ bindings: [shipped] });
	composeDoubleK(page);
	assert.deepEqual(draft(page).problems, []);
	assert.equal(draft(page).choosable, true);
});

test('a shipped shortcut in the way is said to stop working', () => {
	const shipped = binding('seq-primary_k-w', { shipped: true, changed: false });
	const page = show({ bindings: [shipped] });
	composeDoubleK(page);
	assert.deepEqual(draft(page).problems, [problem('displaces', { other: `${CTRL} + K, W` })]);
	assert.equal(draft(page).choosable, true);
});

test('a shipped shortcut the user changed is the user’s own: it wins', () => {
	const changed = binding('seq-primary_k-w', { shipped: true, changed: true });
	const page = show({ bindings: [changed] });
	composeDoubleK(page);
	assert.deepEqual(draft(page).problems, [problem('overlap', { other: `${CTRL} + K, W` })]);
	assert.equal(draft(page).choosable, false);
});

test('a refused trigger says nothing about what it would displace', () => {
	const page = show({
		bindings: [
			binding('double-primary_k'),
			binding('seq-primary_k-w', { shipped: true, changed: false })
		]
	});
	composeDoubleK(page);
	assert.deepEqual(draft(page).problems, [
		problem('duplicate', { other: times(`${CTRL} + K`, 2) })
	]);
});

test('problems already in the list are not repeated in the draft', () => {
	const page = show({ bindings: [binding('double-primary_a'), binding('double-primary_a')] });
	composeDoubleK(page);
	assert.deepEqual(draft(page), { text: times(`${CTRL} + K`, 2), problems: [], choosable: true });
});

test('a shipped chord the system keeps is not said to stop working', () => {
	const shipped = binding('double-meta_l', { shipped: true, changed: false });
	const page = show({ bindings: [shipped] });
	composeDoubleK(page);
	assert.deepEqual(draft(page), { text: times(`${CTRL} + K`, 2), problems: [], choosable: true });
});

test('a chord the system keeps warns but can still be chosen', () => {
	const page = show({ platform: 'linux' });
	role(page, 0, 'meta');
	press(page, 0, 'l');
	assert.deepEqual(draft(page).problems, [
		problem('os_reserved', { other: `${key('super')} + L` })
	]);
	assert.equal(draft(page).choosable, true);
});

test('the draft names the tap-hold that takes its modifier and the layout switch', () => {
	const page = show({
		claimed: [{ role: 'shift', key: 'left_shift', label: 'Copy' }],
		free_roles: ['alt'],
		layout_switch: { pairs: [['left_ctrl', 'left_shift']], stopped: false }
	});
	role(page, 0, 'shift');
	assert.deepEqual(draft(page).problems, [
		T('shortcut_sequences.editor.claimed', { key: key('left_shift'), action: 'Copy' }),
		T('shortcut_sequences.editor.claimed_all')
	]);
	assert.equal(draft(page).choosable, true);
	kind(page, 'release');
	assert.deepEqual(draft(page).problems, [T('shortcut_sequences.editor.layout_switch.both')]);
});

test('a new state of the host keeps the kind and the draft', () => {
	const page = show();
	kind(page, 'sequence');
	role(page, 0, 'primary');
	press(page, 0, 'k');
	press(page, 1, 'w');
	page.send(hostState());
	assert.equal(page.el('kind').value, 'sequence');
	assert.equal(page.el('kind').children.length, 6);
	assert.equal(page.el('step-0-primary').checked, true, 'the steps composed are kept');
	assert.equal(page.el('step-1-key').value, 'w');
	assert.equal(draft(page).text, `${CTRL} + K, W`);
});

test('a new language redraws the kinds and keeps the one chosen', () => {
	const page = show();
	kind(page, 'release');
	page.window._i18n_strings = {
		...STRINGS,
		'shortcut_sequences.editor.kind.release': 'Relâcher deux touches'
	};
	page.document.fire('i18n:applied');
	assert.equal(page.el('kind').value, 'release');
	assert.equal(page.el('kind').children[5].textContent, 'Relâcher deux touches');
});

test('a new language redraws the list too', () => {
	const page = show({ bindings: [binding('double-shift', { action: 'none', shipped: true })] });
	page.window._i18n_strings = { ...STRINGS, 'menu.agent.off': 'Désactivé' };
	page.document.fire('i18n:applied');
	assert.equal(page.el('bindings').children[0].children[1].textContent, 'Désactivé');
});

test('a language applied before the host answers draws nothing', () => {
	const page = loadEditor();
	page.document.fire('i18n:applied');
	assert.equal(page.el('kind').children.length, 0);
});

test('a text missing from the language shows its key', () => {
	const strings = { ...STRINGS };
	delete strings['shortcut_sequences.editor.times'];
	const page = loadEditor(hostState({ bindings: [binding('double-primary_k')] }), { strings });
	assert.equal(
		page.el('bindings').children[0].children[0].textContent,
		'shortcut_sequences.editor.times'
	);
});

test('a placeholder without a value stays as written', () => {
	const strings = { ...STRINGS, 'shortcut_sequences.editor.step': 'Step {n} of {total}' };
	const page = loadEditor(hostState(), { strings });
	const legend = page.el('steps').children[0].children[0].children[0];
	assert.equal(legend.textContent, 'Step 1 of {total}');
});
