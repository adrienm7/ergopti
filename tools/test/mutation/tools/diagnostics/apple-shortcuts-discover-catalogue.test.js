// tools/test/mutation/tools/diagnostics/apple-shortcuts-discover-catalogue.test.js

/**
 * ==============================================================================
 * MODULE: Shortcuts Discovery Probe Catalogue Tests
 * DESCRIPTION:
 * What the probe answers about the native catalogue: an observed list only when
 * every row is sound and the census held, otherwise a refusal naming its stage.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { ADMITTED, load, shortcut } from './lib/apple-shortcuts-bridge.js';

const CHECKPOINTS = ['ASCP:1\n', 'ASCP:2\n', 'ASCP:3\n', 'ASCP:4\n'];
const refused = (stage, reason = 'native_refused', status = 'refused') => ({
	version: 1,
	status,
	stage,
	reason
});

/** Runs the admitted probe; `censuses` are the successive native answers. */
function run(censuses, options = {}) {
	const loaded = load({
		census: (turn) => censuses[Math.min(turn, censuses.length - 1)],
		...options
	});
	const raw = loaded.context.run(ADMITTED);
	return { value: JSON.parse(raw), raw, seen: loaded.seen };
}
const thrower = (error) => () => {
	throw error;
};

test('a sound catalogue is observed, row by row, between four checkpoints', () => {
	const result = run([[shortcut('a', '日本\n', true), shortcut('b', '', false)]]);
	assert.deepEqual(result.value, {
		version: 1,
		status: 'observed',
		choices: [
			{ id: 'a', name: '日本\n', accepts_input: true },
			{ id: 'b', name: '', accepts_input: false }
		],
		truncated: false
	});
	assert.deepEqual(result.seen.markers, CHECKPOINTS);
	assert.deepEqual(result.seen.applications, ['com.apple.shortcuts.events']);
	assert.equal(result.seen.censuses, 2);
});

test('a catalogue that is not an array is refused before any row', () => {
	const result = run([{ length: 0 }]);
	assert.deepEqual(result.value, refused(1));
	assert.deepEqual(result.seen.markers, CHECKPOINTS.slice(0, 2));
});

test('a row holds a bounded unique identifier, a name without NUL and a boolean', () => {
	for (const row of [
		shortcut(''),
		shortcut('a'.repeat(257)),
		shortcut(['abc']),
		shortcut('a', ['abc']),
		shortcut('a', 'n\u0000'),
		shortcut('a\u0000'),
		shortcut('a', 'n', 'false')
	])
		assert.deepEqual(run([[row]]).value, refused(2));
	for (const id of ['a', 'a'.repeat(256), 'constructor', '__proto__'])
		assert.equal(run([[shortcut(id)]]).value.status, 'observed', id);
	for (const id of ['a', '__proto__'])
		assert.deepEqual(run([[shortcut(id), shortcut(id)]]).value, refused(2), id);
});

test('a name is refused over 4096 encoded bytes or when it cannot be encoded', () => {
	assert.equal(run([[shortcut('a', 'x'.repeat(4096))]]).value.status, 'observed');
	assert.deepEqual(run([[shortcut('a', 'x'.repeat(4097))]]).value, refused(3));
	assert.deepEqual(run([[shortcut('a')]], { encode: () => null }).value, refused(3));
});

test('an exception states the stage it interrupted', () => {
	const broken = { id: thrower(new Error('PRIVATE')) };
	const cases = [
		[1, [], { census: thrower(new Error('PRIVATE')) }],
		[2, [[shortcut('a'), broken]]],
		[3, [[shortcut('a')]], { encode: thrower(new Error('PRIVATE')) }],
		[4, [[], null], { census: (turn) => (turn ? thrower(new Error('PRIVATE'))() : []) }],
		[5, [[]], { encode: thrower(new Error('PRIVATE')) }]
	];
	for (const [stage, censuses, options] of cases) {
		const result = run(censuses, options);
		assert.deepEqual(result.value, refused(stage), `stage ${stage}`);
		assert.equal(result.raw.includes('PRIVATE'), false);
	}
});

test('only the exact native code -1743 is reported as an Automation refusal', () => {
	const answer = (error) => run([], { census: thrower(error) }).value;
	assert.deepEqual(answer({ errorNumber: -1743 }), refused(1, 'automation_permission_refused'));
	for (const error of [{ errorNumber: -1744 }, { errorNumber: 1743 }, {}, null, undefined, 0])
		assert.deepEqual(answer(error), refused(1), JSON.stringify(error));
});

test('a census that changed or stopped being an array is stale', () => {
	for (const after of [[], [shortcut('a'), shortcut('b')], { length: 1 }]) {
		const result = run([[shortcut('a')], after]);
		assert.deepEqual(result.value, refused(4, 'native_refused', 'stale'));
		assert.deepEqual(result.seen.markers, CHECKPOINTS);
	}
});

test('only the first 64 rows are read and the rest is announced', () => {
	const many = Array.from({ length: 64 }, (_, index) => shortcut(`id${index}`));
	const whole = run([many]).value;
	assert.equal(whole.choices.length, 64);
	assert.equal(whole.truncated, false);
	const unread = { id: thrower(new Error('read past the bound')) };
	const capped = run([[...many, unread]]).value;
	assert.equal(capped.status, 'observed');
	assert.equal(capped.choices.length, 64);
	assert.equal(capped.truncated, true);
});

test('a packet of 65536 bytes is returned and one byte more is refused', () => {
	const rows = (last) =>
		Array.from({ length: 17 }, (_, index) =>
			shortcut(`id${index}`, 'x'.repeat(index < 16 ? 3800 : last))
		);
	const room = 65536 - Buffer.byteLength(run([rows(0)]).raw);
	assert.ok(room > 0 && room < 4096, String(room));
	assert.equal(Buffer.byteLength(run([rows(room)]).raw), 65536);
	assert.deepEqual(run([rows(room + 1)]).value, refused(5));
});
