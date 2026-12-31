// tools/test/outside_lots/pages/keyboard_map_views.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Views Test
 * DESCRIPTION:
 * Which kinds of behavior « My keyboard » gives a key, what each of its views
 * lists, how it counts them, and which combinations it links.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { pageScripts, plain } = require('../support/page_scripts.cjs');

const scripts = pageScripts(['keyboard_map/model.js', 'keyboard_map/view.js']);
const [model, view] = ['KeyboardMapModel', 'KeyboardMapView'].map(scripts);

const row = (family, keys, more) => ({ family, keys, on: true, action: 'copy', ...more });
const hold = (key, more) => row('tap_hold', [key], { hold: true, ...more });
const opens = (key, layer) => hold(key, { action: undefined, opens: layer });
const layer = (key, name) => ({
	family: 'layer',
	keys: [key],
	layer: name,
	binding: 'x',
	on: true
});

/** What reads a map of these rows. */
const readerOf = (rows, off = false) =>
	view.reader(model.read({ schema: 1, os: 'linux', labels: { copy: 'Copy' }, rows }), { off });
const ids = (entries) => plain(entries).map(({ id }) => Number(id.slice(6)));

test('a key has the kind of each thing it does, the strongest first', () => {
	for (const [rows, kinds] of [
		[[row('key', ['KeyA'])], ['remap']],
		[[row('taps', ['KeyA'], { taps: 2 })], ['repeat']],
		[[row('taps', ['KeyA'])], ['repeat']],
		[[row('pair', ['KeyA', 'KeyB'])], ['combination']],
		[[row('chord', ['KeyB', 'KeyA'])], ['combination']],
		[[row('release', ['KeyA'])], ['combination']],
		[[row('sequence', ['KeyA'])], ['combination']],
		[[row('shortcut', ['KeyA'], { modifiers: ['ctrl'] })], ['shortcut']],
		[[row('script', ['KeyB', 'KeyA'])], ['shortcut']],
		[[layer('KeyA', 'nav')], []],
		[[row('gesture', ['KeyA'])], []],
		[[row('tap_hold', ['KeyA'], { taps: 2 })], ['repeat']],
		[[hold('KeyA', { taps: 2 })], ['repeat']],
		[[hold('KeyA')], ['press']],
		[[opens('KeyA', 'nav')], ['layer']],
		// A tap alone replaces the key; beside a hold, it is one of two presses.
		[[row('tap_hold', ['KeyA'])], ['remap']],
		[
			[row('tap_hold', ['KeyA']), row('taps', ['KeyA'], { hold: true })],
			['remap', 'repeat']
		],
		[[row('tap_hold', ['KeyA']), hold('KeyB')], ['remap']],
		[
			[row('tap_hold', ['KeyA']), opens('KeyA', 'nav')],
			['layer', 'press']
		],
		[
			[
				row('shortcut', ['KeyA'], { modifiers: ['ctrl'] }),
				row('pair', ['KeyA', 'KeyB']),
				row('taps', ['KeyA']),
				hold('KeyA'),
				row('key', ['KeyA']),
				opens('KeyA', 'nav')
			],
			['layer', 'remap', 'press', 'repeat', 'combination', 'shortcut']
		]
	])
		assert.deepEqual(plain(readerOf(rows).kindsOf('KeyA')), kinds, JSON.stringify(rows));
	assert.deepEqual(plain(readerOf([]).kindsOf('KeyA')), []);
	assert.deepEqual(plain(view.KINDS), [
		'layer',
		'remap',
		'press',
		'repeat',
		'combination',
		'shortcut'
	]);
	assert.deepEqual(plain(view.VIEWS), ['all', 'presses', 'layers', 'combinations', 'shortcuts']);
});

test('a setting switched off is shown on demand, and is never a behavior', () => {
	const rows = [row('key', ['KeyA'], { on: false }), row('taps', ['KeyA'])];
	assert.deepEqual(ids(readerOf(rows).entries), [2]);
	const all = readerOf(rows, true);
	assert.deepEqual(ids(all.entries), [1, 2]);
	assert.deepEqual(ids(all.of('KeyA')), [1, 2]);
	assert.deepEqual(plain(all.kindsOf('KeyA')), ['repeat']);
	assert.equal(all.countOf('remap'), 0);
});

test('a key is found under each entry that uses it, once', () => {
	const reader = readerOf([
		row('pair', ['KeyA', 'KeyA']),
		row('chord', ['KeyA', 'char:é']),
		row('key', ['KeyB'])
	]);
	assert.deepEqual(ids(reader.of('KeyA')), [1, 2]);
	assert.deepEqual(ids(reader.of('KeyB')), [3]);
	assert.deepEqual(ids(reader.of(null)), [], 'a character no key types is under no key');
	assert.deepEqual(ids(reader.of('KeyC')), []);
});

test('each view lists its families, narrowed as asked', () => {
	const reader = readerOf([
		row('tap_hold', ['KeyA']),
		row('taps', ['KeyA']),
		row('key', ['KeyB']),
		layer('KeyA', 'nav'),
		layer('KeyA', 'sym'),
		row('pair', ['KeyA', 'KeyB']),
		row('chord', ['KeyA', 'KeyB']),
		row('release', ['KeyA', 'KeyB']),
		row('sequence', ['KeyA', 'KeyB']),
		row('shortcut', ['KeyA'], { modifiers: ['shift', 'ctrl'] }),
		row('shortcut', ['KeyA'], { modifiers: ['alt'] }),
		row('script', ['KeyB', 'KeyA']),
		row('gesture', [], { where: 'Swipe' })
	]);
	const listed = (state) => ids(reader.listed(state));
	assert.equal(listed({ view: 'all' }).length, 13);
	assert.deepEqual(listed({ view: 'all', kind: 'remap' }), [1, 3]);
	assert.deepEqual(
		listed({ view: 'presses', kind: 'remap' }),
		[1, 2, 3],
		'only « all » has a kind'
	);
	assert.deepEqual(listed({ view: 'layers', layer: 'nav' }), [4]);
	assert.deepEqual(listed({ view: 'combinations' }), [6, 7, 8, 9]);
	assert.deepEqual(listed({ view: 'shortcuts', modifiers: 'ctrl+shift' }), [10, 13]);
	assert.deepEqual(listed({ view: 'shortcuts', modifiers: 'KeyB' }), [12, 13]);
	assert.deepEqual(plain(reader.layers), ['nav', 'sym']);
	assert.deepEqual(plain(reader.modifierSets()), ['ctrl+shift', 'alt', 'KeyB']);
	for (const [index, name] of [
		[0, 'presses'],
		[1, 'presses'],
		[2, 'presses'],
		[3, 'layers'],
		[5, 'combinations'],
		[8, 'combinations'],
		[9, 'shortcuts'],
		[11, 'shortcuts'],
		[12, 'shortcuts']
	])
		assert.equal(view.viewOf(reader.entries[index]), name);
});

test('the modifiers most used come first, whatever their order in a setting', () => {
	const shortcut = (...modifiers) => row('shortcut', ['KeyA'], { modifiers });
	const reader = readerOf([
		shortcut('alt'),
		shortcut('shift', 'ctrl'),
		shortcut('ctrl', 'shift'),
		row('pair', ['KeyA', 'KeyB'], { modifiers: ['win'] })
	]);
	assert.deepEqual(plain(reader.modifierSets()), ['ctrl+shift', 'alt']);
	const [, given] = reader.entries;
	assert.equal(view.modifiersOf(given), 'ctrl+shift');
	assert.deepEqual(plain(given.modifiers), ['shift', 'ctrl'], 'the setting keeps its own order');
});

test('a layer is held by the keys whose hold opens it', () => {
	const reader = readerOf([
		opens('KeyA', 'nav'),
		opens('KeyB', 'sym'),
		{ ...opens('KeyC', 'nav'), hold: false },
		opens('KeyD', 'nav')
	]);
	assert.deepEqual(plain(reader.holders('nav')), ['KeyA', 'KeyD']);
});

test('keys are counted once for what they are, settings one by one', () => {
	const reader = readerOf([
		row('key', ['KeyA']),
		row('key', ['KeyA']),
		row('key', ['KeyB']),
		hold('KeyC'),
		row('tap_hold', ['KeyC']),
		row('taps', ['KeyC']),
		row('taps', ['KeyC'], { taps: 3 }),
		row('pair', ['KeyA', 'KeyB']),
		row('pair', ['KeyA', 'KeyC']),
		row('shortcut', ['KeyA'], { modifiers: ['ctrl'] }),
		row('shortcut', ['KeyA'], { modifiers: ['alt'] }),
		opens('KeyD', 'nav'),
		opens('KeyD', 'sym')
	]);
	const counts = Object.fromEntries(view.KINDS.map((kind) => [kind, reader.countOf(kind)]));
	assert.deepEqual(counts, {
		layer: 2,
		remap: 2,
		press: 1,
		repeat: 1,
		combination: 2,
		shortcut: 2
	});
});

test('the combinations are numbered family by family, as the list groups them', () => {
	const reader = readerOf([
		row('sequence', ['KeyA', 'KeyB', 'KeyA']),
		row('chord', ['KeyB', 'KeyC']),
		row('key', ['KeyA']),
		row('pair', ['KeyA', 'char:é']),
		row('pair', ['KeyA', 'KeyB'])
	]);
	assert.deepEqual(plain([...reader.numbers()]), [
		['entry-4', 1],
		['entry-5', 2],
		['entry-2', 3],
		['entry-1', 4]
	]);
	assert.deepEqual(plain([...reader.numbersByKey()]), [
		['KeyA', [1, 2, 4]],
		['KeyB', [2, 3, 4]],
		['KeyC', [3]]
	]);
	// Two known keys make a link: neither a longer one nor a key nobody can place.
	const links = plain(reader.links({ entry: null, key: null }));
	assert.deepEqual(
		links.map(({ entry, number }) => [entry.id, number]),
		[
			['entry-5', 2],
			['entry-2', 3]
		]
	);
});

test('the links are all drawn while they are few, then the ones pointed at', () => {
	const pairs = ['KeyB', 'KeyC', 'KeyD', 'KeyE'].map((key) => row('pair', ['KeyA', key]));
	const drawn = (rows, pointed) =>
		ids(
			readerOf(rows)
				.links({ entry: null, key: null, ...pointed })
				.map(({ entry }) => entry)
		);
	assert.deepEqual(drawn(pairs.slice(0, 3)), [1, 2, 3]);
	assert.deepEqual(drawn(pairs), []);
	assert.deepEqual(drawn(pairs, { key: 'KeyC' }), [2]);
	assert.deepEqual(drawn(pairs, { key: 'KeyA' }), [1, 2, 3, 4]);
	assert.deepEqual(drawn(pairs, { entry: 'entry-4' }), [4]);
	assert.deepEqual(drawn(pairs, { entry: 'entry-4', key: 'KeyB' }), [1, 4]);
	assert.deepEqual(drawn(pairs.slice(0, 2), { key: 'KeyZ' }), []);
	assert.deepEqual(drawn(pairs.slice(0, 2), { entry: 'entry-9' }), []);
});
