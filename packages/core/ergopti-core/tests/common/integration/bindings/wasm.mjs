// packages/core/ergopti-core/tests/common/integration/bindings/wasm.mjs

/**
 * ==============================================================================
 * MODULE: Sums core through WebAssembly (website, emulator)
 * DESCRIPTION:
 * Replays sum_vectors.json through the core's web adapter, the one the site's
 * emulator imports, and times one call per key.
 *
 * USAGE: node wasm.mjs <ergopti_core.wasm> <sum_vectors.json>
 * ==============================================================================
 */

import fs from 'node:fs';
import { openSums } from '../../../../src/web/index.mjs';

const ROUNDS = 200000;

const [wasmPath, vectorsPath] = process.argv.slice(2);
const started = performance.now();
const sums = await openSums(fs.readFileSync(wasmPath));
const startup = performance.now() - started;
const sumOf = (text, separator) => sums.sum(text, separator);

const { vectors } = JSON.parse(fs.readFileSync(vectorsPath, 'utf8'));
let failures = 0;
for (const { text, separator, expected } of vectors) {
	const got = sumOf(text, separator);
	if (got !== expected) {
		failures += 1;
		console.log(`FAIL ${JSON.stringify(text)}: expected ${expected}, got ${got}`);
	}
}
console.log(`wasm: ${vectors.length - failures}/${vectors.length} vectors pass`);
const begun = performance.now();
for (let round = 0; round < ROUNDS; round += 1) sumOf('Il reste 100 - 37,5 = ', ',');
console.log(
	`wasm: ${(((performance.now() - begun) / ROUNDS) * 1e6).toFixed(0)} ns per call, instantiated in ${startup.toFixed(2)} ms`
);
process.exit(failures === 0 ? 0 : 1);
