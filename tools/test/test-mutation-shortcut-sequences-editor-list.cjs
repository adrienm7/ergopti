// tools/test/test-mutation-shortcut-sequences-editor-list.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor, The Bound Shortcuts
 * DESCRIPTION:
 * Runs the editor page over a small DOM and reads its list: the names of the
 * keys, what is wrong with each shortcut, its buttons, its options, and the one
 * message each control sends.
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
const SHIFT = key('shift');
const session = 'session-1';

/** The parts of one row of the list. */
function row(page, index = 0) {
	const node = page.el('bindings').children[index];
	const [keys, action, problems, actions, details] = node.children;
	return {
		node,
		keys,
		action,
		problems: problems.children.map((item) => item.textContent),
		problemList: problems,
		actions: actions.children,
		actionBox: actions,
		details
	};
}

const show = (bindings, changes = {}) => loadEditor(hostState({ bindings, ...changes }));

test('the page says it is ready, then lists nothing as empty', () => {
	const page = loadEditor();
	assert.deepEqual(page.messages, ['ready']);
	page.send(hostState());
	assert.equal(page.el('list-empty').hidden, false);
	assert.equal(page.items('bindings').length, 0);
	page.send(hostState({ bindings: [binding('double-shift')] }));
	assert.equal(page.el('list-empty').hidden, true);
});

test('keys are named as the keyboard of the host shows them', () => {
	const page = show([
		binding('double-primary_k'),
		binding('seq-primary_shift_t-x-period'),
		binding('tap3-alt_space'),
		binding('seq-alt_capslock-comma-quote-sc029'),
		binding('release-left_ctrl-left_shift')
	]);
	const names = [0, 1, 2, 3, 4].map((index) => row(page, index).keys.textContent);
	assert.deepEqual(names, [
		T('shortcut_sequences.editor.times', { keys: `${CTRL} + K`, n: 2 }),
		`${CTRL} + ${SHIFT} + T, X, .`,
		T('shortcut_sequences.editor.times', { keys: `${key('alt')} + ${key('space')}`, n: 3 }),
		`${key('alt')} + ${key('caps_lock')}, ,, ', ²`,
		T('shortcut_sequences.editor.released', {
			keys: `${key('left_ctrl')} + ${key('left_shift')}`
		})
	]);
	assert.equal(row(page, 0).keys.className, 'keys');
	assert.equal(row(page, 0).keys.id, 'binding-0-keys');
});

test('the modifiers are the Mac ones on a Mac and the meta key is Win on Windows', () => {
	const mac = show([binding('seq-primary_k-secondary_a-alt_b')], { platform: 'macos' });
	assert.equal(row(mac).keys.textContent, 'Cmd + K, Ctrl + A, Option + B');
	const win = show([binding('double-meta_x')], { platform: 'windows' });
	assert.equal(
		row(win).keys.textContent,
		T('shortcut_sequences.editor.times', { keys: 'Win + X', n: 2 })
	);
});

test('the leader is named by its own keys, or said to be unset', () => {
	const bindings = [binding('seq-leader-w')];
	const set = show(bindings, { settings: { leader: 'alt_space' } });
	assert.equal(row(set).keys.textContent, `${key('alt')} + ${key('space')}, W`);
	assert.deepEqual(row(set).problems, []);
	const unset = show(bindings);
	assert.equal(row(unset).keys.textContent, `${T('shortcut_sequences.leader_unset')}, W`);
	assert.deepEqual(row(unset).problems, [T('shortcut_sequences.editor.problem.no_leader')]);
});

test('a trigger the grammar refuses is shown as written, with no way to change it', () => {
	const page = show([binding('seq-primary_k')]);
	const line = row(page);
	assert.equal(line.keys.textContent, 'seq-primary_k');
	assert.deepEqual(line.problems, [T('shortcut_sequences.editor.problem.invalid')]);
	assert.deepEqual(
		line.actions.map((button) => button.id),
		['binding-0-toggle']
	);
	assert.equal(line.details, undefined);
});

test('each problem of the shared check is said in its own words', () => {
	const only = (trigger, changes) => row(show([binding(trigger)], changes)).problems;
	const ctrlK = `${CTRL} + K`;
	assert.deepEqual(only('tap7-primary_k'), [
		T('shortcut_sequences.editor.problem.too_many_taps', { n: 5 })
	]);
	assert.deepEqual(only('double-primary_k', { slots: ['primary_k'] }), [
		T('shortcut_sequences.editor.problem.slot_taken', { other: ctrlK })
	]);
	const reserved = only('double-meta_l', { platform: 'linux' });
	assert.deepEqual(reserved, [
		T('shortcut_sequences.editor.problem.os_reserved', { other: `${key('super')} + L` })
	]);
	const scoped = show([binding('double-primary_k', { scope: 'only' })]);
	assert.deepEqual(row(scoped).problems, [T('shortcut_sequences.editor.problem.invalid_scope')]);
});

test('a clash names the other shortcut', () => {
	const twice = show([binding('double-primary_k'), binding('double-primary_k')]);
	const name = T('shortcut_sequences.editor.times', { keys: `${CTRL} + K`, n: 2 });
	// Both rows write the same trigger, so both show what is wrong with it.
	for (const index of [0, 1])
		assert.deepEqual(row(twice, index).problems, [
			T('shortcut_sequences.editor.problem.duplicate', { other: name })
		]);
	const prefix = show([binding('seq-primary_k-w'), binding('seq-primary_k-w-v')]);
	assert.deepEqual(row(prefix, 1).problems, [
		T('shortcut_sequences.editor.problem.overlap', { other: `${CTRL} + K, W` })
	]);
});

test('two shortcuts in different applications do not clash, in all of them they do', () => {
	const apart = show([
		binding('double-primary_k', { scope: 'only', apps: ['code'] }),
		binding('double-primary_k', { scope: 'except', apps: ['code'] })
	]);
	assert.deepEqual(row(apart, 1).problems, []);
	const meeting = show([
		binding('double-primary_k', { scope: 'only', apps: ['code'] }),
		binding('double-primary_k', { scope: 'all', apps: ['ignored'] })
	]);
	assert.equal(row(meeting, 1).problems.length, 1);
});

test('the lone modifier a tap-hold owns is named with what its tap runs', () => {
	const claimed = [{ role: 'shift', key: 'left_shift', label: 'Copy' }];
	const page = show([binding('double-shift')], { claimed });
	assert.deepEqual(row(page).problems, [
		T('shortcut_sequences.editor.claimed', { key: key('left_shift'), action: 'Copy' })
	]);
	const dance = show([binding('double-shift')], {
		claimed: [{ role: 'shift', key: 'left_shift', label: '' }],
		free_roles: ['alt']
	});
	assert.deepEqual(row(dance).problems, [
		T('shortcut_sequences.editor.claimed', {
			key: key('left_shift'),
			action: T('shortcut_sequences.editor.claimed_dance')
		}),
		T('shortcut_sequences.editor.claimed_all')
	]);
});

test('a claim on another key, or a shortcut with a key, says nothing', () => {
	const claimed = [{ role: 'shift', key: 'left_shift', label: 'Copy' }];
	const page = show([binding('double-alt'), binding('double-shift_k')], {
		claimed,
		free_roles: []
	});
	assert.deepEqual(row(page, 0).problems, []);
	assert.deepEqual(row(page, 1).problems, []);
	assert.doesNotMatch(row(page, 0).node.textContent, /Copy/);
});

test('a sequence that starts with the leader is claimed by the key of the leader', () => {
	const claimed = [{ role: 'alt', key: 'alt', label: 'Menu' }];
	const page = show([binding('seq-leader-w')], {
		claimed,
		free_roles: ['alt'],
		settings: { leader: 'alt' }
	});
	assert.deepEqual(row(page).problems, [
		T('shortcut_sequences.editor.claimed', { key: key('alt'), action: 'Menu' })
	]);
});

test('a release that also switches the layout says what will happen', () => {
	const pairs = [['left_ctrl', 'left_shift']];
	const run = (layout_switch, trigger = 'release-left_ctrl-left_shift') =>
		row(show([binding(trigger)], { layout_switch })).problems;
	assert.deepEqual(run({ pairs, stopped: false }), [
		T('shortcut_sequences.editor.layout_switch.both')
	]);
	assert.deepEqual(run({ pairs, stopped: true }), [
		T('shortcut_sequences.editor.layout_switch.stopped')
	]);
	assert.deepEqual(run({ pairs, stopped: true }, 'release-left_ctrl-right_shift'), []);
	assert.deepEqual(run({ pairs, stopped: true }, 'double-shift'), []);
});

test('a shortcut switched off keeps no problem, no options, and can be switched on', () => {
	const page = show([binding('double-shift', { action: 'none', shipped: true, label: 'x' })], {
		claimed: [{ role: 'shift', key: 'left_shift', label: 'Copy' }]
	});
	const line = row(page);
	assert.equal(line.action.textContent, T('menu.agent.off'));
	assert.equal(line.action.className, 'action');
	assert.equal(line.problemList.className, 'problems');
	assert.equal(line.actionBox.className, 'actions');
	assert.deepEqual(line.problems, []);
	assert.equal(line.details, undefined);
	assert.deepEqual(
		line.actions.map((button) => button.textContent),
		[T('shortcut_sequences.editor.choose'), T('shortcut_sequences.editor.switch_on')]
	);
	assert.equal(line.actions[1].id, 'binding-0-toggle');
	line.actions[1].fire('click');
	assert.deepEqual(page.last(), { session, action: 'restore', trigger: 'double-shift' });
});

test('each button of a row posts one message about its trigger', () => {
	const page = show([binding('double-primary_k', { label: 'Select the line' })]);
	const line = row(page);
	assert.equal(line.action.textContent, 'Select the line');
	const [change, remove] = line.actions;
	assert.deepEqual(
		line.actions.map((button) => [button.id, button.textContent, button.type]),
		[
			['binding-0-change', T('shortcut_sequences.editor.choose'), 'button'],
			['binding-0-toggle', T('button.remove'), 'button']
		]
	);
	for (const button of line.actions)
		assert.equal(button.getAttribute('aria-describedby'), 'binding-0-keys');
	const before = page.messages.length;
	change.fire('click');
	assert.deepEqual(page.last(), { session, action: 'assign', trigger: 'double-primary_k' });
	remove.fire('click');
	assert.deepEqual(page.last(), { session, action: 'remove', trigger: 'double-primary_k' });
	assert.equal(page.messages.length, before + 2);
});

test('a shipped shortcut in use is switched off, not removed', () => {
	const page = show([binding('double-shift', { shipped: true, changed: false })]);
	const toggle = row(page).actions[1];
	assert.equal(toggle.textContent, T('shortcut_sequences.editor.switch_off'));
	toggle.fire('click');
	assert.deepEqual(page.last(), { session, action: 'remove', trigger: 'double-shift' });
});

/** The controls of the options of the first row. */
function options(page) {
	const details = row(page).details;
	const get = (name) => details.all().find((node) => node.id === `binding-0-${name}`);
	return {
		details,
		summary: details.children[0],
		swallow: get('swallow'),
		scope: get('scope'),
		apps: get('apps'),
		save: get('save'),
		example: get('example'),
		appsField: get('apps') && get('apps').parent,
		label: (node) => details.byTag('label').find((one) => one.getAttribute('for') === node.id)
	};
}

test('the options of a repeated tap offer to swallow the first presses', () => {
	const page = show([binding('double-primary_k', { swallow: true })]);
	const form = options(page);
	assert.equal(form.details.id, 'binding-0-details');
	assert.equal(form.details.className, 'options');
	assert.equal(form.summary.textContent, T('shortcut_sequences.editor.options'));
	assert.equal(form.summary.id, 'binding-0-options');
	assert.equal(form.swallow.type, 'checkbox');
	assert.equal(form.swallow.checked, true);
	assert.equal(form.swallow.parent.className, 'check');
	assert.equal(form.label(form.swallow).textContent, T('shortcut_sequences.editor.swallow'));
	assert.equal(options(show([binding('double-primary_k')])).swallow.checked, false);
	assert.equal(options(show([binding('seq-primary_k-w')])).swallow, undefined);
});

test('the options show where the shortcut works and which applications', () => {
	const page = show([binding('double-primary_k', { scope: 'except', apps: ['code', 'vim'] })]);
	const form = options(page);
	assert.deepEqual(
		form.scope.children.map((node) => [node.value, node.textContent, node.selected]),
		[
			['all', T('shortcut_sequences.editor.scope.all'), false],
			['only', T('shortcut_sequences.editor.scope.only'), false],
			['except', T('shortcut_sequences.editor.scope.except'), true]
		]
	);
	assert.equal(form.label(form.scope).textContent, T('shortcut_sequences.editor.scope'));
	assert.equal(form.scope.parent.className, 'field');
	assert.equal(form.apps.type, 'text');
	assert.equal(form.apps.value, 'code, vim');
	assert.equal(form.apps.autocomplete, 'off');
	assert.equal(form.apps.spellcheck, false);
	assert.equal(form.apps.getAttribute('aria-describedby'), 'binding-0-example');
	assert.equal(form.label(form.apps).textContent, T('shortcut_sequences.editor.apps'));
	assert.equal(form.example.textContent, 'firefox, code');
	assert.equal(form.example.className, 'note');
	assert.equal(form.appsField.className, 'field');
	assert.equal(form.appsField.hidden, false);
	assert.equal(form.save.textContent, T('button.save'));
	assert.equal(form.save.getAttribute('aria-describedby'), 'binding-0-keys');
});

test('the example of an application follows the host', () => {
	const example = (platform) =>
		options(show([binding('double-primary_k')], { platform })).example.textContent;
	assert.equal(example('windows'), 'code.exe, winword.exe');
	assert.equal(example('macos'), 'com.apple.Safari, com.apple.mail');
});

test('the applications are hidden while it works everywhere', () => {
	const page = show([binding('double-primary_k')]);
	const form = options(page);
	assert.equal(form.appsField.hidden, true);
	form.scope.value = 'only';
	form.scope.fire('change');
	assert.equal(form.appsField.hidden, false);
	form.scope.value = 'all';
	form.scope.fire('change');
	assert.equal(form.appsField.hidden, true);
});

test('saving sends the applications typed, trimmed and without blanks', () => {
	const page = show([binding('double-primary_k')]);
	const form = options(page);
	form.swallow.checked = true;
	form.scope.value = 'only';
	form.apps.value = ' code , ,vim ,';
	form.save.fire('click');
	assert.deepEqual(page.last(), {
		session,
		action: 'options',
		trigger: 'double-primary_k',
		swallow: true,
		scope: 'only',
		apps: ['code', 'vim']
	});
	form.scope.value = 'all';
	form.apps.value = 'left over';
	const count = page.messages.length;
	form.save.fire('click');
	assert.equal(page.messages.length, count + 1, 'everywhere needs no application');
	assert.deepEqual(plain(page.last().apps), [], 'a name left in the hidden field is not sent');
});

test('a scope without an application is refused and the field takes the focus', () => {
	const page = show([binding('double-primary_k')]);
	const form = options(page);
	form.scope.value = 'except';
	form.apps.value = ' , ';
	const before = page.messages.length;
	form.save.fire('click');
	assert.equal(page.messages.length, before);
	assert.equal(page.text('status'), T('shortcut_sequences.editor.problem.invalid_scope'));
	assert.equal(page.document.activeElement, form.apps);
});

test('a row switched off is left out of the clashes', () => {
	const page = show([binding('double-primary_k', { action: 'none' }), binding('double-primary_k')]);
	assert.deepEqual(row(page, 1).problems, []);
});
