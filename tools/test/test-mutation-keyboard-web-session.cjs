// tools/test/test-mutation-keyboard-web-session.cjs

/**
 * ==============================================================================
 * MODULE: Browser CapsWord Session and Magic Key
 * DESCRIPTION:
 * One running CapsWord of the site's emulator, ended by each thing that ends
 * it, then the repeat of the magic key and the magic key of a layout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { load } = require('./lib/mutation-web-load.cjs');

const session = () => load('keyboard-web', 'caps_word_session.js');
const rules = () => load('keyboard-web', 'caps_word.js');
const repeat = () => load('keyboard-web', 'repeat_key.js');

const STILL_ON = { ended: false, reason: null };
const ended = (reason) => ({ ended: true, reason });

async function started(over = {}, at = 1000) {
	const caps = await rules();
	const { createCapsWord } = await session();
	const values = { ...structuredClone(caps.CAPS_WORD_DEFAULTS), ...over };
	const word = createCapsWord(caps.compilePolicy(values).policy);
	word.activate(at);
	return word;
}

test('the reasons a session ends with are stable', async () => {
	const { CAPS_WORD_END } = await session();
	assert.ok(Object.isFrozen(CAPS_WORD_END));
	assert.deepEqual(
		Object.values(CAPS_WORD_END).join(' '),
		['switched_off idle_timeout delimiter delimiter_key key caps_lock pointer'][0]
	);
});

test('text is typed in capitals until a delimiter, typed as it is', async () => {
	const word = await started();
	assert.deepEqual(word.typeText('ab', 1001), { text: 'AB', ...STILL_ON });
	assert.deepEqual(word.typeText('.', 1002), { text: '.', ...ended('delimiter') });
	assert.equal(word.active, false);
	assert.deepEqual(word.typeText('cd', 1003), { text: 'cd', ...STILL_ON });
	assert.throws(() => word.typeText(null, 1004), /text must be a string/);
});

test('a key ends the session with its own reason', async () => {
	const cases = [
		[['caps_lock'], 'caps_lock'],
		[['tab'], 'delimiter_key'],
		[['left'], 'key'],
		[['escape', ['ctrl']], 'key']
	];
	for (const [[name, mods], reason] of cases) {
		const word = await started();
		assert.deepEqual(word.pressKey(name, 1001, mods), ended(reason), name);
		assert.equal(word.active, false);
		assert.deepEqual(word.pressKey(name, 1002, mods), STILL_ON);
	}
	const word = await started();
	assert.deepEqual(word.pressKey('backspace', 1001), STILL_ON);
	assert.equal(word.active, true);
});

test('a key without a name is refused, on or off', async () => {
	const word = await started();
	for (const name of ['', undefined, 3])
		assert.throws(() => word.pressKey(name, 1001), /key name required/);
	word.deactivate();
	assert.throws(() => word.pressKey('', 1002), /key name required/);
});

test('the delay is checked before the keystroke that follows it', async () => {
	const over = { idle_timeout_seconds: 1 };
	const typed = await started(over);
	assert.deepEqual(typed.typeText('a', 2000), { text: 'a', ...ended('idle_timeout') });
	const pressed = await started(over);
	assert.deepEqual(pressed.pressKey('backspace', 2000), ended('idle_timeout'));
	const kept = await started(over);
	assert.equal(kept.deadline(), 2000);
	kept.typeText('a', 1999);
	assert.equal(kept.deadline(), 2999);
	assert.deepEqual(kept.tick(2998), STILL_ON);
	assert.deepEqual(kept.tick(2999), ended('idle_timeout'));
	assert.equal(kept.deadline(), null);
	assert.deepEqual(kept.tick(9999), STILL_ON);
	const forever = await started({ idle_timeout_seconds: 0 });
	assert.equal(forever.deadline(), null);
	assert.deepEqual(forever.tick(1e12), STILL_ON);
});

test('a pointer event ends the session only when its box is checked', async () => {
	const caps = await rules();
	const off = { ...caps.CAPS_WORD_DEFAULTS.pointer, pointer_motion: false };
	const word = await started({ pointer: off });
	assert.deepEqual(word.pointer(null), STILL_ON);
	assert.deepEqual(word.pointer('pointer_motion'), STILL_ON);
	assert.deepEqual(word.pointer('left_click'), ended('pointer'));
	assert.deepEqual(word.pointer('left_click'), STILL_ON);
});

test('switching on and off, and new settings for a running session', async () => {
	const word = await started();
	assert.throws(() => word.activate(1001), /already active/);
	assert.equal(word.toggle(1002), false);
	assert.deepEqual(word.deactivate(), STILL_ON);
	assert.equal(word.toggle(1003), true);
	assert.deepEqual(word.deactivate(), ended('switched_off'));
	word.activate(1004);
	assert.deepEqual(word.deactivate('menu'), ended('menu'));
	word.activate(1005);
	const caps = await rules();
	const values = { ...structuredClone(caps.CAPS_WORD_DEFAULTS), terminators: [] };
	word.setPolicy(caps.compilePolicy(values).policy);
	assert.equal(word.typeText('.', 1006).ended, false);
	assert.throws(() => word.setPolicy({}), /compiled policy/);
	const { createCapsWord } = await session();
	assert.throws(() => createCapsWord({}), /compiled policy/);
});

test('every timed call needs a finite clock reading', async () => {
	const word = await started();
	for (const clock of [undefined, NaN, '1001']) {
		assert.throws(() => word.tick(clock), /clock reading/);
		assert.throws(() => word.typeText('a', clock), /clock reading/);
	}
	word.deactivate();
	assert.throws(() => word.activate(Infinity), /clock reading/);
	assert.throws(() => word.tick(), /clock reading/);
});

test('the magic key doubles a letter in the middle of a word only', async () => {
	const api = await repeat();
	const delimiterChars = new Set(['-', ' ']);
	const run = (buffer, magic = '★', extra = {}) =>
		api.repeatKey(buffer, magic, { delimiterChars, ...extra });
	const doubled = (replacement) => ({ fires: true, replacement, backspaceCount: 1 });
	assert.deepEqual(run('po★'), doubled('o'));
	assert.ok(Object.isFrozen(run('po★')));
	assert.deepEqual(run('po;;', ';;'), doubled('o'));
	for (const buffer of ['poa', 'c★', '★', 'po★★', 'po-★', '-o★', ' o★', 'p1 ★'])
		assert.deepEqual(run(buffer), { fires: false }, buffer);
	assert.deepEqual(run('po★', '★', { startIsWordBoundary: false }), { fires: false });
	assert.deepEqual(run('apo★', '★', { startIsWordBoundary: false }), doubled('o'));
});

test('a second magic key is no repeat, even when it is a letter', async () => {
	const api = await repeat();
	assert.deepEqual(api.repeatKey('ajj', 'j', { delimiterChars: new Set() }), { fires: false });
});

test('the layout that types gives the magic key its character', async () => {
	const api = await repeat();
	const typing = (base) => api.layoutMagicKey((code) => base[code] ?? null);
	assert.equal(typing({ KeyQ: 'a', KeyW: 'z', KeyA: 'q' }), 'ù');
	assert.equal(typing({ KeyQ: 'q', KeyW: 'w', KeyY: 'y', KeyA: 'a' }), ';');
	assert.equal(typing({ KeyQ: 'a', KeyW: 'z', KeyA: 'a' }), '★');
});

test('a malformed repeat call is refused', async () => {
	const api = await repeat();
	const options = { delimiterChars: new Set() };
	assert.throws(() => api.repeatKey(5, '★', options), /buffer must be a string/);
	for (const magic of ['', 4])
		assert.throws(() => api.repeatKey('po★', magic, options), /magic key must be/);
	for (const bad of [undefined, {}, { delimiterChars: ['-'] }])
		assert.throws(() => api.repeatKey('po★', '★', bad), /delimiterChars/);
	assert.throws(
		() => api.repeatKey('po★', '★', { ...options, startIsWordBoundary: 1 }),
		/must be a boolean/
	);
	assert.throws(() => api.defaultDelimiterChars(''), /magic key must be/);
	assert.throws(() => api.layoutMagicKey('KeyQ'), /layout probe is missing/);
});

test('the default delimiters hold the magic key in effect', async () => {
	const api = await repeat();
	const chars = api.defaultDelimiterChars('ù');
	for (const char of ['ù', ' ', '\t', '\r', '\n', ',', '.']) assert.ok(chars.has(char), char);
	for (const char of ['★', '-', ')']) assert.ok(!chars.has(char), char);
});

test('the manifest values of the magic key', async () => {
	const api = await repeat();
	assert.equal(api.MAGIC_KEY_MARKER, '★');
	assert.equal(api.DEFAULT_MAGIC_KEY, '★');
	assert.deepEqual(api.REPEAT_KEY_ENABLED, { default: false, recommended: true });
	assert.ok(Object.isFrozen(api.REPEAT_KEY_ENABLED));
});

test('only plain data is frozen', async () => {
	const { deepFreeze } = await load('keyboard-web', 'freeze.js');
	const action = () => {};
	const value = deepFreeze({ list: [{ name: 'a' }], action, none: null });
	assert.ok(Object.isFrozen(value.list[0]));
	assert.ok(!Object.isFrozen(action));
	assert.equal(deepFreeze(null), null);
	assert.equal(deepFreeze('a'), 'a');
});
