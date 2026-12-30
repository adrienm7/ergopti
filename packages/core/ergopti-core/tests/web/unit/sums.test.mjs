// packages/core/ergopti-core/tests/web/unit/sums.test.mjs

/**
 * ==============================================================================
 * MODULE: WebAssembly Adapter of the Shared Core Tests
 * DESCRIPTION:
 * What the web adapter gives the core and what it makes of each answer, over a
 * core written here that speaks the same C interface: the real one is compiled by
 * run-bindings.sh, which needs a Rust target no ordinary check has.
 *
 * ROOT CAUSE ENCODED:
 * The adapter passes places in a memory the core owns. A text cut short, or an
 * error read as a length, would show a visitor a wrong sum and no error.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { openSums } from '../../../src/web/index.mjs';

const MODULE = new Uint8Array([0]);
const ABI_VERSION = 1;
/** The bytes the adapter asks for, by the order it asks for them: the text, then the result. */
const PLACES = [16, 8192];
const LONGEST = 4096;

/**
 * Opens the adapter over a core that answers as told.
 * @param {import('node:test').TestContext} t The test.
 * @param {(text: string, separator: string) => string | number} answer The result, or a status.
 * @param {number} [version] The interface the core speaks.
 */
function open(t, answer, version = ABI_VERSION) {
	const memory = new WebAssembly.Memory({ initial: 1 });
	const places = [...PLACES];
	const exports = {
		memory,
		ergopti_core_abi_version: () => version,
		ergopti_buffer: () => places.shift(),
		ergopti_sum(input, written, separator, output, capacity) {
			const text = new TextDecoder().decode(new Uint8Array(memory.buffer, input, written));
			const result = answer(text, String.fromCodePoint(separator));
			if (typeof result === 'number') return result;
			const target = new Uint8Array(memory.buffer, output, capacity);
			return new TextEncoder().encodeInto(result, target).written;
		}
	};
	t.mock.method(WebAssembly, 'instantiate', async (bytes) => {
		assert.equal(bytes, MODULE);
		return { instance: { exports } };
	});
	return openSums(MODULE);
}

test('the core reads the text and the separator, and its result is given back', async (t) => {
	const sums = await open(t, (text, separator) => `${text}|${separator}`);
	assert.equal(sums.sum('100 − 37 =', ','), '100 − 37 =|,');
	assert.equal(sums.sum('1 =', '٫'), '1 =|٫', 'nothing is left of the longer text');
});

test('a text without a sum gives nothing, and a refusal is no result', async (t) => {
	const sums = await open(t, (text) => (text === 'refused' ? -2 : -1));
	assert.equal(sums.sum('hello', '.'), null);
	assert.throws(() => sums.sum('refused', '.'), /the shared core refused the call: -2/);
});

test('a text is read whole or refused', async (t) => {
	const sums = await open(t, (text) => String(text.length));
	assert.equal(sums.sum('1'.repeat(LONGEST), '.'), String(LONGEST));
	assert.throws(() => sums.sum('1'.repeat(LONGEST + 1), '.'), /over 4096 bytes/);
	assert.throws(() => sums.sum('é'.repeat(LONGEST), '.'), /over 4096 bytes/, 'in bytes');
});

test('a core that speaks another interface is refused', async (t) => {
	await assert.rejects(
		open(t, () => '', 2),
		/the shared core speaks interface 2, this adapter 1/
	);
});
