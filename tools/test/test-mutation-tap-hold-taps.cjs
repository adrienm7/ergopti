// tools/test/test-mutation-tap-hold-taps.cjs

/**
 * ==============================================================================
 * MODULE: Browser Taps
 * DESCRIPTION:
 * What a tap types on the site: the thumb Backspace and Tab under the keys
 * held, catalogue actions, and the keystrokes an application reads from it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { test } = require('node:test');
const { shared } = require('../lib/paths.cjs');
const { load } = require('./lib/mutation-web-load.cjs');
const {
	engineOf,
	layout,
	play,
	spell,
	tapHoldData
} = require('./lib/mutation-tap-hold-engine.cjs');

const ERASE = { tap: 'backspace', hold_layer: 'nav' };

/** Presses `held`, taps LAlt and returns what the tap alone sent. */
async function erased(held, rightCtrlTap, id = 'left_alt', binding = ERASE) {
	const bindings = { [id]: binding };
	if (rightCtrlTap) bindings.right_ctrl = { tap: rightCtrlTap, hold: 'ctrl' };
	const engine = await engineOf(bindings, await layout());
	held.forEach((key, index) => play(engine, `+${key}@${index}`));
	play(engine, `+${id}@10`);
	return play(engine, `-${id}@100`).replace(/^(mask )?(-\S+ )*?out:nav ?/, '');
}

test('the thumb Backspace deletes what the shared corpus says', async () => {
	const corpus = JSON.parse(
		fs.readFileSync(shared('tests', 'corpus', 'tap_hold', 'thumb_backspace_vectors.json'), 'utf8')
	);
	const { createStrokeReader, spellStroke } = await load('tap-hold', 'strokes.js');
	const names = {
		char_back: ['backspace'],
		char_forward: ['delete', 'ArrowRight backspace'],
		word_back: ['ctrl+backspace'],
		word_forward: ['ctrl+delete', 'ctrl+ArrowRight ctrl+backspace']
	};
	assert.ok(corpus.vectors.length > 0);
	for (const vector of corpus.vectors) {
		const engine = await engineOf(
			{
				left_alt: ERASE,
				...(vector.right_ctrl_tap === 'none'
					? {}
					: { right_ctrl: { tap: vector.right_ctrl_tap, hold: 'shift' } })
			},
			await layout()
		);
		const keys = vector.held.map((key) => (key === 'shift' ? 'left_shift' : key));
		const reader = createStrokeReader(await tapHoldData());
		const events = [];
		for (const [index, key] of [...keys, 'left_alt'].entries())
			events.push(...engine.process({ type: 'down', key, at: index }));
		reader.read(events);
		const strokes = reader.read(engine.process({ type: 'up', key: 'left_alt', at: 100 }));
		const typed = strokes.map(spellStroke).join(' ').replaceAll('shift+', '');
		assert.ok(names[vector.expected].includes(typed), `${vector.id}: ${typed}`);
	}
});

test('held keys are lifted around the chords and pressed back', async () => {
	assert.equal(await erased([]), '+backspace -backspace');
	assert.equal(await erased(['left_shift']), '-left_shift( +delete -delete +left_shift)');
	assert.equal(await erased(['right_shift']), '-right_shift( +delete -delete +right_shift)');
	assert.equal(await erased(['left_ctrl']), '+backspace -backspace');
	assert.equal(await erased(['right_ctrl']), '+backspace -backspace');
	assert.equal(
		await erased(['left_ctrl', 'right_shift']),
		'-right_shift( +delete -delete +right_shift)'
	);
});

test('the one-shot RCtrl under the thumb deletes forward by Right then Backspace', async () => {
	const engine = await engineOf(
		{ left_alt: ERASE, right_ctrl: { tap: 'one_shot_shift', hold: 'shift' } },
		await layout()
	);
	assert.equal(play(engine, '+right_ctrl@0'), '+left_shift');
	play(engine, '+left_alt@10');
	assert.equal(
		play(engine, '-left_alt@100'),
		'out:nav -left_shift( +ArrowRight -ArrowRight +backspace -backspace +left_shift)'
	);
});

test('a Ctrl already held is kept when every chord wants it', async () => {
	const engine = await engineOf(
		{ left_alt: ERASE, right_ctrl: { tap: 'one_shot_shift' } },
		await layout()
	);
	play(engine, '+left_ctrl@0 +right_ctrl@1 +left_alt@10');
	assert.equal(
		play(engine, '-left_alt@100'),
		'out:nav +ArrowRight -ArrowRight +backspace -backspace'
	);
});

test('modifiers that the chord does not want are lifted', async () => {
	for (const key of ['left_alt', 'win', 'MetaRight']) {
		const engine = await engineOf({ caps_lock: { tap: 'backspace' } });
		play(engine, `+${key}@0`);
		assert.equal(play(engine, '+caps_lock@10'), '+backspace -backspace', 'only the thumb keys');
		const thumb = await engineOf({ right_ctrl: { tap: 'backspace' } });
		play(thumb, `+left_shift@0 +${key}@1`);
		assert.equal(
			play(thumb, '+right_ctrl@10'),
			`-left_shift( -${key}( +delete -delete +${key}) +left_shift)`,
			key
		);
	}
});

test('RCtrl Backspace deletes forward under LShift or the one-shot LAlt', async () => {
	const erase = { tap: 'backspace' };
	const oneShotAlt = { right_ctrl: erase, left_alt: { tap: 'one_shot_shift' } };
	const cases = [
		[{ right_ctrl: erase }, '+left_shift@0', '-left_shift( +delete -delete +left_shift)'],
		[{ right_ctrl: erase }, '+left_shift@0 -left_shift@0', '+backspace -backspace'],
		[
			{ right_ctrl: erase },
			'+left_shift@0 ~left_shift@1',
			'-left_shift( +delete -delete +left_shift)'
		],
		[{ right_ctrl: erase }, '+KeyA@0', '+backspace -backspace'],
		[{ right_ctrl: erase }, '+right_shift@0', '+backspace -backspace'],
		[{ right_ctrl: erase }, '+left_alt@0', '+backspace -backspace'],
		[oneShotAlt, '+KeyA@0', '+backspace -backspace']
	];
	for (const [bindings, before, out] of cases) {
		const engine = await engineOf(bindings, await layout());
		play(engine, before);
		assert.equal(play(engine, '+right_ctrl@2'), out, before);
	}
	const engine = await engineOf(oneShotAlt, await layout());
	play(engine, '+left_alt@0');
	assert.match(play(engine, '+right_ctrl@2'), /\+ArrowRight -ArrowRight \+backspace -backspace/);
});

test('a Ctrl held by a key that sends another modifier is pressed for the chord', async () => {
	const engine = await engineOf({ left_alt: ERASE, left_ctrl: { hold: 'win', tap: 'none' } });
	play(engine, '+left_ctrl@0 +left_alt@10');
	assert.equal(
		play(engine, '-left_alt@100'),
		'out:nav -win( +left_ctrl +backspace -backspace -left_ctrl +win)'
	);
});

test('LAlt Tab under the one-shot RCtrl is Shift+Tab', async () => {
	const bindings = { left_alt: { tap: 'tab' }, right_ctrl: { tap: 'one_shot_shift' } };
	const shiftTab = '+left_shift +tab -tab -left_shift';
	const engine = await engineOf(bindings, await layout());
	assert.equal(play(engine, '+right_ctrl@0 +left_alt@10 -left_alt@20'), shiftTab);
	const alone = await engineOf(bindings, await layout());
	assert.equal(play(alone, '+left_alt@0 -left_alt@20'), '+tab -tab');
	const under = await engineOf(bindings, await layout());
	play(under, '+right_ctrl@0 ?@300');
	assert.equal(
		play(under, '+left_alt@310'),
		'-left_shift( +left_shift +tab -tab -left_shift +left_shift)'
	);
	const held = await engineOf(
		{ ...bindings, left_alt: { tap: 'tab', hold: 'alt' } },
		await layout()
	);
	play(held, '+right_ctrl@0 +left_alt@10');
	assert.equal(play(held, '-left_alt@100'), `mask -left_alt ${shiftTab}`);
	const other = await engineOf({ ...bindings, left_alt: { tap: 'enter' } }, await layout());
	assert.equal(play(other, '+right_ctrl@0 +left_alt@10'), '+enter -enter');
});

test('Shift+Tab keeps a letter the one-shot Shift still wraps', async () => {
	const rctrl = { tap: 'one_shot_shift' };
	const arm = { context_menu: { tap: 'one_shot_shift' }, right_ctrl: rctrl };
	const script = '+context_menu@0 -context_menu@1 +right_ctrl@2 +KeyA@3';
	const alt = await engineOf({ ...arm, left_alt: { tap: 'tab' } }, await layout());
	play(alt, script);
	assert.equal(
		play(alt, '+left_alt@10'),
		'-left_shift( +left_shift +tab -tab -left_shift +left_shift)'
	);
	const caps = await engineOf({ ...arm, caps_lock: { tap: 'tab' } }, await layout());
	play(caps, script);
	assert.equal(play(caps, '+caps_lock@10'), '-left_shift +tab -tab');
});

test('RCtrl with another tap changes nothing to the thumb keys', async () => {
	const bindings = { left_alt: { tap: 'tab' }, right_ctrl: { tap: 'enter' } };
	const engine = await engineOf(bindings);
	play(engine, '+right_ctrl@0');
	assert.equal(play(engine, '+left_alt@10'), '+tab -tab');
});

test('a thumb chord drops an armed one-shot Shift', async () => {
	const engine = await engineOf(
		{ caps_lock: { tap: 'one_shot_shift' }, right_ctrl: { tap: 'backspace' } },
		await layout()
	);
	play(engine, '+caps_lock@0 -caps_lock@5 +left_shift@10 +right_ctrl@11 -right_ctrl@90');
	assert.equal(engine.snapshot(100).oneShotArmed, false);
});

test('a catalogue action names its key, unless it is not armed now', async () => {
	const bindings = { caps_lock: { tap: 'copy' } };
	const engine = await engineOf(bindings, { tapBlocked: () => false });
	assert.deepEqual(engine.process({ type: 'down', key: 'caps_lock', at: 0 }), [
		{ type: 'action', action: 'copy', binding: 'tap_hold__caps_lock' }
	]);
	const blocked = await engineOf(bindings, { tapBlocked: (action) => action === 'copy' });
	assert.equal(play(blocked, '+caps_lock@0'), '+caps_lock -caps_lock');
	const truthy = await engineOf(bindings, { tapBlocked: () => 'yes' });
	assert.equal(play(truthy, '+caps_lock@0'), '!copy');
	const none = await engineOf(
		{ caps_lock: { hold: 'ctrl', tap: 'none' } },
		{ tapBlocked: () => true }
	);
	assert.equal(play(none, '+caps_lock@0 -caps_lock@100'), '+left_ctrl -left_ctrl');
	const shift = await engineOf(
		{ caps_lock: { tap: 'one_shot_shift' } },
		{ ...(await layout()), tapBlocked: () => true }
	);
	assert.equal(play(shift, '+caps_lock@0'), 'arm', 'the one-shot Shift is no catalogue action');
	const key = await engineOf({ caps_lock: { tap: 'enter' } }, { tapBlocked: () => true });
	assert.equal(play(key, '+caps_lock@0'), '+enter -enter');
});

test('none taps nothing', async () => {
	const engine = await engineOf({ caps_lock: { hold: 'ctrl', tap: 'none' } });
	assert.equal(spell(engine.process({ type: 'down', key: 'caps_lock', at: 0 })), '+left_ctrl');
	assert.equal(play(engine, '-caps_lock@100'), '-left_ctrl');
});

test('the reader spells the keystrokes an application receives', async () => {
	const { createStrokeReader, spellStroke } = await load('tap-hold', 'strokes.js');
	const reader = createStrokeReader(await tapHoldData());
	const event = (type, key) => ({ type, key });
	const first = reader.read([
		event('down', 'left_shift'),
		event('down', 'right_ctrl'),
		event('up', 'KeyZ'),
		{ type: 'layer', layer: 'nav', active: true },
		event('repeat', 'KeyZ'),
		event('down', 'KeyA')
	]);
	assert.deepEqual(first.map(spellStroke), ['ctrl+shift+KeyA']);
	assert.deepEqual(reader.down(), ['left_shift', 'right_ctrl']);
	const next = reader.read([
		event('repeat', 'right_ctrl'),
		event('up', 'left_shift'),
		event('down', 'KeyB')
	]);
	assert.deepEqual(next, [{ key: 'KeyB', mods: ['ctrl'] }]);
	assert.throws(() => reader.read(event('down', 'KeyA')), /takes the events/);
});
