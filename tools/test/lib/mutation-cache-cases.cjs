// tools/test/lib/mutation-cache-cases.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Cache Cases
 * DESCRIPTION:
 * Pins what the mutation cache keeps between two runs, whatever its size and
 * however the first of them ended.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { openCache } = require('../../mutation/cache.cjs');

const JUDGES = Array.from({ length: 400 }, (_, index) => [`tests/é_${index}.lua`, 'a'.repeat(64)]);
const MUTANTS = 500;
// One full list of judges per mutant would take a hundred times more.
const LARGEST_ROW_BYTES = 10000;

/** Verdicts sharing their judges, coverage of any shape and rows of an older tool. */
function checkRoundTrip(folder) {
	const file = () => path.join(folder, fs.readdirSync(folder)[0]);
	const cache = openCache(folder, 'sample');
	for (let index = 0; index < MUTANTS; index++) cache.judged(`m${index}`, 'survived', JUDGES);
	cache.set('coverage', [{ file: 'a', tests: ['b', 'c'] }]);
	assert.deepEqual(cache.get('m0'), { state: 'survived', tests: JUDGES });
	assert.ok(fs.statSync(file()).size < MUTANTS * LARGEST_ROW_BYTES);
	const old = { state: 'killed', tests: [['tests/old.lua', 'c']] };
	fs.appendFileSync(file(), `${JSON.stringify({ key: 'old', value: old })}\n{"key":"cut","val`);
	const again = openCache(folder, 'sample');
	assert.deepEqual(again.get(`m${MUTANTS - 1}`), { state: 'survived', tests: JUDGES });
	assert.deepEqual(again.get('coverage'), [{ file: 'a', tests: ['b', 'c'] }]);
	assert.deepEqual(again.get('old'), old);
	assert.equal(again.get('cut'), undefined);
	again.judged('m0', 'killed', [['tests/new.lua', 'b']]);
	again.judged('m1', 'killed', old.tests);
	const last = openCache(folder, 'sample');
	assert.deepEqual(last.get('m1'), old);
	assert.deepEqual(last.get('m0'), { state: 'killed', tests: [['tests/new.lua', 'b']] });
	assert.equal(openCache(folder, 'other').get('m0'), undefined);
}

/** Two runs may write to one file; a judge whose row is lost voids its verdicts. */
function checkSharedFile(folder) {
	const [first, second] = [openCache(folder, 'shared'), openCache(folder, 'shared')];
	first.judged('one', 'killed', [JUDGES[0]]);
	second.judged('two', 'killed', [JUDGES[1]]);
	const both = openCache(folder, 'shared');
	assert.deepEqual(both.get('one').tests, [JUDGES[0]]);
	assert.deepEqual(both.get('two').tests, [JUDGES[1]]);
	const [name] = fs.readdirSync(folder);
	const rows = fs.readFileSync(path.join(folder, name), 'utf8').split('\n');
	fs.writeFileSync(path.join(folder, name), rows.slice(1).join('\n'));
	assert.equal(openCache(folder, 'shared').get('one'), undefined);
}

/** Checks the cache in folders of its own. */
function checkMutationCache() {
	for (const check of [checkRoundTrip, checkSharedFile]) {
		const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-cache-'));
		try {
			check(folder);
		} finally {
			fs.rmSync(folder, { recursive: true, force: true });
		}
	}
}

module.exports = { checkMutationCache };
