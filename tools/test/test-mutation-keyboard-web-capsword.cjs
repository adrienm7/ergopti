// tools/test/test-mutation-keyboard-web-capsword.cjs

/**
 * ==============================================================================
 * MODULE: Browser CapsWord Rules
 * DESCRIPTION:
 * What ends the CapsWord of the site's emulator: each refused setting with its
 * reason, each kind of key, delimiter, delay and pointer event, and the load
 * guards that hold the browser's event names to the shared data.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { load, generated, loadWithData } = require('./lib/mutation-web-load.cjs');

const api = () => load('keyboard-web', 'caps_word.js');

const refused = (reason) => ({ ok: false, reason });

async function settings(over = {}) {
	const caps = await api();
	return { ...structuredClone(caps.CAPS_WORD_DEFAULTS), ...over };
}

async function policyOf(over) {
	const caps = await api();
	const result = caps.compilePolicy(await settings(over));
	assert.equal(result.ok, true, result.reason);
	return result.policy;
}

test('the delay accepts 0 to an hour and refuses what rounds to nothing', async () => {
	const caps = await api();
	for (const value of [0, 0.0005, 1, 3600])
		assert.deepEqual(caps.validateIdleTimeout(value), { ok: true }, String(value));
	for (const value of [-1, 3600.5, 0.0004, NaN, Infinity, '5', null])
		assert.deepEqual(
			caps.validateIdleTimeout(value),
			refused('invalid_idle_timeout'),
			String(value)
		);
	assert.equal(caps.idleDelayMs(await policyOf({ idle_timeout_seconds: 0.0005 })), 1);
	assert.equal(caps.idleDelayMs(await policyOf({ idle_timeout_seconds: 1.2344 })), 1234);
	assert.equal(caps.idleDelayMs(await policyOf({ idle_timeout_seconds: 0 })), null);
});

test('a delimiter list is refused by the reason that fits', async () => {
	const caps = await api();
	assert.deepEqual(caps.validateTerminators('space'), refused('invalid_terminators'));
	assert.deepEqual(caps.validateTerminators(['nope']), refused('unknown_terminator'));
	assert.deepEqual(caps.validateTerminators(['tab', 'tab']), refused('duplicate_terminator'));
	assert.deepEqual(caps.validateTerminators([]), { ok: true });
	assert.equal(caps.isTerminatorKey('comma'), true);
	assert.equal(caps.isTerminatorKey(7), false);
});

test('every refused setting names what is wrong', async () => {
	const caps = await api();
	const good = await settings();
	const reasonOf = (over, kinds) => caps.compilePolicy({ ...good, ...over }, kinds);
	assert.deepEqual(caps.compilePolicy(5), refused('invalid_settings'));
	assert.deepEqual(caps.compilePolicy(null), refused('invalid_settings'));
	assert.deepEqual(reasonOf({}, 'gesture'), refused('invalid_pointer_kinds'));
	assert.deepEqual(reasonOf({}, []), refused('invalid_pointer_kinds'));
	assert.deepEqual(reasonOf({ idle_timeout_seconds: -1 }), refused('invalid_idle_timeout'));
	assert.deepEqual(reasonOf({ terminators: ['nope'] }), refused('unknown_terminator'));
	assert.deepEqual(reasonOf({ pointer: null }), refused('invalid_pointer'));
	assert.deepEqual(reasonOf({ pointer: 'all' }), refused('invalid_pointer'));
	assert.deepEqual(
		reasonOf({ pointer: { ...good.pointer, gesture: 1 } }),
		refused('invalid_pointer')
	);
	assert.deepEqual(
		reasonOf({ pointer: { ...good.pointer, stylus: true } }),
		refused('unknown_pointer_kind')
	);
	for (const kinds of [[''], [3], ['gesture', 'gesture']])
		assert.deepEqual(
			reasonOf({ pointer: { '': true, 3: true, gesture: true } }, kinds),
			refused('invalid_pointer_kinds'),
			JSON.stringify(kinds)
		);
	for (const keyKinds of [null, 'all', Object.assign([], good.key_kinds), { shortcut: true }])
		assert.deepEqual(reasonOf({ key_kinds: keyKinds }), refused('invalid_key_kinds'));
	assert.deepEqual(
		reasonOf({ key_kinds: { ...good.key_kinds, extra: true } }),
		refused('unknown_key_kind')
	);
});

test('the shared defaults cannot be edited by a page', async () => {
	const caps = await api();
	const { CAPS_WORD_DEFAULTS: defaults } = caps;
	for (const value of [defaults, defaults.terminators, defaults.pointer, defaults.key_kinds])
		assert.ok(Object.isFrozen(value));
	assert.ok(Object.isFrozen(caps.POINTER_KINDS));
	assert.ok(Object.isFrozen(caps.KEY_KINDS));
});

test('every query refuses a policy it did not compile', async () => {
	const caps = await api();
	const forged = { idleMs: 1 };
	const queries = [
		() => caps.requirePolicy(forged),
		() => caps.endsOnText(forged, '.'),
		() => caps.endsOnKey(forged, 'tab'),
		() => caps.endsOnChord(forged, []),
		() => caps.endsOnKeystroke(forged, 'up', []),
		() => caps.endsOnPointer(forged, 'gesture'),
		() => caps.idleDelayMs(forged),
		() => caps.idleExpired(forged, 0, 1)
	];
	for (const query of queries) assert.throws(query, /compiled policy/);
});

test('typed text ends CapsWord on a checked delimiter only', async () => {
	const caps = await api();
	const policy = await policyOf({ terminators: ['period', 'enter'] });
	for (const text of ['.', ' .', '\n', '\r']) assert.equal(caps.endsOnText(policy, text), true);
	for (const text of ['', ',', 'abc', ['.'], 5, undefined])
		assert.equal(caps.endsOnText(policy, text), false, String(text));
	assert.equal(caps.endsOnKey(policy, 'enter'), true);
	assert.equal(caps.endsOnKey(policy, 'tab'), false);
	assert.throws(() => caps.endsOnKey(policy, 'up'), /unknown delimiter key up/);
});

test('each kind of key follows its own box', async () => {
	const caps = await api();
	const only = async (kind) => {
		const boxes = Object.fromEntries(caps.KEY_KINDS.map((name) => [name, name === kind]));
		return policyOf({ key_kinds: boxes, terminators: [] });
	};
	const cases = [
		['deletion', 'backspace', []],
		['deletion', 'delete', ['ctrl']],
		['navigation', 'up', []],
		['navigation', 'page_down', ['shift']],
		['other_key', 'escape', ['altgr']],
		['shortcut', 'up', ['ctrl']],
		['shortcut', 'escape', ['alt']],
		['shortcut', 'tab', ['meta']]
	];
	for (const [kind, key, mods] of cases) {
		assert.equal(caps.endsOnKeystroke(await only(kind), key, mods), true, `${key} ${mods}`);
		const off = await policyOf({
			key_kinds: Object.fromEntries(caps.KEY_KINDS.map((name) => [name, name !== kind])),
			terminators: []
		});
		assert.equal(caps.endsOnKeystroke(off, key, mods), false, `${key} ${mods} unchecked`);
	}
	const all = await policyOf({
		key_kinds: Object.fromEntries(caps.KEY_KINDS.map((name) => [name, true]))
	});
	for (const key of ['shift', 'ctrl', 'alt', 'meta', 'altgr', 'caps_lock'])
		assert.equal(caps.endsOnKeystroke(all, key, ['ctrl']), false, key);
	assert.equal(caps.endsOnChord(all, ['ctrl', 'shift']), true);
	assert.equal(caps.endsOnChord(all, ['shift', 'altgr']), false);
	assert.equal(caps.endsOnChord(await only('deletion'), ['ctrl']), false);
	const noDelimiter = await policyOf({ terminators: [] });
	assert.equal(caps.endsOnKeystroke(noDelimiter, 'tab', []), false, 'its own box, not other_key');
	assert.throws(() => caps.endsOnKeystroke(all, '', []), /named key/);
	assert.throws(() => caps.endsOnKeystroke(all, 4, []), /named key/);
	assert.throws(() => caps.endsOnChord(all, 'ctrl'), /held modifiers are required/);
	assert.throws(() => caps.endsOnChord(all, ['hyper']), /unknown modifier hyper/);
});

test('the delay ends CapsWord at exactly its length', async () => {
	const caps = await api();
	const policy = await policyOf({ idle_timeout_seconds: 2 });
	assert.equal(caps.idleExpired(policy, 100, 2099), false);
	assert.equal(caps.idleExpired(policy, 100, 2100), true);
	assert.throws(() => caps.idleExpired(policy, '0', 1), /two clock readings/);
	assert.throws(() => caps.idleExpired(policy, 0), /two clock readings/);
	const never = await policyOf({ idle_timeout_seconds: 0 });
	assert.equal(caps.idleExpired(never, 0, 1e12), false);
});

test('the menu checks and unchecks delimiters in catalogue order', async () => {
	const caps = await api();
	assert.deepEqual(caps.withTerminator(['period', 'space'], 'tab', true), {
		ok: true,
		list: ['space', 'tab', 'period']
	});
	assert.deepEqual(caps.withTerminator(['space', 'tab'], 'space', false), {
		ok: true,
		list: ['tab']
	});
	assert.deepEqual(caps.withTerminator(['x'], 'tab', true), refused('unknown_terminator'));
	assert.deepEqual(caps.withTerminator([], 'x', true), refused('unknown_terminator'));
	assert.deepEqual(caps.withTerminator([], 'tab', 'yes'), refused('invalid_state'));
	const rows = caps.terminatorRows();
	assert.deepEqual(rows[0], { key: 'space', labelKey: 'terminators.label_space' });
	assert.ok(rows.some((row) => row.separator === true));
});

test('each browser key CapsWord listens to has its neutral name', async () => {
	const caps = await api();
	const named =
		'Escape=escape Delete=delete ArrowUp=up ArrowDown=down ArrowLeft=left ' +
		'ArrowRight=right Home=home End=end PageUp=page_up PageDown=page_down Tab=tab ' +
		'Enter=enter Backspace=backspace CapsLock=caps_lock F1=f1 F12=f12';
	for (const pair of named.split(' ')) {
		const [key, name] = pair.split('=');
		assert.equal(caps.capsWordKeyName(key), name, key);
	}
	assert.equal(caps.CAPS_LOCK_KEY, 'caps_lock');
	for (const key of ['a', 'F13', 'F0', 'Shift', 'toString'])
		assert.equal(caps.capsWordKeyName(key), null, key);
});

test('each pointer event has its declared kind', async () => {
	const caps = await api();
	const kindOf = caps.pointerKindOfEvent;
	const buttons = ['left_click', 'middle_click', 'right_click', 'other_buttons', 'other_buttons'];
	for (const [button, kind] of buttons.entries()) {
		assert.equal(kindOf({ type: 'pointerdown', button }), kind);
		assert.equal(kindOf({ type: 'mousedown', button, pointerType: 'pen' }), kind);
	}
	for (const type of ['gesturestart', 'gesturechange', 'touchstart'])
		assert.equal(kindOf({ type }), 'gesture', type);
	for (const type of ['pointermove', 'wheel'])
		assert.equal(kindOf({ type, pointerType: 'mouse' }), 'pointer_motion', type);
	for (const type of ['pointerdown', 'pointermove'])
		assert.equal(kindOf({ type, pointerType: 'touch', button: 0 }), 'gesture', type);
	assert.equal(kindOf({ type: 'wheel', pointerType: 'touch' }), 'pointer_motion');
	for (const type of ['pointerup', 'pointerleave', 'mouseup'])
		assert.equal(kindOf({ type, pointerType: 'touch', button: 0 }), null, type);
	for (const event of [null, undefined, 'wheel', {}, { type: 4 }])
		assert.throws(() => kindOf(event), /needs its type/, String(event));
	assert.throws(() => kindOf({ type: 'mousedown' }), /needs its button/);
	assert.throws(() => kindOf({ type: 'pointerdown', button: 0.5 }), /needs its button/);
});

test('an undeclared pointer kind is an error, not « no »', async () => {
	const caps = await api();
	const policy = await policyOf();
	assert.throws(() => caps.endsOnPointer(policy, 'stylus'), /undeclared pointer kind stylus/);
});

test('capitals keep a letter whose capital is several characters', async () => {
	const caps = await api();
	assert.equal(caps.capsWordText('aßé1 𝕩'), 'AßÉ1 𝕩');
	assert.equal(caps.capsWordText(''), '');
	assert.throws(() => caps.capsWordText(3), /text must be a string/);
});

test('the module refuses data its browser names do not cover', async (t) => {
	const real = await generated('keyboard-web', 'keyboard_data.js');
	const broken = (edit) => {
		const exports = structuredClone(real);
		edit(exports.CAPS_WORD);
		return loadWithData(t, {
			feature: 'keyboard-web',
			files: ['caps_word.js', 'freeze.js'],
			data: 'keyboard_data.js',
			exports
		});
	};
	await assert.rejects(
		broken((caps) => (caps.pointer_kinds = caps.pointer_kinds.slice(1))),
		/undeclared pointer kind gesture/
	);
	await assert.rejects(
		broken((caps) => caps.pointer_kinds.push('stylus')),
		/no browser event maps to stylus/
	);
	await assert.rejects(
		broken((caps) => caps.deletion_keys.push('erase')),
		/no browser key maps to erase/
	);
	await assert.rejects(
		broken((caps) => caps.navigation_keys.push('jump')),
		/no browser key maps to jump/
	);
});
