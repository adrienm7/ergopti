// tools/mutation/blind-sources.cjs

/**
 * ==============================================================================
 * MODULE: Sources Whose Tests Are Left Out
 * DESCRIPTION:
 * Finds the sources a run mutates that unit tests name while its configuration
 * selects none of these tests: their survivors may be false. It happens when tests
 * move to another folder and the configuration keeps naming the former one.
 *
 * FEATURES & RATIONALE:
 * 1. A test names a source by the last two parts of its module or of its file. The
 *    text is enough: no test has to run before the warning is read.
 * 2. Such a run is not refused: a kill it counts is one, and a source nobody
 *    selects a test for can be left so on purpose.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { runnerPath } = require('../lib/drivers/driver-tests.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const SUITES = {
	linux: `${rel('ergoptia.linux')}/tests/unit/`,
	macos: `${rel('ergoptia.macos')}/tests/unit/`,
	windows: `${rel('ergoptia.windows')}/tests/unit/`
};
// Beside its tests a Lua folder holds what they share, which runs with them alone.
const HELPER = /\/(?!test_)[^/]+\.lua$/;
// `a.b.c`, `a/b/c.lua` or `..\a\b.ahk`.
const NAMES = /[\w-]+(?:[./\\]+[\w-]+)+/g;
const ENDING = /(?:\/init)?\/(?:lua|ahk)$/;

/** The last two parts of a module or of a file, whatever parts them. */
const shortName = (name) =>
	name
		.replace(/[./\\]+/g, '/')
		.replace(ENDING, '')
		.split('/')
		.slice(-2)
		.join('/');

/**
 * Finds the sources only tests left out name.
 * @param {object} options
 * @param {{lane: string, tests: (file: string) => boolean}[]} options.targets From the configuration.
 * @param {{file: string, lanes: string[]}[]} options.mutants The mutants of the run.
 * @param {string[]} options.files The tracked files.
 * @param {string} [options.root] The tree holding them.
 * @returns {{lane: string, file: string, tests: string[]}[]} Each source, with the tests naming it.
 */
function blindSources({ targets, mutants, files, root = REPO_ROOT }) {
	return Object.entries(SUITES).flatMap(([lane, suite]) => {
		const own = targets.filter((target) => target.lane === lane);
		const mutated = mutants.filter(({ lanes }) => lanes.includes(lane)).map(({ file }) => file);
		const sources = new Map([...new Set(mutated)].map((file) => [file, []]));
		if (sources.size === 0) return [];
		for (const file of files.filter(
			(name) => runnerPath(name).startsWith(suite) && !HELPER.test(name)
		)) {
			const text = fs.readFileSync(path.join(root, file), 'utf8');
			const names = new Set((text.match(NAMES) ?? []).map(shortName));
			const selected = own.some((target) => target.tests(file));
			for (const [source, tests] of sources)
				if (names.has(shortName(source))) tests.push({ file, selected });
		}
		return [...sources]
			.filter(([, tests]) => tests.length > 0 && !tests.some(({ selected }) => selected))
			.map(([file, tests]) => ({ lane, file, tests: tests.map((test) => test.file) }));
	});
}

/**
 * What a run says of them before anything else.
 * @param {object} options What blindSources() takes.
 * @returns {string[]} The lines, none when every named source has a test.
 */
function blindWarning(options) {
	const blind = blindSources(options);
	if (blind.length === 0) return [];
	return [
		`WARNING: ${blind.length} mutated sources are named by unit tests that this configuration does not select; ` +
			'their survivors may be false. Widen its « tests »:',
		...blind.map(
			({ lane, file, tests }) => `  ${lane}: ${file} (${tests.length}, such as ${tests[0]})`
		)
	];
}

module.exports = { blindSources, blindWarning };
