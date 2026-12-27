// tools/test/test-mutation-keyboard-web-nav.cjs

/**
 * ==============================================================================
 * MODULE: Browser Navigation Layer
 * DESCRIPTION:
 * What a key pressed under the layer does on each OS: the repeat count, what
 * the page applies itself and what it only announces.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { load, generated, loadWithData } = require('./lib/mutation-web-load.cjs');

const nav = () => load('keyboard-web', 'nav_layer.js');

const spelled = (press) =>
	press.chords.map((chord) => [...(chord.mods || []), chord.key].join('+')).join(' ');

async function held(os) {
	const layer = (await nav()).createNavLayer({ os, layer: 'nav' });
	layer.enter();
	return layer;
}

test('line start, word and new line keys follow the OS', async () => {
	const expected = {
		windows: ['Home', 'ctrl+ArrowRight', 'End Enter'],
		linux: ['Home', 'ctrl+ArrowRight', 'End Enter'],
		macos: ['meta+ArrowLeft', 'alt+ArrowRight', 'meta+ArrowRight Enter']
	};
	for (const [os, chords] of Object.entries(expected)) {
		const layer = await held(os);
		const presses = ['KeyM', 'Semicolon', 'KeyV'].map((code) => layer.press(code));
		assert.deepEqual(presses.map(spelled), chords, os);
		for (const press of presses) assert.equal(press.emulation, 'text', `${os} ${press.code}`);
	}
});

test('the page applies text editing and announces the rest', async () => {
	const expected = [
		['windows', 'KeyS', 'text'],
		['windows', 'KeyK', 'text'],
		['windows', 'AltRight', 'announce'],
		['windows', 'Comma', 'announce'],
		['windows', 'KeyT', 'announce'],
		['windows', 'KeyN', 'announce'],
		['windows', 'WheelUp', 'announce'],
		['windows', 'Digit3', 'count'],
		['macos', 'Space', 'announce'],
		['macos', 'MetaRight', 'announce']
	];
	for (const [os, code, emulation] of expected)
		assert.equal((await held(os)).press(code).emulation, emulation, `${os} ${code}`);
	const { NAV_EMULATION, NAV_PLATFORMS } = await nav();
	assert.deepEqual(Object.values(NAV_EMULATION), ['text', 'announce', 'count', 'none']);
	assert.ok(Object.isFrozen(NAV_EMULATION));
	assert.deepEqual([...NAV_PLATFORMS], ['windows', 'macos', 'linux']);
});

test('a press says what the key is', async () => {
	const layer = await held('windows');
	const press = layer.press('KeyK');
	assert.ok(Object.isFrozen(press) && Object.isFrozen(press.chords));
	assert.equal(press.code, 'KeyK');
	assert.equal(press.kind, 'keystroke');
	assert.equal(press.action, 'arrow_left');
	assert.equal(press.group, 'cursor');
	assert.ok(press.labelKey.length > 0);
	assert.equal(press.handler, null);
	const bare = layer.press('KeyT');
	assert.deepEqual([bare.action, bare.labelKey, bare.group], [null, null, null]);
	assert.equal(layer.press('KeyZZ'), null);
	const mac = (await held('macos')).press('MetaRight');
	assert.equal(mac.handler, 'tap_escape_hold_option_shift');
	assert.deepEqual([...mac.chords], []);
});

test('a count repeats the last chord of the next repeatable action', async () => {
	const fresh = (await nav()).createNavLayer({ os: 'windows', layer: 'nav' });
	assert.deepEqual([fresh.held, fresh.count], [false, 1]);
	const layer = await held('windows');
	assert.equal(layer.count, 1);
	assert.deepEqual([...layer.press('Digit3').chords], []);
	assert.equal(layer.count, 3);
	assert.equal(layer.press('KeyZZ'), null);
	assert.equal(layer.count, 3);
	assert.equal(spelled(layer.press('KeyV')), 'End Enter Enter Enter');
	assert.equal(layer.count, 1);
	assert.equal(spelled(layer.press('KeyK')), 'ArrowLeft');
	layer.press('Digit3');
	assert.equal(spelled(layer.press('KeyM')), 'Home');
	assert.equal(layer.count, 1);
	layer.press('Digit3');
	layer.press('KeyN');
	assert.equal(layer.count, 1);
});

test('entering and leaving the layer forget the count', async () => {
	const layer = await held('linux');
	assert.equal(layer.held, true);
	layer.press('Digit5');
	layer.leave();
	assert.deepEqual([layer.held, layer.count], [false, 1]);
	assert.throws(() => layer.press('KeyK'), /needs the layer held/);
	assert.throws(() => layer.leave(), /not held/);
	layer.enter();
	assert.equal(layer.count, 1);
	assert.throws(() => layer.enter(), /already held/);
});

test('unknown names are errors', async () => {
	const api = await nav();
	assert.throws(() => api.layerIds('bsd'), /unknown OS bsd/);
	assert.throws(() => api.layerIds('toString'), /unknown OS/);
	assert.throws(() => api.navBinding('linux', 'toString', 'KeyK'), /unknown layer toString/);
	assert.throws(() => api.navBinding('linux', 'nav', 5), /KeyboardEvent.code is required/);
	assert.equal(api.navBinding('linux', 'nav', 'toString'), null);
	assert.throws(() => api.navAction('toString'), /unknown action toString/);
	assert.throws(() => api.createNavLayer(), /unknown OS undefined/);
	assert.throws(() => api.createNavLayer({ os: 'linux', layer: 'fn' }), /unknown layer fn/);
});

async function altered(t, edit) {
	const exports = await generated('keyboard-web', 'nav_layers.js');
	edit(exports.NAV_LAYERS);
	return loadWithData(t, {
		feature: 'keyboard-web',
		files: ['nav_layer.js', 'freeze.js'],
		data: 'nav_layers.js',
		exports
	});
}

test('each editing key is applied by the page, a silent key is not sent', async (t) => {
	const keys = 'ArrowUp ArrowDown ArrowLeft ArrowRight Home End PageUp PageDown ';
	const editing = `${keys}Backspace Delete Enter Tab`.split(' ');
	const binding = (kind, chords) => ({ canonical: kind, kind, chords, action: null });
	const api = await altered(t, (data) => {
		for (const key of editing) data.layers.linux.nav[key] = binding('keystroke', [{ key }]);
		data.layers.linux.nav.mixed = binding('keystroke', [{ key: 'End' }, { key: 'F2' }]);
		data.layers.linux.nav.silent = binding('none', []);
	});
	const layer = api.createNavLayer({ os: 'linux', layer: 'nav' });
	layer.enter();
	for (const key of editing) assert.equal(layer.press(key).emulation, 'text', key);
	assert.equal(layer.press('mixed').emulation, 'announce');
	layer.press('Digit4');
	const silent = layer.press('silent');
	assert.deepEqual([silent.emulation, [...silent.chords]], ['none', []]);
	assert.equal(layer.count, 4);
});

test('the module refuses a vocabulary without its text groups', async (t) => {
	await assert.rejects(
		altered(t, (data) => (data.groups = data.groups.filter((group) => group !== 'editing'))),
		/undeclared group editing/
	);
});
