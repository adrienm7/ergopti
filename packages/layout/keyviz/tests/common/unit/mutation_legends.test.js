// packages/layout/keyviz/tests/common/unit/mutation_legends.test.js

/**
 * The functional legends as a reader meets them: what each key prints, the word
 * assistive technology says for it, the classic spellings, chords, and the
 * refusal of an unknown id or look.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	LEGENDS,
	LEGEND_IDS,
	LOOKS,
	checkLook,
	legend,
	mergeLabels
} from '../../../src/common/index.js';
import { legendEntry } from '../../../src/common/legends.js';

// What each key prints and says, on a board in English.
const PRINTED = [
	['escape', 'Esc', 'Escape'],
	['tab', '↹', 'Tab'],
	['caps_lock', '⇪', 'Caps Lock'],
	['shift', '⇧', 'Shift'],
	['control', 'Ctrl', 'Control'],
	['alt', 'Alt', 'Alt'],
	['alt_graph', 'AltGr', 'AltGr'],
	['meta', '⊞', 'Windows'],
	['command', '⌘', 'Command'],
	['option', '⌥', 'Option'],
	['fn', 'Fn', 'Function'],
	['menu', '☰', 'Menu'],
	['space', '␣', 'Space'],
	['enter', '\u21A9\uFE0E', 'Enter'],
	['backspace', '⌫', 'Backspace'],
	['delete', '⌦', 'Delete'],
	['print_screen', 'PrtSc', 'Print Screen'],
	['insert', 'Ins', 'Insert'],
	['home', '⇱', 'Home'],
	['end', '⇲', 'End'],
	['page_up', '⇞', 'Page Up'],
	['page_down', '⇟', 'Page Down'],
	['arrow_left', '←', 'Left'],
	['arrow_right', '→', 'Right'],
	['arrow_up', '↑', 'Up'],
	['arrow_down', '↓', 'Down'],
	['layer', 'Layer', 'Layer'],
	['layer_lower', '▽', 'Lower layer'],
	['layer_raise', '△', 'Raise layer'],
	['one_shot', 'OneShot', 'One-shot Shift'],
	['caps_word', 'CapsWord', 'Caps Word'],
	['copy', 'Ⓒ', 'Copy'],
	['paste', 'Ⓥ', 'Paste'],
	['cut', 'Ⓧ', 'Cut'],
	['alt_tab', 'Alt ↹', 'Alt+Tab'],
	['magic', '★', 'Magic key'],
	['convert', '変換', 'Convert'],
	['non_convert', '無変換', 'Non-convert'],
	['kana', 'かな', 'Kana'],
	['hankaku', '半/全', 'Hankaku/Zenkaku'],
	['eisu', '英数', 'Eisu'],
	['touch_id', '◎', 'Touch ID'],
	...[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12].map((n) => [`f${n}`, `F${n}`, `F${n}`])
];

test('every functional key prints its sign and says its name', () => {
	for (const [id, symbol, name] of PRINTED) assert.deepEqual(legend(id), { symbol, name }, id);
	assert.deepEqual(
		[...LEGEND_IDS].sort(),
		PRINTED.map(([id]) => id).sort(),
		'and no legend goes unnamed'
	);
});

test('only Win, Option and the padlock are spelled out by the classic look', () => {
	const classic = { meta: 'Win', option: 'Option', caps_lock: '🔒' };
	for (const [id, symbol, name] of PRINTED)
		assert.deepEqual(legend(id, {}, 'classic'), { symbol: classic[id] ?? symbol, name }, id);
});

test('the tables a caller reads cannot be rewritten', () => {
	assert.ok(Object.isFrozen(LEGENDS));
	assert.ok(Object.isFrozen(LOOKS));
	assert.ok(Object.isFrozen(LEGEND_IDS));
	for (const id of LEGEND_IDS) assert.ok(Object.isFrozen(LEGENDS[id]), id);
});

test('an unknown legend or look is refused by its name', () => {
	assert.throws(() => legend('toString'), /keyviz: unknown legend « toString »/);
	assert.throws(() => legend('nope'), /unknown legend « nope »/);
	assert.throws(() => checkLook('retro'), /keyviz: unknown look « retro »/);
	assert.throws(() => legend('meta', {}, 'retro'), /unknown look/);
	assert.equal(checkLook('classic'), 'classic');
});

test('a caller’s word replaces the English name, id by id', () => {
	assert.deepEqual(legend('shift', { shift: 'Majuscule' }), { symbol: '⇧', name: 'Majuscule' });
	assert.equal(legend('tab', { shift: 'Majuscule' }).name, 'Tab');
});

test('a key entry prints one legend, or a chord one after the other', () => {
	const labels = mergeLabels({ legends: { command: 'Commande' } });
	assert.deepEqual(legendEntry('command', labels, 'contrast'), {
		text: '⌘',
		name: 'Commande',
		legend: 'command'
	});
	assert.deepEqual(legendEntry(['command', 'shift'], labels, 'contrast'), {
		text: '⌘ ⇧',
		name: 'Commande + Shift',
		legend: null
	});
	assert.equal(legendEntry(['meta', 'option'], labels, 'classic').text, 'Win Option');
	assert.throws(() => legendEntry([], labels, 'contrast'), /a chord names at least one legend/);
});
