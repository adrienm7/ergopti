// tools/prototypes/shared-core/sums/bindings/wasm.mjs

/**
 * ==============================================================================
 * MODULE: Sums core through WebAssembly (website, emulator)
 * DESCRIPTION:
 * Instantiates ergopti_core.wasm, replays sum_vectors.json and times one call
 * per key, the way the site's emulator would call it.
 *
 * USAGE: node wasm.mjs <ergopti_core.wasm> <sum_vectors.json>
 * ==============================================================================
 */

import fs from 'node:fs';

const ABI_VERSION = 1;
const CAPACITY = 64;
const INPUT_CAPACITY = 4096;
const NO_RESULT = -1;
const ROUNDS = 200000;

const [wasmPath, vectorsPath] = process.argv.slice(2);
const started = performance.now();
const { instance } = await WebAssembly.instantiate(fs.readFileSync(wasmPath));
const startup = performance.now() - started;
const core = instance.exports;
if (core.ergopti_core_abi_version() !== ABI_VERSION)
	throw new Error('the core speaks another interface');
const input = core.ergopti_buffer(INPUT_CAPACITY);
const output = core.ergopti_buffer(CAPACITY);
const encoder = new TextEncoder();
const decoder = new TextDecoder();

/** The result of the sum the text ends with, or null. */
function sumOf(text, separator) {
	const { written } = encoder.encodeInto(
		text,
		new Uint8Array(core.memory.buffer, input, INPUT_CAPACITY)
	);
	const length = core.ergopti_sum(input, written, separator.codePointAt(0), output, CAPACITY);
	if (length === NO_RESULT) return null;
	if (length < 0) throw new Error(`the core refused the call: ${length}`);
	return decoder.decode(new Uint8Array(core.memory.buffer, output, length));
}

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
