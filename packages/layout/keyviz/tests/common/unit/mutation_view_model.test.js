// packages/layout/keyviz/tests/common/unit/mutation_view_model.test.js

/**
 * The view model on hand-built layouts and boards, so that each rule shows on
 * its own: labels, which layer feeds a slot, remapped, hidden and filtered
 * keys, keycaps and merged legends, tap-hold pairs, latched modifiers, what a
 * key is called, and the refusal of a customization that would draw wrong.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	DEFAULT_LABELS,
	SLOTS,
	buildViewModel,
	format,
	mergeLabels
} from '../../../src/common/index.js';
import {
	text,
	dead,
	control,
	layout,
	board,
	A,
	B,
	PLAIN,
	AB,
	shown,
	one,
	legends,
	build
} from './mutation_view_model_helpers.js';

// =================================
// ===== 1) Labels and wording =====
// =================================

// The English words as one sheet, « group.name: words », the way a translator reads them.
const ENGLISH_WORDS = `
layers.base: Base
layers.shift: Shift
layers.option: AltGr
layers.shift_option: Shift AltGr
layers.caps: Caps Lock
layers.caps_shift: Caps Lock Shift
layers.caps_option: Caps Lock AltGr
layers.caps_shift_option: Caps Lock Shift AltGr
layers.command: Command
layers.control: Control
layers.layer: Layer
legends: (none)
hands.left: left
hands.right: right
fingers.pinky: pinky
fingers.ring: ring
fingers.middle: middle
fingers.index: index
fingers.thumb: thumb
finger: Finger
deadKey: dead key
deadKeyOpen: Showing what follows the dead key {key}. Press Escape to go back.
deadKeyClosed: Back to the layout.
empty: nothing
key: Key
tap: tap
hold: hold
keyboard: Keyboard {name}
instructions: Arrow keys move between keys. Enter on a dead key shows what it gives, on a modifier latches it; Escape goes back.
allLayers: All layers
deadKeyChoice: Dead key
layerSelector: Layer shown
geometrySelector: Keyboard
exportSvg: Download as SVG
exportPng: Download as PNG
legendTitle: How to read a key
legendToggle: How to read this keyboard
legendSlots: Each character sits where its layer prints it.
legendDead: Dead key: click it to see what it gives
legendEmpty: Key that types nothing
legendSpace: a no-break space before or after the character
fingersTitle: The finger that types the key
deadPanel: Dead key {key}: what each key gives after it
deadPanelClose: Back to the layout
layerShown: Showing the layer {layer}.
tableView: Table view
tableCaption: {name}: what each key types
tableDeadCaption: {name}: what each key gives after the dead key {key}
terminator: alone
`;

const wordSheet = (labels, at = '') =>
	Object.entries(labels).flatMap(([name, value]) => {
		if (typeof value !== 'object') return [`${at}${name}: ${value}`];
		return Object.keys(value).length ? wordSheet(value, `${at}${name}.`) : [`${at}${name}: (none)`];
	});

test('a board that is given no words speaks English', () => {
	assert.deepEqual(SLOTS, ['base', 'shift', 'option', 'shift_option']);
	assert.ok(Object.isFrozen(SLOTS));
	assert.ok(Object.isFrozen(DEFAULT_LABELS));
	for (const group of ['layers', 'legends', 'hands', 'fingers'])
		assert.ok(Object.isFrozen(DEFAULT_LABELS[group]), group);
	assert.equal(`\n${wordSheet(mergeLabels()).join('\n')}\n`, ENGLISH_WORDS);
});

test('a caller’s words replace the English ones, one by one inside each group', () => {
	const labels = mergeLabels({
		key: 'Touche',
		layers: { shift: 'Maj' },
		hands: { left: 'gauche' },
		fingers: { thumb: 'pouce' },
		legends: { tab: 'Tabulation' }
	});
	assert.equal(labels.key, 'Touche');
	assert.equal(labels.empty, 'nothing');
	assert.equal(labels.layers.shift, 'Maj');
	assert.equal(labels.layers.base, 'Base');
	assert.equal(labels.hands.left, 'gauche');
	assert.equal(labels.hands.right, 'right');
	assert.equal(labels.fingers.thumb, 'pouce');
	assert.equal(labels.fingers.ring, 'ring');
	assert.deepEqual(labels.legends, { tab: 'Tabulation' });
});

test('placeholders are filled by name, and one with no value stays', () => {
	assert.equal(format('{a} and {b}, {a}', { a: '1', b: '2' }), '1 and 2, 1');
	assert.equal(format('{word} {other}', { word: 'x' }), 'x {other}');
	assert.equal(format('no placeholder', {}), 'no placeholder');
});

// =====================================
// ===== 2) Slots and their layers =====
// =====================================

test('each slot shows its layer, with what the key types as its value', () => {
	const key = one(
		{
			base: text(' '),
			shift: text('b'),
			option: dead('grave', '`'),
			shift_option: control('\r')
		},
		{}
	);
	assert.deepEqual(key.legends, [
		{ slot: 'base', layer: 'base', kind: 'text', text: '␣', value: ' ' },
		{ slot: 'shift', layer: 'shift', kind: 'text', text: 'b', value: 'b' },
		{ slot: 'option', layer: 'option', kind: 'dead', text: '`', state: 'grave', value: '`' }
	]);
});

test('a slot follows the layout’s own combination, and repeats no layer', () => {
	const model = layout(
		{ [A]: { m0: text('a'), m1: text('b'), option: text('c') } },
		{ combinations: { base: 'm0', shift: 'm1', shift_option: 'm1' } }
	);
	const view = buildViewModel(model, board({ id: A }));
	assert.deepEqual(view.slots, [
		{ slot: 'base', layer: 'm0' },
		{ slot: 'shift', layer: 'm1' },
		{ slot: 'option', layer: 'option' }
	]);
	assert.deepEqual(legends(view.keys[0]), [
		['base', 'a'],
		['shift', 'b'],
		['option', 'c']
	]);
	const alone = buildViewModel(model, board({ id: A }), { single: 'shift' });
	assert.deepEqual(alone.slots, [{ slot: 'single', layer: 'm1' }]);
	assert.deepEqual(legends(alone.keys[0]), [['single', 'b']]);
	const raw = buildViewModel(model, board({ id: A }), { single: 'option' });
	assert.deepEqual(raw.slots, [{ slot: 'single', layer: 'option' }]);
});

// ===================================
// ===== 3) Keys a board filters =====
// ===================================

test('a key keeps its place, size, shape and finger', () => {
	const geometry = {
		id: 'shaped',
		name: 'Shaped',
		family: 'row_staggered',
		keys: [
			{ id: 'Enter', x: 1, y: 0, w: 1.5, h: 2, bottom: { x: 1.25, w: 1.25 } },
			{ id: A, code: A, x: 4, y: 3, r: 10, rx: 4, ry: 3, hand: 'left', finger: 'ring' }
		]
	};
	const view = buildViewModel(PLAIN, geometry);
	const enter = shown(view, 'Enter');
	assert.deepEqual(
		[enter.x, enter.y, enter.w, enter.h, enter.bottom],
		[1, 0, 1.5, 2, { x: 1.25, w: 1.25 }]
	);
	assert.equal(enter.code, undefined);
	const a = shown(view, A);
	assert.deepEqual(
		[a.code, a.source, a.w, a.h, a.r, a.rx, a.ry, a.hand, a.finger],
		[A, A, 1, 1, 10, 4, 3, 'left', 'ring']
	);
	assert.deepEqual(view.geometry.id, 'shaped');
	assert.equal(view.geometry.name, 'Shaped');
	assert.equal(view.name, 'Mini');
	assert.equal(build({ name: 'Other' }).name, 'Other');
});

test('the finger that types a key is its description', () => {
	const key = one(
		{ base: text('a') },
		{ labels: { finger: 'Doigt', fingers: { ring: 'annulaire' }, hands: { left: 'gauche' } } },
		{ hand: 'left', finger: 'ring' }
	);
	assert.equal(key.description, 'Doigt: annulaire gauche');
	assert.equal(one({ base: text('a') }, {}).description, '');
});

test('hidden keys, other hands and keys not asked for are left out, and the frame follows', () => {
	const geometry = board(
		{ id: A, hand: 'left', finger: 'index' },
		{ id: B, hand: 'right', finger: 'index' },
		{ id: 'KeyC' }
	);
	const ids = (options) => buildViewModel(PLAIN, geometry, options).keys.map((key) => key.id);
	assert.deepEqual(ids({}), [A, B, 'KeyC']);
	assert.deepEqual(ids({ hands: ['right'] }), [B, 'KeyC'], 'a key no hand owns stays');
	assert.deepEqual(ids({ only: [B] }), [B]);
	assert.deepEqual(ids({ keys: { [A]: { hidden: true } } }), [B, 'KeyC']);
	const framed = buildViewModel(PLAIN, geometry, { only: [B] }).geometry;
	assert.deepEqual([framed.minX, framed.width], [1, 1]);
});

test('a customization naming a key the board lacks is refused by its group', () => {
	assert.throws(() => build({ only: ['KeyZ'] }), /keyviz: only names key « KeyZ », not in row/);
	assert.throws(
		() => build({ remap: { KeyZ: A } }),
		/keyviz: remap names key « KeyZ », not in row/
	);
	assert.throws(() => build({ keys: { KeyZ: {} } }), /keyviz: keys names key « KeyZ », not in row/);
});

test('an unknown dead key or look, or a broken geometry, is refused', () => {
	assert.throws(() => build({ deadKey: 'tilde' }), /keyviz: the layout has no dead key « tilde »/);
	assert.throws(() => build({ deadKey: 'toString' }), /no dead key « toString »/);
	assert.throws(() => build({ look: 'retro' }), /unknown look/);
	assert.throws(() => buildViewModel(PLAIN, { ...AB, family: 'round' }), /invalid geometry row/);
});

// ==================================
// ===== 4) Remap and dead keys =====
// ==================================

test('a remapped key shows another key’s outputs, a key remapped to nothing none', () => {
	const view = build({ remap: { [A]: B, [B]: null } });
	const a = shown(view, A);
	assert.deepEqual([a.code, a.source], [A, B]);
	assert.deepEqual(legends(a), [
		['base', 'b'],
		['shift', 'B']
	]);
	const empty = shown(view, B);
	assert.equal(empty.source, undefined);
	assert.deepEqual(empty.legends, []);
	assert.ok(empty.classes.includes('keyviz-blank'));
	assert.ok(!a.classes.includes('keyviz-blank'));
});

test('a remap may name one layer, shown as the base', () => {
	const model = layout(
		{ [A]: { base: text('a') }, [B]: { base: text('b'), m3: text('€') } },
		{ combinations: { base: 'base', option: 'm3' } }
	);
	const view = buildViewModel(model, AB, { remap: { [A]: { code: B, layer: 'option' } } });
	assert.deepEqual(view.keys[0].legends, [
		{ slot: 'base', layer: 'm3', kind: 'text', text: '€', value: '€' }
	]);
	const raw = buildViewModel(model, AB, { remap: { [A]: { code: B, layer: 'm3' } } });
	assert.equal(raw.keys[0].legends[0].layer, 'm3');
	const alone = buildViewModel(model, AB, {
		single: 'base',
		remap: { [A]: { code: B, layer: 'option' } }
	});
	assert.deepEqual(legends(alone.keys[0]), [['single', '€']]);
	const nothing = buildViewModel(model, AB, { remap: { [A]: { code: B, layer: 'shift' } } });
	assert.deepEqual(nothing.keys[0].legends, []);
	const whole = buildViewModel(model, AB, { remap: { [A]: { code: B } } });
	assert.deepEqual(legends(whole.keys[0]), [
		['base', 'b'],
		['option', '€']
	]);
});

test('a dead key shows what follows it, and the key that opens it keeps its own legends', () => {
	const model = layout(
		{
			[A]: { base: text('a') },
			[B]: { base: dead('grave', '`'), shift: text('x') }
		},
		{ deadKeys: { grave: { terminator: '`', keys: { [A]: { base: text('à') } } } } }
	);
	const geometry = board({ id: A }, { id: B }, { id: 'ShiftLeft', legend: 'shift' });
	const view = buildViewModel(model, geometry, { deadKey: 'grave' });
	assert.equal(view.deadKey, 'grave');
	assert.equal(view.deadKeyLegend, '`');
	assert.deepEqual(legends(shown(view, A)), [['base', 'à']]);
	assert.ok(!shown(view, A).classes.includes('keyviz-dead-open'));
	assert.equal(shown(view, A).deadState, null);
	const opener = shown(view, B);
	assert.deepEqual(legends(opener), [
		['base', '`'],
		['shift', 'x']
	]);
	assert.equal(opener.deadState, 'grave');
	assert.ok(opener.classes.includes('keyviz-dead-open'));
	assert.ok(opener.classes.includes('keyviz-has-dead'));
	const closed = buildViewModel(model, geometry);
	assert.equal(closed.deadKey, null);
	assert.equal(closed.deadKeyLegend, null);
	assert.ok(!shown(closed, B).classes.includes('keyviz-dead-open'));
});

test('only the keys that start the dead key on a layer shown open it', () => {
	const model = layout(
		{
			[A]: { base: text('a'), option: dead('grave', '`') },
			[B]: { base: dead('grave', '`') }
		},
		{ deadKeys: { grave: { terminator: '`', keys: { [A]: { base: text('à') } } } } }
	);
	const view = buildViewModel(model, AB, { deadKey: 'grave', single: 'base' });
	assert.deepEqual(
		legends(shown(view, A)),
		[['single', 'à']],
		'it types here, and starts it there'
	);
	assert.ok(!shown(view, A).classes.includes('keyviz-dead-open'));
	assert.ok(shown(view, B).classes.includes('keyviz-dead-open'));
	const every = buildViewModel(model, AB, { deadKey: 'grave' });
	assert.ok(shown(every, A).classes.includes('keyviz-dead-open'));
});

test('a dead key no layer shown starts is closed by the keys that start it elsewhere', () => {
	const model = layout(
		{
			[A]: { base: text('a'), shift: text('A') },
			[B]: { base: text('b'), option: dead('grave', '`') }
		},
		{
			deadKeys: {
				grave: { terminator: '`', keys: { [A]: { shift: text('À') }, [B]: { shift: text('B̀') } } }
			}
		}
	);
	const opener = shown(buildViewModel(model, AB, { deadKey: 'grave', single: 'shift' }), B);
	assert.deepEqual(
		legends(opener),
		[['single', '`']],
		'the dead key alone, not what B gives after it'
	);
	assert.equal(opener.deadState, 'grave');
	assert.ok(opener.classes.includes('keyviz-dead-open'));
});

test('a dead key in an upper layer marks the key but opens nothing by itself', () => {
	const key = one({ base: text('a'), shift: dead('grave', '`') }, {});
	assert.equal(key.deadState, null);
	assert.ok(key.classes.includes('keyviz-has-dead'));
	const plain = one({ base: text('a') }, {});
	assert.ok(!plain.classes.includes('keyviz-has-dead'));
	assert.equal(one({ base: dead('g', '`') }, { single: 'base' }).deadState, 'g');
});

// ==========================================
// ===== 5) Overlay, action and caption =====
// ==========================================

test('an overlay replaces the characters of the keys it names and dims the others', () => {
	const overlay = { name: 'Nav', keys: { [A]: { symbol: '←', name: 'Left' } } };
	const view = build({ overlay, keys: { [A]: { tap: 'enter' }, [B]: { tap: 'enter' } } });
	const a = shown(view, A);
	assert.deepEqual(a.legends, [{ slot: 'single', kind: 'overlay', text: '←', name: 'Left' }]);
	assert.ok(a.classes.includes('keyviz-overlay'));
	assert.ok(!a.classes.includes('keyviz-dimmed'));
	assert.ok(!a.classes.includes('keyviz-tap-hold'), 'the overlay replaces the pair');
	assert.equal(a.name, 'Left');
	const b = shown(view, B);
	assert.ok(b.classes.includes('keyviz-dimmed'));
	assert.ok(!b.classes.includes('keyviz-overlay'));
	assert.ok(b.classes.includes('keyviz-tap-hold'));
	const plain = build();
	assert.ok(!plain.keys[0].classes.includes('keyviz-dimmed'));
	const bare = build({ overlay: { name: 'Empty' } });
	assert.ok(bare.keys[0].classes.includes('keyviz-dimmed'));
});

test('a key that runs an action shows its sign or words and is named by it', () => {
	const action = { sign: '⇧', words: 'Sel\u00ADect all', corner: 'q', held: 'Shift' };
	const key = one({ base: text('a') }, { keys: { [A]: { action } } });
	assert.deepEqual(key.legends, [
		{
			slot: 'single',
			kind: 'action',
			text: '⇧',
			name: 'Select all',
			action: { sign: '⇧', words: 'Sel\u00ADect all', corner: 'q', held: 'Shift' }
		}
	]);
	assert.ok(key.classes.includes('keyviz-runs-action'));
	assert.equal(key.name, 'Select all');
	const worded = one({}, { keys: { [A]: { action: { words: 'Sel\u00ADect' } } } });
	assert.equal(worded.legends[0].text, 'Select');
	assert.deepEqual(worded.legends[0].action, {
		sign: '',
		words: 'Sel\u00ADect',
		corner: '',
		held: ''
	});
	const named = one({}, { keys: { [A]: { action: { sign: '⇱', name: 'To the start' } } } });
	assert.equal(named.legends[0].text, '⇱');
	assert.equal(named.legends[0].name, 'To the start');
	assert.equal(named.legends[0].action.words, '');
});

test('a caption takes the whole key and names it', () => {
	const key = one({ base: text('a') }, { keys: { [A]: { caption: 'Ergo', captionSize: 'word' } } });
	assert.deepEqual(key.legends, [
		{ slot: 'single', kind: 'caption', text: 'Ergo', name: 'Ergo', captionSize: 'word' }
	]);
	assert.equal(key.name, 'Ergo');
	assert.ok(!key.classes.includes('keyviz-runs-action'));
});

// ==================================
// ===== 6) Keycaps and merging =====
// ==================================

test('a keycap shows the capital alone for a letter and its capital', () => {
	const keycap = (base, shift, option) =>
		legends(
			one(
				{ base: text(base), shift: text(shift), ...(option ? { option: text(option) } : {}) },
				{ keycap: true }
			)
		);
	assert.deepEqual(keycap('é', 'É'), [['single', 'É']]);
	assert.deepEqual(keycap('a', 'A', '€'), [
		['shift', 'A'],
		['option', '€']
	]);
	const both = [
		['base', '1'],
		['shift', '2']
	];
	assert.deepEqual(keycap('1', '2'), both);
	assert.deepEqual(keycap('a', 'B'), [
		['base', 'a'],
		['shift', 'B']
	]);
	assert.deepEqual(keycap('ab', 'AB'), [
		['base', 'ab'],
		['shift', 'AB']
	]);
	// A circled letter is a symbol, not a letter, though it has a capital.
	assert.deepEqual(keycap('ⓐ', 'Ⓐ'), [
		['base', 'ⓐ'],
		['shift', 'Ⓐ']
	]);
	assert.deepEqual(legends(one({ base: text('a'), shift: text('A') }, {})), [
		['base', 'a'],
		['shift', 'A']
	]);
});

test('a keycap keeps a dead output and a lone layer where they are', () => {
	const options = { keycap: true };
	assert.deepEqual(legends(one({ base: dead('s', 'a'), shift: text('A') }, options)), [
		['base', 'a'],
		['shift', 'A']
	]);
	assert.deepEqual(legends(one({ base: text('a'), shift: dead('s', 'A') }, options)), [
		['base', 'a'],
		['shift', 'A']
	]);
	assert.deepEqual(legends(one({ base: text('a') }, options)), [['base', 'a']]);
	assert.deepEqual(legends(one({ shift: text('A') }, options)), [['shift', 'A']]);
});

test('a letter with no capital is drawn once, not twice', () => {
	const key = one({ base: text('漢'), shift: text('漢') }, { keycap: true });
	assert.deepEqual(legends(key), [['single', '漢']]);
	assert.equal(key.legends[0].mergedLayer, 'shift');
});

test('two layers typing the same are one legend filling their column', () => {
	const key = one(
		{ base: text('1'), shift: text('1'), option: text('2'), shift_option: text('2') },
		{}
	);
	assert.deepEqual(
		key.legends.map((entry) => [entry.slot, entry.span, entry.mergedLayer, entry.text]),
		[
			['base', 'left', 'shift', '1'],
			['option', 'right', 'shift_option', '2']
		]
	);
	assert.equal(key.name, '1, Shift 1, AltGr 2, Shift AltGr 2');
	const right = one({ option: text('2'), shift_option: text('2') }, {});
	assert.deepEqual(
		right.legends.map((entry) => [entry.slot, entry.span]),
		[['option', 'right']]
	);
	const centred = one({ base: text('1'), shift: text('1') }, {});
	assert.deepEqual(
		centred.legends.map((entry) => [entry.slot, entry.span]),
		[['single', undefined]]
	);
	assert.equal(centred.name, '1, Shift 1');
	const mixed = one({ base: text('1'), shift: text('1'), option: text('2') }, {});
	assert.deepEqual(
		mixed.legends.map((entry) => entry.slot),
		['base', 'option']
	);
});
