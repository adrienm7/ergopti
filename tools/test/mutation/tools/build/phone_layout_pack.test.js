// tools/test/mutation/tools/build/phone_layout_pack.test.js

/**
 * ==============================================================================
 * MODULE: Packed Layouts Of The Phones Tests
 * DESCRIPTION:
 * Writes layouts with layout-pack.mjs ({ergoptia.android}/tools) and reads them back:
 * the very signs Layout.carried() of Java splits, and the same layout on the other
 * side, which is the one the iOS keyboard gets.
 *
 * ROOT CAUSE ENCODED:
 * No phone checks this text. A sign out of place moves every letter after it, and a
 * dead key read wrong types another accent.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';

const TOOL = repoPaths.abs('ergoptia.android', 'tools', 'layout-pack.mjs');
const { DEAD, readLayout, writeLayout } = await import(pathToFileURL(TOOL).href);

const LAYOUT = {
	name: 'One',
	language: 'fr',
	rows: { KeyA: ['a', 'A', null, `${DEAD}circ`], KeyB: ['b', null, null, null] },
	dead: { circ: { a: 'â', e: 'ê', ' ': '^' }, tilde: { n: 'ñ' } }
};

test('the parts, the keys and the values are held apart by the signs Java reads', () => {
	assert.equal(
		writeLayout(LAYOUT),
		[
			...['One', 'fr'],
			'KeyA\u001fa\u001fA\u001f\u001c\u001f\u0001circ\u001eKeyB\u001fb\u001f\u001c\u001f\u001c\u001f\u001c',
			'circ\u001fa\u001fâ\u001fe\u001fê\u001f \u001f^\u001etilde\u001fn\u001fñ'
		].join('\u001d')
	);
});

test('a layout is the same once read, its dead keys and its shape included', () => {
	assert.deepEqual(readLayout(writeLayout(LAYOUT)), LAYOUT);
	const ansi = { ...LAYOUT, ansi: true };
	assert.deepEqual(readLayout(writeLayout(ansi)), ansi);
	assert.ok(writeLayout(ansi).endsWith('\u001dansi'));
	const bare = { name: 'Bare', language: '', rows: {}, dead: {} };
	assert.deepEqual(readLayout(writeLayout(bare)), bare);
});

test('a key with fewer levels has four, and a space is a value like another', () => {
	const short = { ...LAYOUT, rows: { Space: [' '] } };
	assert.deepEqual(readLayout(writeLayout(short)).rows, { Space: [' ', null, null, null] });
});

test('a text with other parts than those of a layout is refused by its name', () => {
	const whole = writeLayout(LAYOUT);
	const cut = whole.split('\u001d').slice(0, 3).join('\u001d');
	for (const text of [
		cut,
		`${whole}\u001diso`,
		`${whole}\u001d`,
		`${whole}\u001dansi\u001dansi`,
		`${whole}\u001diso\u001dansi`
	])
		assert.throws(() => readLayout(text), { message: 'One: these are not the parts of a layout' });
});
