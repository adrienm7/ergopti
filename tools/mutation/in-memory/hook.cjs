// tools/mutation/in-memory/hook.cjs

/**
 * ==============================================================================
 * MODULE: Mutated Text Served From Memory
 * DESCRIPTION:
 * Preloaded in a test process: whoever reads one source gets the mutated text,
 * the file on disk is never written.
 *
 * FEATURES & RATIONALE:
 * 1. The page tests read a script with fs and evaluate it with vm, so replacing
 *    the read reaches them all, those that evaluate it once as they load too.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');

const { ERGOPTI_IN_MEMORY_FILE: file, ERGOPTI_IN_MEMORY_TEXT: text } = process.env;

if (file) {
	const read = fs.readFileSync;
	const served = read(text);
	fs.readFileSync = function readFileSync(name, options) {
		if (String(name) !== file) return Reflect.apply(read, this, arguments);
		const encoding = typeof options === 'string' ? options : options && options.encoding;
		return encoding ? served.toString(encoding) : Buffer.from(served);
	};
}
