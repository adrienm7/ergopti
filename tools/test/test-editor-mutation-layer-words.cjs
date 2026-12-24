// tools/test/test-editor-mutation-layer-words.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Wording Tests
 * DESCRIPTION:
 * Runs the package's layer_model.js in this realm on chosen inputs and checks
 * the words a key and a binding show, and what a host sends.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Model, DATA, OSES, t, view } = require('./lib/editor-mutation-layer.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layer editor wording tests');

// ========================
// ========================
// ======= 1/ Words =======
// ========================
// ========================

// The locale key of a named key (layer_editor.key.<name>) is its code in snake
// case, except where one word serves several codes or the keycap says another.
const SHARED_NAMES = {
	shift: ['ShiftLeft', 'ShiftRight'],
	ctrl: ['ControlLeft', 'ControlRight'],
	alt: ['AltLeft'],
	alt_gr: ['AltRight'],
	menu: ['ContextMenu'],
	enter: ['Enter', 'NumpadEnter']
};

const SNAKE_CASED = `Escape Backspace Tab CapsLock Space Insert Delete Home End PageUp PageDown
NumLock NonConvert Convert KanaMode`.split(/\s+/);

const snake = (code) => code.replace(/(?<=[a-z])[A-Z]/g, '_$&').toLowerCase();

const NAMED = Object.fromEntries([
	...SNAKE_CASED.map((code) => [code, snake(code)]),
	...Object.entries(SHARED_NAMES).flatMap(([name, codes]) => codes.map((code) => [code, name]))
]);

const SYMBOLS = {
	ArrowUp: '↑',
	ArrowDown: '↓',
	ArrowLeft: '←',
	ArrowRight: '→',
	NumpadDivide: '/',
	NumpadMultiply: '*',
	NumpadSubtract: '-',
	NumpadAdd: '+',
	NumpadDecimal: '.'
};

const MARKS = {
	windows: { MetaLeft: 'Win', MetaRight: 'Win' },
	macos: {
		ControlLeft: '⌃',
		ControlRight: '⌃',
		AltLeft: '⌥',
		AltRight: '⌥',
		MetaLeft: '⌘',
		MetaRight: '⌘'
	},
	linux: { MetaLeft: 'Super', MetaRight: 'Super' }
};

test('a named key reads as its OS mark, else its translated name or symbol', () => {
	for (const os of [...OSES, 'other']) {
		const marks = MARKS[os] || {};
		for (const [code, name] of Object.entries(NAMED))
			assert.equal(
				Model.keyLegend(code, view(os, {})),
				marks[code] || `layer_editor.key.${name}`,
				`${code} on ${os}`
			);
		for (const [code, mark] of Object.entries(marks))
			assert.equal(Model.keyLegend(code, view(os, {})), mark, `${code} on ${os}`);
		for (const [code, symbol] of Object.entries(SYMBOLS))
			assert.equal(Model.keyLegend(code, view(os, {})), symbol, `${code} on ${os}`);
	}
});

test('a character key reads as the host says, else its name or its code', () => {
	const legends = { KeyA: 'q', KeyB: '', KeyC: 7, Convert: '変', ArrowUp: 'nope' };
	const legend = (code, given = legends) => Model.keyLegend(code, view('linux', given));
	assert.equal(legend('KeyA'), 'q');
	assert.equal(legend('KeyB'), 'KeyB');
	assert.equal(legend('KeyC'), 'KeyC');
	assert.equal(legend('KeyD'), 'KeyD');
	assert.equal(legend('KeyA', null), 'KeyA');
	assert.equal(legend('Convert'), '変');
	assert.equal(legend('Convert', {}), 'layer_editor.key.convert');
	// A host legend is only for the keys that type a character.
	assert.equal(legend('ArrowUp'), '↑');
});

test('a key the data marks as typing a character never reads as a fixed symbol', () => {
	// A numpad's decimal key types a comma or a point by layout.
	const data = { keys: [{ code: 'NumpadDecimal', character: true }] };
	assert.equal(Model.keyLegend('NumpadDecimal', view('linux', {}, t, data)), 'NumpadDecimal');
});

test('numpad digits, function keys and unknown codes', () => {
	const legend = (code) => Model.keyLegend(code, view('linux', {}));
	assert.equal(legend('Numpad0'), '0');
	assert.equal(legend('Numpad7'), '7');
	assert.equal(legend('F5'), 'F5');
	for (const code of ['Numpad12', 'xNumpad7', 'Numpad7x', 'Mystery'])
		assert.equal(legend(code), code);
});

test('the volume keys read by the sign and words of their action', () => {
	const soft = (key) => (key.startsWith('layer_short.') ? `vo\u00adlu\u00ad${key}` : `x ${key}`);
	for (const [code, action] of [
		['AudioVolumeMute', 'mute'],
		['AudioVolumeDown', 'vol_down'],
		['AudioVolumeUp', 'vol_up']
	]) {
		assert.equal(Model.keyLegend(code, view('linux', {}, soft)), `volulayer_short.${action}`);
		assert.equal(Model.keySign(code, view('linux', {}, soft)), DATA.actions[action].sign);
	}
	assert.equal(Model.keySign('KeyA', view('linux', {})), '');
});

test('a modifier is written as the OS writes it', () => {
	const name = (mod, os) => Model.modifierName(mod, view(os, {}));
	const names = (os) => ['ctrl', 'alt', 'shift', 'meta', 'fn'].map((mod) => name(mod, os));
	assert.deepEqual(names('macos'), ['⌃', '⌥', '⇧', '⌘', 'fn']);
	assert.deepEqual(names('windows'), [
		'layer_editor.key.ctrl',
		'layer_editor.key.alt',
		'layer_editor.key.shift',
		'Win',
		'Fn'
	]);
	assert.deepEqual(names('linux'), [
		'layer_editor.key.ctrl',
		'layer_editor.key.alt',
		'layer_editor.key.shift',
		'Super',
		'Fn'
	]);
});

test('shortcuts in the order and joint of the OS', () => {
	const chords = Model.parseBinding('keystroke:shift+primary+ctrl+KeyZ,meta+alt+Home', DATA).chords;
	const legends = { KeyZ: 'W' };
	assert.equal(
		Model.chordText(chords, view('windows', legends)),
		'layer_editor.key.ctrl+layer_editor.key.shift+W, layer_editor.key.alt+Win+layer_editor.key.home'
	);
	assert.equal(
		Model.chordText(chords, view('linux', legends)),
		'layer_editor.key.ctrl+layer_editor.key.shift+W, layer_editor.key.alt+Super+layer_editor.key.home'
	);
	assert.equal(Model.chordText(chords, view('macos', legends)), '⌃⇧⌘W, ⌥⌘layer_editor.key.home');
});

test('a binding in words', () => {
	const describe = (value) => Model.describeBinding(value, view('macos', { KeyZ: 'w' }));
	assert.equal(describe(undefined), 'layer_editor.value.native');
	assert.equal(describe(3), 'layer_editor.value.invalid(["3"])');
	assert.equal(describe('gone'), 'layer_editor.value.invalid(["gone"])');
	assert.equal(describe('mute'), DATA.actions.mute.label_key);
	assert.equal(describe('repeat_count:4'), 'layer_editor.value.repeat_count([4])');
	assert.equal(describe('keystroke:meta+KeyZ'), 'layer_editor.value.keystroke(["⌘w"])');
});

test('a label splits into its leading icon and its words', () => {
	const split = (label, icon, text) =>
		assert.deepEqual(Model.splitCaption(label), { icon, text }, JSON.stringify(label));
	split('', '', '');
	split('   ', '', '');
	split('  ⬚  ⤒  Select to start  ', '⬚ ⤒', 'Select to start');
	split('↞ Previous word', '↞', 'Previous word');
	split('⬚ ⤒', '⬚ ⤒', '');
	split('W ← Close', 'W ←', 'Close');
	split('a word', '', 'a word');
	split('A', '', 'A');
	split('Go → there', '', 'Go → there');
	split('é → x', 'é →', 'x');
	split(12, '12', '');
});

/** A translator over a small catalogue: captions start with an icon. */
const catalogue = (key, ...args) => {
	const texts = {
		'layer_editor.caption.repeat_count': () => `⟳ ×${JSON.stringify(args[0])}`,
		'layer_editor.caption.keystroke': () => `⌨ Send ${args[0]}`
	};
	return texts[key] ? texts[key]() : `◆ words of ${key}`;
};

test('what a drawn key shows of its binding', () => {
	const caption = (value) => Model.bindingCaption(value, view('macos', { KeyZ: 'w' }, catalogue));
	assert.equal(caption(undefined), null);
	assert.deepEqual(caption('repeat_count:4'), { icon: '⟳ ×4', text: '' });
	assert.deepEqual(caption('keystroke:meta+KeyZ'), { icon: '⌨', text: 'Send ⌘w' });
	assert.deepEqual(caption('mute'), { icon: '◆', text: `words of ${DATA.actions.mute.label_key}` });
	assert.deepEqual(caption('gone'), { icon: '◆', text: 'words of layer_editor.value.invalid' });
});

test('the sign, short words and name of an action id', () => {
	const data = {
		actions: {
			signed: { label_key: 'l.signed', short_key: 's.signed', sign: '♪' },
			plain: { label_key: 'l.plain', short_key: 's.plain' }
		}
	};
	const words = (key, args) => {
		if (key === 'l.signed') return '🔇 Mute';
		if (key === 'l.plain') return '⬚ ⤒ ↑ Select all';
		if (key === 'layer_editor.caption.repeat_count') return `⟳ × ${args[1]} times`;
		if (key === 'layer_editor.value.repeat_count') return `Repeat ${args[1]}`;
		return `short ${key}`;
	};
	const caption = (id) => Model.actionCaption(id, data, words);
	assert.deepEqual(caption('signed'), { sign: '♪', words: 'short s.signed', name: '🔇 Mute' });
	assert.deepEqual(caption('plain'), {
		sign: '⬚⤒↑',
		words: 'short s.plain',
		name: '⬚ ⤒ ↑ Select all'
	});
	assert.deepEqual(caption('repeat_count_12'), { sign: '⟳×12', words: 'times', name: 'Repeat 12' });
	for (const id of ['gone', 'xrepeat_count_2', 'repeat_count_2x'])
		assert.deepEqual(caption(id), { sign: '', words: id, name: id });
});

test('the picker lists each group, then its actions and why one is missing', () => {
	const data = {
		groups: [
			{ id: 'g1', label_key: 'g.one', actions: ['a', 'b'] },
			{ id: 'g2', label_key: 'g.two', actions: [] }
		],
		actions: {
			a: { label_key: 'l.a', platforms: ['linux'], reason_key: 'r.a' },
			b: { label_key: 'l.b', platforms: ['macos'], reason_key: 'r.b' }
		}
	};
	const tr = (key) => `[${key}]`;
	assert.deepEqual(Model.pickerItems(data, 'linux', tr), [
		{ type: 'heading', level: 1, id: 'g1', text: '[g.one]' },
		{ type: 'action', id: 'a', label: '[l.a]', available: true, reason: null },
		{ type: 'action', id: 'b', label: '[l.b]', available: false, reason: '[r.b]' },
		{ type: 'heading', level: 1, id: 'g2', text: '[g.two]' }
	]);
});

// =====================================
// =====================================
// ======= 2/ What the host sent =======
// =====================================
// =====================================

test('the legends a host sends', () => {
	const data = {
		keys: [
			{ code: 'KeyA', character: true },
			{ code: 'Enter' },
			{ code: 'KeyB', character: true },
			{ code: 'KeyC', character: true },
			{ code: 'KeyD', character: true }
		]
	};
	const host = (legends) => Model.readLegends(legends, data);
	const nothing = { source: null, keys: {}, missing: ['KeyA', 'KeyB', 'KeyC', 'KeyD'] };
	for (const legends of [undefined, null, 'text', [], {}, { keys: [] }, { keys: null }])
		assert.deepEqual(host(legends), nothing, JSON.stringify(legends));
	assert.deepEqual(
		host({ source: 'os', keys: { KeyA: 'q', Enter: 'x', KeyB: '', KeyC: 3, KeyZ: 'z' } }),
		{ source: 'os', keys: { KeyA: 'q' }, missing: ['KeyB', 'KeyC', 'KeyD'] }
	);
	assert.equal(host({ source: 'emulation' }).source, 'emulation');
	assert.equal(host({ source: 'guess' }).source, null);
	// A list is no legend map, whatever it carries.
	const list = Object.assign([], { source: 'os', keys: { KeyA: 'q' } });
	assert.deepEqual(host(list), nothing);
	assert.deepEqual(host({ keys: Object.assign([], { KeyA: 'q' }) }), nothing);
});

test('the layer keys a host sends are registry codes only', () => {
	assert.deepEqual(Model.readLayerKeys(['CapsLock', 'Nope', 4, null, 'AltRight'], DATA), [
		'CapsLock',
		'AltRight'
	]);
	assert.deepEqual(Model.readLayerKeys('CapsLock', DATA), []);
	assert.deepEqual(Model.readLayerKeys(undefined, DATA), []);
});

// =========================
// =========================

run();
