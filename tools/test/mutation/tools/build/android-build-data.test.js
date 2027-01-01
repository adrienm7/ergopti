// tools/test/mutation/tools/build/android-build-data.test.js

/**
 * ==============================================================================
 * MODULE: Android Build Data Edges Tests
 * DESCRIPTION:
 * Gives the tools that write the data of the Android application ({ergoptia.android}/tools)
 * the inputs they refuse and the rare ones they accept: the shared constants, the
 * layouts, the boards of big keys, and the places the probe reads.
 *
 * ROOT CAUSE ENCODED:
 * Nothing is parsed again on the phone. A value of the wrong kind, a name used twice
 * or a layout that is not there would ship as it is, so the build must name it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const require = createRequire(import.meta.url);
const { assetsSandbox, item, BOARD } = require('../../../lib/mutation-android-tools-assets.cjs');
const { MENU, plantSharedData, TOUCH } = require('../../../lib/mutation-android-tools-data.cjs');
const source = (name) => require(repoPaths.abs('ergoptia.android', 'tools', name));

/** The class make-data.cjs writes, some shared files replaced; or a call that fails. */
function shared(t, files) {
	const box = sandbox(t);
	plantSharedData(box.plant);
	for (const [name, value] of Object.entries(files)) box.plant(`${TOUCH}/${name}.json`, value);
	const { exports } = load(toolOf('android', 'make-data.cjs'), {
		fakes: { fs, '#paths': box.paths }
	});
	return exports.sharedClass;
}
/** The width from which a screen is wide, which the situations are drawn with. */
const WIDE = { id: 'wideFrom', type: 'slider', min: 3, max: 8, perMode: true };
const pages = (...rows) => ({
	'settings/pages': { ...MENU, pages: { main: [{ rows: [WIDE, ...rows] }] }, stored: [] }
});

test('a shared value becomes a constant of its own kind', (t) => {
	const text = shared(t, {
		shapes: {
			width: 1.5,
			sizes: [1, 2.5],
			on: true,
			tints: ['#0a0b0c'],
			deep: { one: { two: 'x' } }
		}
	})();
	for (const line of [
		'static final float WIDTH = 1.5f;',
		'static final float[] SIZES = { 1f, 2.5f };',
		'static final boolean ON = true;',
		'static final int[] TINTS = { 0xff0a0b0c };',
		'static final String DEEP_ONE_TWO = "x";'
	])
		assert.ok(text.includes(line), line);
});

test('a shared value no Java type holds stops the build, with its name', (t) => {
	for (const [shapes, message] of [
		[{ tint: '#0A0B0C' }, 'Shapes: TINT: #0A0B0C is no color of six hexadecimal digits'],
		[{ sizes: [1, 'a'] }, 'Shapes: SIZES: values of several kinds'],
		[{ list: [{ id: 'a', name: 'A' }, { id: 'b' }] }, 'Shapes: every item of LIST needs id, name']
	])
		assert.throws(shared(t, { shapes }), { message });
});

test('a setting with a list that is gone, two defaults or two owners stops the build', (t) => {
	const row = (id, value) => ({ id, type: 'switch', default: value });
	for (const choices of ['look.gone', 'gone.themes'])
		assert.throws(shared(t, pages({ id: 'a', type: 'choice', choices })), {
			message: `settings: no list ${choices}`
		});
	assert.doesNotThrow(shared(t, pages(row('caps', true), row('caps', true))));
	assert.throws(shared(t, pages(row('caps', true), row('caps', false))), {
		message: 'settings: caps has the defaults true and false'
	});
	// One stored without a row counts as those of the pages do.
	const { 'settings/pages': drawn } = pages(row('caps', true));
	const twice = { ...drawn, stored: [{ id: 'caps', default: false }] };
	assert.throws(shared(t, { 'settings/pages': twice }), {
		message: 'settings: caps has the defaults true and false'
	});
	assert.throws(shared(t, pages(row('oneHand', true), row('one_hand', true))), {
		message: 'settings: one_hand and oneHand are both Shared.Defaults.ONE_HAND'
	});
});

test('a page no menu opens and a button that opens none stop the build', (t) => {
	const settings = { ...MENU, pages: { main: [{ rows: [WIDE] }], lost: [] }, stored: [] };
	assert.throws(shared(t, { 'settings/pages': settings }), {
		message: 'settings: no way to lost in the menu'
	});
	assert.throws(
		shared(t, {
			'settings/pages': { ...settings, pages: { main: settings.pages.main }, buttons: ['gone'] }
		}),
		{
			message: 'settings: a button leads to no page: gone'
		}
	);
	const text = shared(t, pages())();
	for (const line of [
		'static final String[] PAGES_ID = { "main" };',
		'static final String[] BUTTONS = { "main" };'
	])
		assert.ok(text.includes(line), line);
});

test('the settings file knows the usual value of what does not follow another setting', (t) => {
	const row = (id, value, more = {}) => ({ id, type: 'switch', default: value, ...more });
	const text = shared(
		t,
		pages(
			row('caps', true),
			row('last', true),
			row('wide', true, { follows: 'caps' }),
			row('height', 54, { type: 'slider', min: 1, max: 99, perMode: true })
		)
	)();
	for (const line of [
		'static final String[] FLAGS_ID = { "caps", "family_fam" };',
		'static final boolean[] FLAGS_USUAL = { true, true };',
		'static final String[] NUMBERS_ID = { "heightFold" };',
		'static final int[] NUMBERS_USUAL = { 54 };',
		'static final String[] DESKTOP_PATH = { "keys.sound" };'
	])
		assert.ok(text.includes(line), line);
	assert.match(text, /static final int VERSION = \d+;/);
});

test('a layout may hold a dead key, and no other sign that parts its values', async () => {
	const { DEAD, writeLayout } = await import(
		pathToFileURL(repoPaths.abs('ergoptia.android', 'tools', 'layout-pack.mjs')).href
	);
	const layout = (sign) => ({ name: 'One', language: '', rows: { KeyA: [sign] }, dead: {} });
	assert.ok(writeLayout(layout(`${DEAD}circ`)).includes(`${DEAD}circ`));
	for (const sign of ['\u001f', '\u001d', '\n'])
		assert.throws(() => writeLayout(layout(sign)), { message: 'One: a sign that parts values' });
});

const evdev = (place) => ({ KeyA: 30, KeyB: 48, KeyC: 46, Digit1: 2 })[place];

test('a key without a sign Android can hold keeps its place and writes nothing', () => {
	const { keyCharacterMap } = source('make-system-layouts.cjs');
	const rows = {
		KeyA: [{ dead: 'gone' }, { other: 1 }],
		KeyB: ['ß', 'ß'],
		KeyC: ['ab', null, 'c'],
		Digit1: ['&', '1']
	};
	const text = keyCharacterMap({ id: 'x', language: 'de', rows }, evdev);
	assert.match(text, /^map key 30 A$/m);
	// The digit is behind Shift, and a shortcut still asks for it.
	assert.match(text, /^map key 2 1$/m);
	assert.ok(text.includes("key A {\n\tlabel: ' '\n\tbase: none\n\tshift: none\n"));
	// The capital of « ß » is two letters, which no label holds.
	assert.ok(text.includes("key B {\n\tlabel: '\\u00df'\n"));
	assert.ok(text.includes("key C {\n\tlabel: ' '\n\tbase: none\n\tshift: none\n\tralt: 'c'\n"));
});

test('a layout of the list that the library lost stops the build', () => {
	const { files } = source('make-system-layouts.cjs');
	assert.throws(() => files([]), /^Error: system-layouts\.json: no layout /);
});

test('an app that carries its words is refused by the environment of the tool itself', () => {
	const { exports } = load(toolOf('android', 'word-files.cjs'), {
		process: fakeProcess({ env: { ANDROID_CARRY_WORDS: '1' } })
	});
	assert.throws(() => exports.refuse(), /tested and measured without it/);
	assert.equal(exports.placeOf('x/{tag}/{asset}'), exports.CARRIED);
	const { exports: published } = load(toolOf('android', 'word-files.cjs'));
	assert.doesNotThrow(() => published.refuse());
});

test('a keyboard that is gone moved no key', () => {
	const { moved } = source('key-places.cjs');
	assert.equal(moved({ keys: [{ says: 'a', place: [0, 0, 1, 1] }] }, null), '');
});

test('an empty band under the keys is told with its height', () => {
	const { placed } = source('key-places.cjs');
	const state = {
		...{ api: 26, screen: [100, 200], usable: [100, 200], window: [0, 100, 100, 200] },
		...{ keys: [{ says: 'a', place: [0, 100, 10, 130] }], tree: { shown: true } }
	};
	assert.deepEqual(placed(state, ' once'), ['an empty band of 70 pixels under the keys once']);
});

/** make-assets.mjs on small data; `change` replaces some of it before the run. */
function assets({ layouts = [], offered = [{ id: 'fam', on: true }], change = () => {} }) {
	const box = assetsSandbox({
		...{ offered, presets: { recommended: ['fam'] }, families: { fam: [item('a', 'b')] } },
		data: { library_sources: {}, layouts, boards: {} }
	});
	change(box);
	return { box, ...box.make() };
}

test('a board of big keys may have a key without a letter, and a signal of its own', () => {
	const keys = [
		{ x: 0, slides: { n: 'b' }, numbers: {} },
		{ x: 1, signal: '.' }
	];
	const { box, status, stderr } = assets({
		change: ({ plant }) =>
			plant(`${TOUCH}/boards/board-one.json`, JSON.stringify({ ...BOARD, keys }))
	});
	assert.equal(status, 0, stderr);
	const [, text] = box.asset('layouts/b.txt').trimEnd().split('\t');
	assert.deepEqual(JSON.parse(text).rows, {
		k0: [null, null, null, null],
		k0n: ['b', null, null, null],
		k1: ['\u0003.', null, null, null]
	});
});

test('a layout two systems would file apart, or a family nobody wrote, stops the build', () => {
	const capital = assets({ layouts: [{ id: 'Upper', name: 'U', rows: {} }] });
	assert.equal(capital.status, 1);
	assert.match(capital.stderr, /Error: layout id: Upper/);
	const gone = assets({ offered: [{ id: 'gone', on: true }] });
	assert.equal(gone.status, 1);
	assert.match(gone.stderr, /Error: No hotstring in gone\./);
});
