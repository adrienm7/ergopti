// tools/test/mutation/tools/mutation-site/lib/page-coverage.js

/**
 * ==============================================================================
 * MODULE: What Ran In A Page
 * DESCRIPTION:
 * V8 tells what a Node process ran, never what a browser did: the files a page is
 * built from are told here, in the form of V8's own reports, so a mutation run
 * gives their mutants the tests that open a page.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const FOLDER = process.env.NODE_V8_COVERAGE;

/**
 * Tells that whole files ran in a page, when somebody asks what ran.
 * @param {string[]} files Their absolute paths.
 */
export function ranInPage(files) {
	if (!FOLDER) return;
	const result = files.map((file) => ({
		url: pathToFileURL(file).href,
		// Of a text shorter than its file, no offset can be placed: the whole file ran.
		functions: [{ functionName: '', ranges: [{ startOffset: 0, endOffset: 1, count: 1 }] }]
	}));
	const name = `coverage-${process.pid}-page.json`;
	process.on('exit', () => {
		fs.mkdirSync(FOLDER, { recursive: true });
		fs.writeFileSync(path.join(FOLDER, name), JSON.stringify({ result }));
	});
}
