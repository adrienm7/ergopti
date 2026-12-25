// tools/test/mutation/lib/release-body.js

/**
 * ==============================================================================
 * MODULE: Release Body Splitter Harness
 * DESCRIPTION:
 * Runs the splitter (_shared/ui/changelog/release_body.js) from the tree the
 * test sits in, and builds the bodies its suites read.
 * ==============================================================================
 */

import fs from 'node:fs';
import process from 'node:process';
import vm from 'node:vm';

import repoPaths from '../../../lib/repo-paths.cjs';

const FILE = repoPaths.abs('ergoptia.shared', 'ui/changelog/release_body.js');
const script = new vm.Script(fs.readFileSync(FILE, 'utf8'), { filename: FILE });

/**
 * Loads a fresh copy of the splitter.
 * @returns {object} The page's window.
 */
export function load() {
	const context = vm.createContext({ process, window: {} });
	script.runInContext(context);
	return context.window;
}

export const page = load();

/**
 * Splits a body given as lines.
 * @param {...string} lines
 * @returns {object} The sections, in this realm.
 */
export function split(...lines) {
	return { ...page.splitReleaseBody(lines.join('\n')) };
}

/**
 * The expected result, empty wherever not stated.
 * @param {string} format
 * @param {object} [fields]
 * @returns {object}
 */
export function result(format, fields) {
	return {
		format,
		title: '',
		intro: '',
		changelog: '',
		downloads: '',
		footer: '',
		...fields
	};
}

/**
 * Wraps lines in one CI section.
 * @param {string} name
 * @param {...string} lines
 * @returns {string[]}
 */
export function section(name, ...lines) {
	return [`<!-- ergopti:section=${name} -->`, ...lines, '<!-- /ergopti:section -->'];
}

/**
 * Wraps lines in a fold summed up by a text.
 * @param {string} summary
 * @param {...string} lines
 * @returns {string[]}
 */
export const fold = (summary, ...lines) => [
	'<details>',
	`<summary>${summary}</summary>`,
	...lines,
	'</details>'
];
