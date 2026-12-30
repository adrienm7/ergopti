// tools/test/mutation/tools/modules/port_vectors_recorded.test.js

/**
 * ==============================================================================
 * MODULE: Recorded Vectors Of The Port Contracts Tests
 * DESCRIPTION:
 * Holds what each contract of {ergoptia.shared}/core/ports declares, and each of its
 * vectors, to the digests of {tools.test}/port_vector_digests.json.
 *
 * ROOT CAUSE ENCODED:
 * The tests of the macOS, Windows and Linux adapters replay these vectors by a copy
 * written by hand in Lua and AutoHotkey, which names a vector and never reads it. A
 * vector changed here left the copies passing against the former expectation, and
 * nothing said so: test-port-vector-traceability.cjs only sees that a name is gone.
 *
 * USAGE:  node port_vectors_recorded.test.js --record   once the copies follow
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import process from 'node:process';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load } from '../lib/load-source.js';

const PORTS = repoPaths.abs('ergoptia.shared', 'core', 'ports');
const LEDGER = repoPaths.abs('tools.test', 'port_vector_digests.json');
const DIGITS = 16;

/** A value JSON would drop or flatten, as a text of its own. */
const written = (_, value) =>
	['function', 'undefined'].includes(typeof value) || value instanceof RegExp
		? `${typeof value} ${value}`
		: value;
const digest = (value) =>
	createHash('sha256').update(JSON.stringify(value, written)).digest('hex').slice(0, DIGITS);

/** One contract, evaluated under the name of its file, by which a coverage knows it. */
const contractOf = (file) => load(repoPaths.rel('ergoptia.shared', 'core', 'ports', file)).exports;

/** The digest of what a contract declares, then of each vector by its name. */
function digestsOf(file) {
	const { portContract, contractTestVectors } = contractOf(file);
	const vectors = contractTestVectors();
	return {
		contract: digest(portContract),
		vectors: Object.fromEntries(vectors.map((vector) => [vector.id, digest(vector)]))
	};
}

/** Every contract by the name of its file. */
const now = Object.fromEntries(
	fs
		.globSync('*.spec.js', { cwd: PORTS })
		.sort()
		.map((file) => [file, digestsOf(file)])
);

if (process.argv.includes('--record'))
	fs.writeFileSync(LEDGER, `${JSON.stringify(now, null, '\t')}\n`);
const recorded = JSON.parse(fs.readFileSync(LEDGER, 'utf8'));

test('every contract is recorded, and no recorded one is gone', () => {
	assert.ok(Object.hasOwn(now, 'Crypto.spec.js'));
	assert.deepEqual(Object.keys(now), Object.keys(recorded));
});

for (const [file, { contract, vectors }] of Object.entries(now))
	test(`${file}: its copies in the drivers were written from these very vectors`, () => {
		const known = recorded[file];
		const changed = Object.keys({ ...known.vectors, ...vectors }).filter(
			(id) => known.vectors[id] !== vectors[id]
		);
		assert.deepEqual(changed, [], 'change what replays them in each driver, then record them');
		assert.equal(contract, known.contract, 'change the adapters of each driver, then record it');
	});

/** A method that declares some arguments. */
const taking = (count) => Object.defineProperty(() => {}, 'length', { value: count });

test('a driver with nothing, or with other arguments, is told each method at once', () => {
	for (const file of Object.keys(now)) {
		const { portContract, validateAdapter } = contractOf(file);
		const methods = Object.entries(portContract.methods).filter(([, { required }]) => required);
		const adapter = (more) =>
			Object.fromEntries(methods.map(([name, { arity }]) => [name, taking(arity + more)]));
		assert.deepEqual(validateAdapter(adapter(0)), [], file);
		assert.deepEqual(
			validateAdapter({}),
			methods.map(([name]) => `missing method: ${name}`)
		);
		assert.deepEqual(
			validateAdapter(adapter(1)),
			methods.map(
				([name, { arity }]) => `method ${name}: expected arity ${arity}, got ${arity + 1}`
			)
		);
		for (const nothing of [null, 'adapter'])
			assert.deepEqual(validateAdapter(nothing), ['adapter must be a non-null object']);
	}
});

test('a method that becomes optional is no longer asked of a driver', () => {
	for (const file of Object.keys(now)) {
		const { portContract, validateAdapter } = contractOf(file);
		for (const method of Object.values(portContract.methods)) method.required = false;
		assert.deepEqual(validateAdapter({}), [], file);
	}
});

test('a value that JSON leaves out still changes the digest', () => {
	assert.notEqual(digest({ pattern: /a/ }), digest({ pattern: /b/ }));
	assert.notEqual(digest({ draw: (a) => a }), digest({ draw: (b) => b }));
	assert.notEqual(digest({ answer: undefined }), digest({}));
});
