// tools/test/mutation/tools/fixes/mock-slots.test.js

/**
 * ==============================================================================
 * MODULE: Mock Server Slot Eviction
 * DESCRIPTION:
 * A prompt that shares nothing with any slot takes the least recently used
 * one, not always the first.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load } = loader;

test('an unrelated prompt leaves the other slot cached', async (t) => {
	const { startMock } = load('bench/ai-keystroke/lib/mock-server.cjs', {
		globals: { setTimeout: (resolve) => setImmediate(resolve) }
	}).exports;
	const mock = await startMock({ slots: 2 });
	t.after(() => mock.close());
	const charged = async (prompt) => {
		const before = mock.stats.prefillTokens;
		const body = JSON.stringify({ prompt, max_tokens: 1 });
		await (await fetch(`${mock.url}/v1/completions`, { method: 'POST', body })).text();
		return mock.stats.prefillTokens - before;
	};
	await charged('a'.repeat(40));
	await charged('b'.repeat(40));
	assert.equal(await charged('a'.repeat(40)), 0, 'the first prompt kept its slot');
	await charged('c'.repeat(40));
	assert.equal(await charged('a'.repeat(40)), 0, 'the slot used longest ago was taken');
});
