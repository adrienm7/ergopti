// tools/test/web-layout-editor-mutation/test-mutation-home-row-window.cjs

/**
 * ==============================================================================
 * MODULE: Home Row Window Display And Test Field
 * DESCRIPTION:
 * What the window of the home row modifiers shows: each key in words, the
 * choice under the chosen key, the times, and the field whose letters say how
 * they were understood.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	BOARD,
	hostState,
	keysOf,
	loadHomeRow
} = require('../ui-pages/support/mutation-home-row-page.cjs');

const HAND = {
	left: 'layout_analysis.details.hand_left',
	right: 'layout_analysis.details.hand_right',
	both: 'home_row.both_hands'
};
const MODIFIER = { super: 'key_name.super', ctrl: 'key_name.ctrl', shift: 'key_name.shift' };

/** An opened window, its ready message consumed. */
function opened(over) {
	const page = loadHomeRow();
	page.open(over);
	return page;
}

test('the switches, the reason and the restart follow the state', () => {
	const page = opened();
	const checked = () => ['enabled', 'opposite', 'one-shots'].map((id) => page.el(id).checked);
	assert.deepEqual(checked(), [false, true, false]);
	assert.equal(page.el('layer-hand-field').hidden, true);
	assert.equal(page.el('reason').hidden, true);
	assert.equal(page.el('reason').textContent, '');
	assert.equal(page.el('restart-section').hidden, true);
	page.open({
		reason: 'home_row.off_reason',
		needs_restart: true,
		settings: { enabled: true, opposite_hand: false, layer_one_shots: true, one_shot_hand: 'both' }
	});
	assert.deepEqual(checked(), [true, false, true]);
	assert.equal(page.el('layer-hand-field').hidden, false);
	assert.equal(page.el('layer-hand').value, 'both');
	assert.deepEqual(page.options('layer-hand'), Object.entries(HAND));
	assert.equal(page.el('reason').hidden, false);
	assert.equal(page.el('reason').textContent, 'home_row.off_reason');
	assert.equal(page.el('restart-section').hidden, false);
});

test('the orders are read from the little finger, the system’s own one recommended', () => {
	const page = opened();
	const names = (...ids) => ids.map((id) => `key_name.${id}`).join(', ');
	assert.deepEqual(page.options('order'), [
		['gacs', `${names('super', 'alt', 'ctrl', 'shift')} (home_row.recommended)`],
		['gasc', names('super', 'alt', 'shift', 'ctrl')],
		['cags', names('ctrl', 'alt', 'super', 'shift')],
		['sacg', names('shift', 'alt', 'ctrl', 'super')]
	]);
	assert.equal(page.el('order').value, 'gacs');
	page.open({ settings: { keys: keysOf('sacg') } });
	assert.equal(page.el('order').value, 'sacg');
	page.open({ settings: { keys: { ...keysOf('gacs'), KeyA: 'ctrl' } } });
	assert.equal(page.el('order').value, 'own');
	assert.deepEqual(page.options('order').at(-1), ['own', 'home_row.own_order']);
});

test('a home row key says its hand and what it holds', () => {
	const page = opened();
	const words = `A, ${HAND.left}, keyboards_editor.hold = ${MODIFIER.super}`;
	assert.deepEqual(page.key('KeyA'), {
		classes: ['hr-left'],
		name: words,
		tooltip: words,
		description: HAND.left,
		action: { words: 'A', name: words, held: MODIFIER.super }
	});
	assert.equal(page.key('Semicolon').classes[0], 'hr-right');
	page.open({ settings: { keys: { ...keysOf('gacs'), KeyA: '' } } });
	const bare = `A, ${HAND.left}`;
	assert.deepEqual(page.key('KeyA').action, { words: 'A', name: bare });
	assert.equal(page.key('KeyA').name, bare);
});

test('another key says its hand under its own short name, both hands when it has none', () => {
	const page = opened();
	assert.deepEqual(page.key('Space'), {
		classes: ['hr-both'],
		name: `key_name.space, ${HAND.both}`,
		tooltip: `key_name.space, ${HAND.both}`,
		description: HAND.both,
		caption: 'layer_editor.key.space',
		captionSize: 'word'
	});
	// A character key the layout was not read on prints a bare cap, not its code.
	assert.equal(page.key('KeyQ').caption, '\u00a0');
	page.open({ levels: { base: { KeyQ: 'b' } } });
	assert.equal(page.key('KeyQ').caption, 'B');
});

test('a Mac draws its own keyboard, its arrows left out', () => {
	const page = opened({ platform: 'macos' });
	assert.equal(page.board().geometry.id, 'apple_iso');
	assert.deepEqual(page.key('ArrowUp'), { hidden: true });
	assert.deepEqual(page.key('ArrowLeft'), { hidden: true });
	assert.equal(page.board().options.keys.KeyA.action.held, 'key_name.ctrl');
	assert.equal(page.key('MetaLeft').name, `key_name.left_command, ${HAND.both}`);
	assert.equal(page.options('order')[2][1].endsWith('(home_row.recommended)'), true);
});

test('the drawing is one layer of the keyboard of the system, focused on a finger', () => {
	const page = opened();
	const config = page.board();
	assert.equal(config.model.name, 'Ergopti');
	assert.equal(Object.keys(config.model.keys).length, 0);
	assert.equal(config.geometry.id, 'iso');
	assert.equal(config.layerKeys, false);
	assert.equal(config.focusKey, 'KeyA');
	assert.equal(config.options.name, 'home_row.title');
	assert.equal(config.options.single, 'base');
	assert.equal(page.drawings.at(-1).container, page.el('board'));
	const codes = config.geometry.keys.filter((key) => key.code).map((key) => key.id);
	assert.equal(Object.keys(config.options.keys).join(), [...codes].join());
});

test('a home row key chosen offers the modifiers, its own one selected', () => {
	const page = opened();
	assert.equal(page.el('chosen-field').hidden, true);
	page.board().onKey({ key: { id: 'KeyF' } });
	assert.equal(page.el('chosen-field').hidden, false);
	assert.equal(page.el('chosen-label').textContent, 'F = keyboards_editor.hold');
	assert.deepEqual(page.options('chosen'), [
		['', 'common.none'],
		['ctrl', MODIFIER.ctrl],
		['shift', MODIFIER.shift],
		['alt', 'key_name.alt'],
		['super', MODIFIER.super]
	]);
	assert.equal(page.el('chosen').value, 'shift');
	assert.equal(page.document.activeElement, page.el('chosen'));
	assert.deepEqual(page.key('KeyF').classes, ['hr-left', 'hr-chosen']);
	assert.deepEqual(page.key('KeyA').classes, ['hr-left']);
	assert.equal(page.board().focusKey, 'KeyF');
	page.open({ settings: { keys: { ...keysOf('gacs'), KeyF: '' } } });
	assert.equal(page.el('chosen').value, '');
});

test('another key chosen offers the two hands', () => {
	const page = opened();
	page.board().onKey({ key: { id: 'KeyY' } });
	assert.equal(page.el('chosen-label').textContent, 'KeyY = ui_typing.sfb_table_hand');
	assert.deepEqual(page.options('chosen'), [
		['left', HAND.left],
		['right', HAND.right]
	]);
	assert.equal(page.el('chosen').value, 'right');
});

test('a key under no hand cannot be chosen', () => {
	const page = opened();
	const drawings = page.drawings.length;
	page.board().onKey({ key: { id: 'Space' } });
	assert.equal(page.drawings.length, drawings);
	assert.equal(page.el('chosen-field').hidden, true);
});

test('the three times are made once, with their bounds, words and values', () => {
	const page = opened();
	const fields = page.el('times').children;
	assert.equal(fields.length, 3);
	for (const [index, name] of ['hold_ms', 'prior_idle_ms', 'quick_tap_ms'].entries()) {
		const [label, input, note] = fields[index].children;
		assert.equal(fields[index].tagName, 'P');
		assert.equal(fields[index].className, 'field');
		assert.equal(label.tagName, 'LABEL');
		assert.equal(label.htmlFor, name);
		assert.equal(label.textContent, `home_row.${name}`);
		assert.equal(input.id, name);
		assert.equal(input.type, 'number');
		assert.equal(input.step, 10);
		assert.deepEqual([input.min, input.max], BOARD.bounds[name]);
		assert.equal(input.getAttribute('aria-describedby'), `${name}-note`);
		assert.equal(note.tagName, 'SMALL');
		assert.equal(note.id, `${name}-note`);
		assert.equal(note.className, 'note');
		assert.equal(note.textContent, `home_row.${name}_note`);
		assert.equal(input.value, String(BOARD.defaults[name]));
	}
	page.open({ settings: { hold_ms: 400 } });
	assert.equal(page.el('times').children.length, 3);
	assert.equal(page.el('hold_ms').value, '400');
});

test('a redraw gives the focus back to the control that had it', () => {
	const page = opened();
	const steal = () => (page.document.activeElement = page.document.body);
	page.context.LAYOUT_KEYVIZ.draw = steal;
	page.el('enabled').focus();
	page.open();
	assert.equal(page.document.activeElement, page.el('enabled'));
	page.el('restart-section').focus();
	page.open();
	assert.equal(page.document.activeElement, page.document.body);
	page.document.activeElement = null;
	page.open();
	assert.equal(page.document.activeElement, page.document.body);
});

test('a new language redraws the state, and nothing before there is one', () => {
	const page = loadHomeRow();
	page.document.dispatch('i18n:applied');
	assert.equal(page.drawings.length, 0);
	page.open();
	page.document.dispatch('i18n:applied');
	assert.equal(page.drawings.length, 2);
});

test('a letter of the field says what it became and why, the latest first', () => {
	const page = opened();
	const heard = () =>
		page.el('heard').children.map((line) => {
			const [result, reason] = line.children;
			return [line.tagName, result.tagName, result.textContent, reason.tagName, reason.textContent];
		});
	const decide = (decision) => page.receive({ session: 'home-row-1', decision });
	decide({ code: 'KeyA', became: 'letter', why: 'released_first', waited: 40 });
	decide({ code: 'KeyF', became: 'modifier', modifier: 'shift', why: 'delay', waited: 251 });
	assert.deepEqual(heard(), [
		['LI', 'STRONG', `F = ${MODIFIER.shift}`, 'SMALL', 'held 251 ms'],
		['LI', 'STRONG', 'A = home_row.letter', 'SMALL', 'home_row.why.released_first']
	]);
	for (let waited = 1; waited <= 5; waited++)
		decide({ code: 'KeyS', became: 'letter', why: 'delay', waited });
	assert.deepEqual(
		heard().map((line) => line[4]),
		['held 5 ms', 'held 4 ms', 'held 3 ms', 'held 2 ms', 'held 1 ms', 'held 251 ms']
	);
});

test('a decision before the state, or of another session, is not shown', () => {
	const early = loadHomeRow();
	const decision = { code: 'KeyA', became: 'letter', why: 'typing', waited: 0 };
	early.receive({ session: 'home-row-1', decision });
	assert.equal(early.el('heard').children.length, 0);
	const page = opened();
	page.receive({ session: 'other', decision });
	assert.equal(page.el('heard').children.length, 0);
});

test('the field says when it is used, so the driver can tell its decisions', () => {
	const page = opened();
	page.press('focus');
	page.press('blur');
	assert.deepEqual(page.posted(), [
		{ session: 'home-row-1', action: 'test', on: true },
		{ session: 'home-row-1', action: 'test', on: false }
	]);
});

test('each key of the field is sent once with its time, repeats and unknown keys left out', () => {
	const page = opened();
	page.tick(1234.4);
	page.press('keydown', { code: 'KeyA' });
	page.tick(1300.6);
	page.press('keyup', { code: 'KeyA' });
	page.press('keydown', { code: 'KeyA', repeat: true });
	page.press('keydown', { code: '' });
	assert.deepEqual(page.posted(), [
		{ session: 'home-row-1', action: 'key', code: 'KeyA', value: 1, at: 1234 },
		{ session: 'home-row-1', action: 'key', code: 'KeyA', value: 0, at: 1301 }
	]);
});

test('a shortcut tried in the field does not act on the page', () => {
	const page = opened();
	const kept = (fields) => page.press('keydown', { code: 'KeyW', ...fields });
	assert.equal(kept({}), false);
	assert.equal(kept({ shiftKey: true }), false);
	assert.equal(kept({ ctrlKey: true }), true);
	assert.equal(kept({ metaKey: true }), true);
	assert.equal(kept({ altKey: true }), true);
});

test('the driver’s next deadline is answered by one tick, at its time', () => {
	const page = opened();
	const deadline = (at) => page.receive({ session: 'home-row-1', deadline: at });
	page.tick(1000);
	deadline(1250);
	deadline(1400);
	const pending = [...page.timers.values()];
	assert.deepEqual(
		pending.map((timer) => timer.delay),
		[401]
	);
	page.tick(1400.7);
	pending[0].run();
	assert.deepEqual(page.posted(), [{ session: 'home-row-1', action: 'tick', at: 1401 }]);
	page.timers.clear();
	page.tick(2000);
	deadline(1500);
	assert.deepEqual(
		[...page.timers.values()].map((timer) => timer.delay),
		[1]
	);
	deadline(false);
	assert.equal(page.timers.size, 0);
	// Neither a deadline nor a decision redraws the window.
	assert.equal(page.drawings.length, 1);
});

test('a state that arrives keeps its session for every later message', () => {
	const page = loadHomeRow();
	page.posted();
	page.receive(hostState({ session: 'home-row-7' }));
	page.press('focus');
	assert.deepEqual(page.posted(), [{ session: 'home-row-7', action: 'test', on: true }]);
});
