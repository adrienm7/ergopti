// tools/test/mutation/tools/mutation-ahk/lib/suite.js

/**
 * ==============================================================================
 * MODULE: A Small AutoHotkey Suite
 * DESCRIPTION:
 * Writes a tests folder in a temporary place, and removes it after the test.
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

export const END = '; Watchdog: kill the process if RunTests()';

/** Writes some files below a folder: a text, or a list of lines. */
export function writeFiles(root, files) {
	for (const [file, text] of Object.entries(files)) {
		const at = path.join(root, file);
		fs.mkdirSync(path.dirname(at), { recursive: true });
		fs.writeFileSync(at, Array.isArray(text) ? `${text.join('\n')}\n` : text);
	}
}

/** Gives some work a folder of its own, removed once it is done. */
export async function inFolder(work) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-suite-'));
	try {
		return await work(root);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** Gives some work the tests folder of a suite of these files. */
export const inSuite = (files, work) =>
	inFolder((root) => {
		const tests = path.join(root, 'tests');
		writeFiles(tests, files);
		return work(tests);
	});
