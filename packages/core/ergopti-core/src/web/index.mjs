// packages/core/ergopti-core/src/web/index.mjs

/**
 * ==============================================================================
 * MODULE: Shared core sums, WebAssembly adapter (site, emulator)
 * DESCRIPTION:
 * Instantiates ergopti_core.wasm and answers the sum a text ends with, from
 * the one Rust implementation. The engine is not here: this file only passes
 * UTF-8 bytes to ergopti_sum and back.
 * ==============================================================================
 */

const ABI_VERSION = 1; // system-api: the version of the core's C interface (lib.rs) this adapter speaks
/** Longer than any result the core gives (24 signs and a minus). */
const CAPACITY = 64; // system-api: the core's C interface writes at most this many bytes (lib.rs)
/** More than anyone writes before « = »: the text beyond is no part of the sum. */
const INPUT_CAPACITY = 4096;
const NO_RESULT = -1; // system-api: the core's C interface status for no sum (lib.rs)

/**
 * Opens the core from its WebAssembly bytes.
 * @param {BufferSource} bytes The content of ergopti_core.wasm.
 * @returns {Promise<{sum: (text: string, separator: string) => string | null}>}
 */
export async function openSums(bytes) {
	const { instance } = await WebAssembly.instantiate(bytes);
	const core = instance.exports;
	const version = core.ergopti_core_abi_version();
	if (version !== ABI_VERSION)
		throw new Error(`the shared core speaks interface ${version}, this adapter ${ABI_VERSION}`);
	const input = core.ergopti_buffer(INPUT_CAPACITY);
	const output = core.ergopti_buffer(CAPACITY);
	const encoder = new TextEncoder();
	const decoder = new TextDecoder();
	return {
		/** The result of the sum the text ends with, or null when it ends with none. */
		sum(text, separator) {
			const target = new Uint8Array(core.memory.buffer, input, INPUT_CAPACITY);
			const { read, written } = encoder.encodeInto(text, target);
			if (read < text.length)
				throw new Error(`a text over ${INPUT_CAPACITY} bytes reached the sums`);
			const length = core.ergopti_sum(input, written, separator.codePointAt(0), output, CAPACITY);
			if (length === NO_RESULT) return null;
			if (length < 0) throw new Error(`the shared core refused the call: ${length}`);
			return decoder.decode(new Uint8Array(core.memory.buffer, output, length));
		}
	};
}
