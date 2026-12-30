// tools/test/test-keyboard-map-view.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map View Test
 * DESCRIPTION:
 * What « My keyboard » shows of its model (common/ui/keyboard_map/view.js) and
 * the way its links take (routes.js): the kinds a key has, the entries of each
 * view, the links drawn when there are many, and, on the row-staggered
 * keyboards, no link over the middle of a key, where its label is.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { appPath } = require('../lib/paths.cjs');

const read = (...parts) => fs.readFileSync(appPath('common', 'ui', ...parts), 'utf8');
const run = (name, context) =>
	vm.runInContext(read(...name), context, { filename: appPath('common', 'ui', ...name) });
/** What some scripts of the pages make, run in their order. */
const make = (names, value) => {
	const context = vm.createContext({ console });
	for (const name of names) run(name, context);
	return vm.runInContext(value, context);
};
const load = (name, value) => make([name], value);
const model = load(['keyboard_map', 'model.js'], 'KeyboardMapModel');
const view = make(
	[
		['keyboard_map', 'model.js'],
		['keyboard_map', 'view.js']
	],
	'KeyboardMapView'
);
const routes = load(['keyboard_map', 'routes.js'], 'KeyboardMapRoutes');
const { getGeometry } = load(['_generated', 'keyviz_bundle.js'], 'KEYVIZ');
const plain = (value) => JSON.parse(JSON.stringify(value));

const row = (family, keys, rest) => ({ family, keys, on: true, ...rest });
const readerOf = (rows, off = false) =>
	view.reader(model.read({ schema: model.SCHEMA, os: 'windows', labels: { copy: 'Copy' }, rows }), {
		off
	});

const reader = readerOf([
	row('tap_hold', ['left_alt'], { opens: 'nav', hold: true }),
	row('tap_hold', ['left_alt'], { action: 'copy' }),
	row('tap_hold', ['caps_lock'], { action: 'copy' }),
	row('tap_hold', ['tab'], { action: 'copy', on: false }),
	row('pair', ['left_alt', 'caps_lock'], { action: 'copy' }),
	row('layer', ['KeyE'], { layer: 'nav', binding: 'arrow_up' }),
	row('shortcut', ['char:s'], { action: 'copy', modifiers: ['shift', 'ctrl'] }),
	row('gesture', [], { action: 'copy', where: 'Swipe' })
]);
assert.deepEqual(plain(reader.kindsOf('AltLeft')), ['layer', 'press', 'combination']);
assert.deepEqual(plain(reader.kindsOf('CapsLock')), ['remap', 'combination'], 'no hold: replaced');
assert.deepEqual(plain(reader.kindsOf('Tab')), [], 'a setting switched off is no behaviour');
assert.deepEqual(plain(reader.kindsOf('KeyE')), [], 'a key of a layer does nothing by itself');
assert.deepEqual(plain(reader.holders('nav')), ['AltLeft']);
assert.deepEqual(plain(reader.modifierSets()), ['ctrl+shift']);
const familiesOf = (shown) => plain(reader.listed(shown).map((entry) => entry.family));
assert.deepEqual(familiesOf({ view: 'layers', layer: 'nav' }), ['layer']);
assert.deepEqual(familiesOf({ view: 'shortcuts', modifiers: 'ctrl+shift' }), [
	'shortcut',
	'gesture'
]);
assert.deepEqual(familiesOf({ view: 'all', kind: 'remap' }), ['tap_hold']);
for (const entry of reader.entries)
	assert.ok(view.VIEWS.includes(view.viewOf(entry)), `${entry.family} has a view`);

assert.equal(reader.countOf('press'), 1, 'a key with a tap and a hold is one key');
assert.equal(reader.countOf('combination'), 1, 'a combination of two keys is one combination');
assert.equal(reader.countOf('remap'), 1, 'a setting switched off is not counted');

// Three links are all drawn; one more, and only the ones pointed at are.
const pairs = [...'ABCD'].map((letter) =>
	row('pair', ['caps_lock', `Key${letter}`], { action: 'copy' })
);
const linksOf = (rows, pointed = {}) =>
	plain(readerOf(rows).links({ entry: null, key: null, ...pointed })).map(({ number }) => number);
assert.deepEqual(linksOf(pairs.slice(0, 3)), [1, 2, 3]);
assert.deepEqual(linksOf(pairs), []);
assert.deepEqual(linksOf(pairs, { key: 'KeyD' }), [4], 'the number stays the one of the list');
assert.deepEqual(linksOf(pairs, { key: 'CapsLock' }), [1, 2, 3, 4]);
assert.deepEqual(linksOf(pairs.slice(0, 3), { key: 'KeyZ' }), [], 'a key in no combination');
const worn = readerOf(pairs).numbersByKey();
assert.deepEqual(plain(worn.get('CapsLock')), [1, 2, 3, 4], 'a key wears all its numbers');
assert.deepEqual(plain(worn.get('KeyB')), [2]);

const mixed = readerOf([pairs[0], row('chord', ['KeyS', 'KeyN'], { action: 'copy' }), pairs[1]]);
assert.deepEqual(
	plain([...mixed.numbers().values()]),
	[1, 2, 3],
	'the numbers follow the list, grouped by family'
);
assert.deepEqual(plain(mixed.numbersByKey().get('KeyS')), [3]);

// A repeated tap belongs to the presses; a sequence to the combinations, linked when it
// goes from one key to another, and only numbered when it is longer.
const step = (key, ...modifiers) => ({ key, modifiers });
const stepped = readerOf([
	row('taps', undefined, { steps: [step(undefined, 'shift')], taps: 2, action: 'copy' }),
	row('sequence', undefined, { steps: [step('KeyK', 'ctrl'), step('KeyS')], action: 'copy' }),
	row('sequence', undefined, { steps: [step('KeyK'), step('KeyD'), step('KeyF')], action: 'copy' })
]);
assert.deepEqual(plain(stepped.kindsOf('ShiftRight')), ['repeat'], 'either Shift');
assert.deepEqual(plain(stepped.kindsOf('KeyK')), ['combination']);
assert.equal(view.viewOf(stepped.entries[0]), 'presses');
assert.deepEqual(plain(stepped.links({ entry: null, key: null }).map(({ number }) => number)), [1]);
assert.deepEqual(plain(stepped.numbersByKey().get('KeyK')), [1, 2]);
assert.deepEqual(plain(stepped.numbersByKey().get('KeyF')), [2], 'the third key too');

// A label takes the middle of its key: half its width, a third of its height.
const LABEL = { width: 0.25, height: 0.15 };
const covers = (key, a, b) => {
	const [x, y] = [key.x + (key.w || 1) / 2, key.y + (key.h || 1) / 2];
	return (
		Math.min(a.x, b.x) < x + LABEL.width &&
		Math.max(a.x, b.x) > x - LABEL.width &&
		Math.min(a.y, b.y) < y + LABEL.height &&
		Math.max(a.y, b.y) > y - LABEL.height
	);
};
let routed = 0;
for (const form of ['iso', 'ansi', 'apple_iso', 'jis', 'abnt']) {
	const geometry = getGeometry(form);
	const keys = geometry.keys.filter((key) => !key.h || key.h === 1);
	for (const from of keys)
		for (const to of keys) {
			if (from === to) continue;
			for (const index of [0, 1, 2]) {
				const points = routes.route(geometry, [from.id, to.id], index);
				routed += 1;
				points.slice(1).forEach((point, at) => {
					const under = keys.find((key) => covers(key, points[at], point));
					assert.equal(
						under,
						undefined,
						`${form}: ${from.id} to ${to.id} crosses ${under && under.id}`
					);
				});
			}
		}
}
assert.ok(routed > 10000, `${routed} links routed`);
assert.equal(routes.route(getGeometry('iso'), ['CapsLock', 'Nowhere'], 0), null);

console.log(`keyboard map view: ok (${routed} links cross no label)`);

// What a keycap reads, in a browser set to Turkish: the layout decides, never the browser.
const words = vm.runInNewContext(
	`String.prototype.toLocaleUpperCase = function () { return this.replaceAll('i', 'İ').toUpperCase(); };
	${read('keyboard_map', 'model.js')};${read('keyboard_map', 'words.js')};KeyboardMapWords`
);
const caps = (levels) => {
	const say = words.speaker({ levels, os: 'windows', layers: {} }, () => []);
	return Object.keys(levels.base).map((code) => say.cap(code));
};
const FRENCH = { KeyI: 'i', Digit2: 'é', Comma: ',', BracketLeft: { dead: '^' } };
assert.deepEqual(caps({ base: FRENCH }), ['I', 'É', ',', '^'], 'only the first level is known');
assert.deepEqual(caps({ base: FRENCH, shift: { KeyI: 'I', Digit2: '2', Comma: '?' } }), [
	'I',
	'É',
	',',
	'^'
]);
const TURKISH = { KeyI: 'ı', Quote: 'i' };
assert.deepEqual(caps({ base: TURKISH }), ['I', 'İ'], 'two keys of I, so one is dotted');
assert.deepEqual(caps({ base: TURKISH, shift: { KeyI: 'I', Quote: 'İ' } }), ['I', 'İ']);
assert.deepEqual(caps({ base: { KeyI: 'I', Quote: 'i' } }), ['I', 'İ'], 'as Windows names VK_I');
assert.deepEqual(caps({ base: { Minus: 'ß' }, shift: { Minus: '?' } }), ['ß']);
