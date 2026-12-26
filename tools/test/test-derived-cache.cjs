// tools/test/test-derived-cache.cjs

/**
 * ==============================================================================
 * MODULE: Derived Data Cache Self-Test
 * DESCRIPTION:
 * Proves that a cached result is served only for the exact inputs that made it:
 * any changed input, a damaged entry and a missing dependencies folder all
 * compute again.
 *
 * ROOT CAUSE ENCODED:
 * Counting the corpora took 30 of the 59 seconds of every generator pass, and
 * one full verification ran nine passes. A cache that answered for a changed
 * input would hide the very drift those passes look for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { MAX_ENTRIES, derived } = require('../lib/host/derived-cache.cjs');

const dependencies = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-derived-'));
const folder = path.join(dependencies, '.cache', 'ergopti', 'probe');
let computed = 0;
const ask = (inputs, value = { total: 1.5, order: { b: 1, a: 2 } }) =>
	derived('probe', inputs, () => ((computed += 1), value), dependencies);

try {
	const first = ask(['text', 'code']);
	assert.equal(computed, 1);
	const again = ask(['text', 'code']);
	assert.equal(computed, 1, 'the same inputs are computed once');
	assert.deepEqual(again, first);
	assert.equal(JSON.stringify(again), JSON.stringify(first), 'key order survives the cache');
	first.order.b = 99;
	assert.equal(ask(['text', 'code']).order.b, 1, 'a caller cannot edit the entry');

	for (const inputs of [
		['text', 'code2'],
		['text2', 'code'],
		['code', 'text'],
		['textcode'],
		['text', 'code', ''],
		['tex', 'tcode'],
		[Buffer.from('text'), 'cod']
	]) {
		const before = computed;
		ask(inputs);
		assert.equal(computed, before + 1, `${JSON.stringify(inputs)} is another entry`);
	}

	// A damaged entry is never served: it is the only entry, so serving anything
	// else than a new computation would show.
	fs.rmSync(folder, { recursive: true });
	ask(['text', 'code']);
	const [name] = fs.readdirSync(folder);
	const entry = path.join(folder, name);
	const text = fs.readFileSync(entry, 'utf8');
	for (const damaged of [
		text.replace('1.5', '2.5'),
		text.slice(0, -4),
		text.slice(text.indexOf('\n') + 1),
		''
	]) {
		fs.writeFileSync(entry, damaged);
		const before = computed;
		assert.equal(ask(['text', 'code']).total, 1.5);
		assert.equal(computed, before + 1, 'a damaged entry is computed again');
		assert.equal(fs.readFileSync(entry, 'utf8'), text, 'and written whole');
	}

	for (let index = 0; index < MAX_ENTRIES + 5; index++) ask([String(index)]);
	assert.ok(fs.readdirSync(folder).length <= MAX_ENTRIES, 'the entries are bounded');
	assert.ok(
		fs.readdirSync(folder).every((file) => file.endsWith('.json')),
		'no temporary file is left'
	);

	const before = computed;
	const absent = path.join(dependencies, 'absent');
	derived('probe', ['x'], () => ((computed += 1), 1), absent);
	derived('probe', ['x'], () => ((computed += 1), 1), absent);
	assert.equal(computed, before + 2, 'without a dependencies folder nothing is cached');
	assert.equal(fs.existsSync(absent), false);
} finally {
	fs.rmSync(dependencies, { recursive: true, force: true });
}
console.log('[OK] derived cache: only the exact inputs reuse a result.');
