// tools/test/test-lib-derived-cache.cjs

/**
 * ==============================================================================
 * MODULE: Derived Data Cache Bound Test
 * DESCRIPTION:
 * Proves what the derived data cache keeps and what it drops: exactly the bound,
 * the least recently written first, foreign files untouched, and an entry
 * another process removes at the same moment does no harm.
 *
 * ROOT CAUSE ENCODED:
 * The self-test counted the entries left but not which ones, so an eviction of
 * the newest entries, or of all of them, passed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { MAX_ENTRIES, derived } = require('../lib/host/derived-cache.cjs');

const dependencies = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-derived-bound-'));
const folder = path.join(dependencies, '.cache', 'ergopti', 'probe');
const ask = (input) => derived('probe', [input], () => input, dependencies);
const entries = () => fs.readdirSync(folder).filter((name) => name.endsWith('.json'));

/** Fills the folder up to the bound, the names in the opposite order of the ages. */
function fill() {
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(folder, { recursive: true });
	for (let age = 1; age < MAX_ENTRIES; age++) {
		const file = path.join(folder, `${String(1000 - age)}.json`);
		fs.writeFileSync(file, '');
		fs.utimesSync(file, age, age);
	}
	const note = path.join(folder, 'note.txt');
	fs.writeFileSync(note, 'kept');
	fs.utimesSync(note, 0, 0);
}

const real = { exists: fs.existsSync, readdir: fs.readdirSync };
try {
	fill();
	ask('a');
	assert.equal(entries().length, MAX_ENTRIES, 'the bound itself is allowed');
	assert.ok(entries().includes('999.json'), 'nothing is dropped at the bound');

	ask('b');
	assert.equal(entries().length, MAX_ENTRIES);
	assert.ok(!entries().includes('999.json'), 'the oldest entry goes first');
	assert.ok(entries().includes('998.json'), 'only the excess goes');
	assert.ok(fs.existsSync(path.join(folder, 'note.txt')), 'a file that is no entry stays');

	// Below the bound nothing is dropped, however full the folder is.
	fill();
	for (const name of ['999', '998', '997']) fs.rmSync(path.join(folder, `${name}.json`));
	ask('a');
	assert.equal(entries().length, MAX_ENTRIES - 3);

	// Another process removes an entry between the listing and its reading.
	fill();
	ask('a');
	fs.readdirSync = (dir, ...rest) => [...real.readdir(dir, ...rest), 'removed-meanwhile.json'];
	try {
		assert.equal(ask('b'), 'b', 'an entry removed meanwhile does not stop the caller');
	} finally {
		fs.readdirSync = real.readdir;
	}
	assert.ok(!entries().includes('999.json'));
	assert.ok(entries().includes('998.json'), 'the removed entry counts as one of the dropped');

	// Only an absent entry means « compute »; one that cannot be read is an error.
	fill();
	ask('a');
	const entry = entries().find((name) => !/^\d{3}\.json$/.test(name));
	fs.rmSync(path.join(folder, entry));
	fs.mkdirSync(path.join(folder, entry));
	assert.throws(() => ask('a'), { code: 'EISDIR', syscall: 'read' });

	const asked = [];
	fs.existsSync = (file) => {
		asked.push(file);
		return false;
	};
	try {
		assert.equal(
			derived('probe', ['x'], () => 1),
			1
		);
	} finally {
		fs.existsSync = real.exists;
	}
	assert.deepEqual(asked, [path.join(REPO_ROOT, 'node_modules')], 'the default holds the cache');
} finally {
	fs.rmSync(dependencies, { recursive: true, force: true });
}
console.log('[OK] derived cache bound: the oldest entries beyond it, and only they, are dropped.');
