// tools/test/mutation/tools/modules/core-contracts.test.js

/**
 * ==============================================================================
 * MODULE: Shared Core Contracts Tests
 * DESCRIPTION:
 * Runs the validator and the vectors of every contract the shared core declares:
 * the ports each driver implements and the domain of the hotstrings.
 *
 * ROOT CAUSE ENCODED:
 * SPEC.md tells the author of a driver to trust both, and no check had ever
 * called either. A validator that accepts everything, or a vector that calls a
 * method the port does not have, would have been found by that author.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import cjs from '../../../../lib/host/load-cjs-module.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const CORE = repoPaths.abs('ergoptia.shared', 'core');
const CONTRACTS = fs
	.globSync(['ports/*.spec.js', 'text/data/domain/*.spec.js'], { cwd: CORE })
	.sort()
	.map((file) => ({ file, ...cjs.loadCjsModule(path.join(CORE, file)) }));

/** A function that declares a number of arguments. */
const taking = (arity) => Object.defineProperty(() => {}, 'length', { value: arity });

/** An adapter with the methods a contract asks for, the optional ones left out. */
function adapterOf({ methods }) {
	const required = Object.entries(methods).filter(([, { required }]) => required);
	return Object.fromEntries(required.map(([name, { arity }]) => [name, taking(arity)]));
}

/** What a vector states about the answers: one text for each statement. */
function statementsOf(vector) {
	const steps = (vector.steps ?? []).flatMap((step) => Object.keys(step));
	return [...Object.keys(vector), ...steps].filter((key) => key.startsWith('assert'));
}

test('every contract of the shared core is read', () => {
	assert.ok(CONTRACTS.length > 0);
	for (const { file, portContract } of CONTRACTS)
		assert.equal(`${portContract.name}.spec.js`, path.basename(file));
});

for (const { portContract, validateAdapter, contractTestVectors } of CONTRACTS) {
	const { name, methods } = portContract;
	const whole = adapterOf(portContract);

	test(`${name}: the validator names what an adapter lacks`, () => {
		assert.deepEqual(validateAdapter(whole), []);
		for (const nothing of [null, undefined, 'adapter'])
			assert.deepEqual(validateAdapter(nothing), ['adapter must be a non-null object']);
		for (const [method, { arity }] of Object.entries(methods)) {
			const { required } = methods[method];
			assert.deepEqual(
				validateAdapter({ ...whole, [method]: undefined }),
				required ? [`missing method: ${method}`] : []
			);
			assert.deepEqual(
				validateAdapter({ ...whole, [method]: taking(arity + 1) }),
				required ? [`method ${method}: expected arity ${arity}, got ${arity + 1}`] : []
			);
		}
	});

	test(`${name}: a method that becomes optional is no longer asked of a driver`, () => {
		const asked = Object.entries(methods).map(([method, spec]) => [method, spec.required]);
		for (const spec of Object.values(methods)) spec.required = false;
		const violations = validateAdapter({});
		for (const [method, required] of asked) methods[method].required = required;
		assert.deepEqual(violations, []);
	});

	test(`${name}: each vector calls methods of the contract and states an answer`, () => {
		const vectors = contractTestVectors();
		const ids = vectors.map(({ id }) => id);
		assert.ok(ids.length > 0);
		assert.deepEqual([...new Set(ids)], ids, 'an identifier names one vector');
		for (const vector of vectors) {
			assert.ok(statementsOf(vector).length > 0, `${vector.id} states nothing`);
			for (const { call, args = [] } of vector.steps ?? []) {
				if (call === undefined) continue;
				assert.ok(Object.hasOwn(methods, call), `${vector.id} calls ${call}`);
				assert.ok(args.length <= methods[call].arity, `${vector.id}: ${call} takes fewer`);
			}
		}
	});
}
