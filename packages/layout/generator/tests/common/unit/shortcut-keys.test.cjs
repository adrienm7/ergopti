// packages/layout/generator/tests/common/unit/shortcut-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Shortcut Keys Tests
 * DESCRIPTION:
 * Hand-worked virtual-key exchanges: mutual, one-way, chained, refused, and the
 * pairs read from a layout source.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	exchangeVirtualKeys,
	shortcutPairs
} = require('../../../src/common/kbd-dll/shortcut-keys.cjs');

// Four keys in row order; a key's virtual key is its own capital letter.
const KEYS = [
	{ code: 'q', vk: 'Q' },
	{ code: 'w', vk: 'W' },
	{ code: 'e', vk: 'E' },
	{ code: 'r', vk: 'R' }
];
const pair = (key, shortcut_key) => ({ key, shortcut_key });
const exchange = (...pairs) => {
	const result = exchangeVirtualKeys(KEYS, pairs);
	return { ...result, vks: Object.fromEntries(result.vks) };
};
const UNMOVED = { q: 'Q', w: 'W', e: 'E', r: 'R' };

test('without a pair every key keeps its virtual key', () => {
	assert.deepEqual(exchange(), { vks: UNMOVED, carried: [], displaced: [], refused: [] });
});

test('two keys naming each other exchange exactly', () => {
	assert.deepEqual(exchange(pair('q', 'w'), pair('w', 'q')), {
		vks: { q: 'W', w: 'Q', e: 'E', r: 'R' },
		carried: [
			{ key: 'q', shortcut_key: 'w', vk: 'W' },
			{ key: 'w', shortcut_key: 'q', vk: 'Q' }
		],
		displaced: [],
		refused: []
	});
});

test('a one-way pair moves the named key to the freed virtual key', () => {
	assert.deepEqual(exchange(pair('q', 'w')), {
		vks: { q: 'W', w: 'Q', e: 'E', r: 'R' },
		carried: [{ key: 'q', shortcut_key: 'w', vk: 'W' }],
		displaced: [{ key: 'w', vk: 'Q', by: 'q' }],
		refused: []
	});
});

test('a displaced key takes the virtual key its claimer frees, not one a key above keeps', () => {
	const result = exchange(pair('e', 'w'));
	assert.deepEqual(result.vks, { q: 'Q', w: 'E', e: 'W', r: 'R' });
	assert.deepEqual(result.displaced, [{ key: 'w', vk: 'E', by: 'e' }]);
});

test('a chain displaces only its last key, to the key freed at its head', () => {
	const result = exchange(pair('q', 'w'), pair('w', 'e'));
	assert.deepEqual(result.vks, { q: 'W', w: 'E', e: 'Q', r: 'R' });
	assert.deepEqual(result.displaced, [{ key: 'e', vk: 'Q', by: 'w' }]);
});

test('displaced keys take the freed virtual keys in row order, not pair order', () => {
	const result = exchange(pair('r', 'w'), pair('e', 'q'));
	assert.deepEqual(result.vks, { q: 'E', w: 'R', e: 'Q', r: 'W' });
	assert.deepEqual(result.displaced, [
		{ key: 'q', vk: 'E', by: 'e' },
		{ key: 'w', vk: 'R', by: 'r' }
	]);
});

test('a key naming itself changes nothing', () => {
	const result = exchange(pair('q', 'q'));
	assert.deepEqual(result.vks, UNMOVED);
	assert.deepEqual(result.carried, [{ key: 'q', shortcut_key: 'q', vk: 'Q' }]);
	assert.deepEqual(result.displaced, []);
});

test('a pair with a side that types no character is refused and left alone', () => {
	const unknownKey = pair('space', 'q');
	const unknownTarget = pair('w', 'space');
	assert.deepEqual(exchange(unknownKey, unknownTarget), {
		vks: UNMOVED,
		carried: [],
		displaced: [],
		refused: [
			{ key: 'space', shortcut_key: 'q', reason: 'shortcut_key_not_a_character_key' },
			{ key: 'w', shortcut_key: 'space', reason: 'shortcut_key_not_a_character_key' }
		]
	});
	assert.deepEqual(unknownKey, pair('space', 'q'));
});

test('a named key already taken by an earlier pair is refused', () => {
	const second = pair('w', 'e');
	const result = exchange(pair('q', 'e'), second);
	assert.deepEqual(result.vks, { q: 'E', w: 'W', e: 'Q', r: 'R' });
	assert.deepEqual(result.carried, [{ key: 'q', shortcut_key: 'e', vk: 'E' }]);
	assert.deepEqual(result.refused, [
		{ key: 'w', shortcut_key: 'e', reason: 'shortcut_key_virtual_key_taken' }
	]);
	assert.deepEqual(second, pair('w', 'e'));
});

test('a character key listed twice is rejected', () => {
	const keys = [...KEYS, { code: 'q', vk: 'Z' }];
	assert.throws(() => exchangeVirtualKeys(keys, []), /^Error: a character key is listed twice$/);
});

test('two character keys sharing a virtual key are rejected', () => {
	const keys = [...KEYS, { code: 't', vk: 'Q' }];
	assert.throws(
		() => exchangeVirtualKeys(keys, []),
		/^Error: two character keys share a virtual key$/
	);
});

test('the pairs of a source are its keys naming a shortcut key, in key order', () => {
	const source = {
		keys: {
			KeyZ: { shortcut_key: 'KeyQ' },
			KeyA: { caps_lock: true },
			KeyB: { shortcut_key: 7 },
			KeyC: { shortcut_key: 'KeyV' }
		}
	};
	assert.deepEqual(shortcutPairs(source), [pair('KeyZ', 'KeyQ'), pair('KeyC', 'KeyV')]);
});

test('a source without key fields has no pair', () => {
	assert.deepEqual(shortcutPairs({}), []);
});
